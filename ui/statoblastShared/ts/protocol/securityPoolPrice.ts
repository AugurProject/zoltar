import { priceErrors } from '../copy/protocolErrors.js'
import { decodeEventLog, encodeFunctionData, getAddress, maxUint256, parseAbi, parseAbiItem, toEventSelector, zeroAddress, type Address, type TransactionReceipt } from '@zoltar/core-shared/evm/ethereum'
import { getErrorDetail } from '@zoltar/ui-core-shared/lib/errors.js'
import { decodeStoredValue } from '@zoltar/ui-core-shared/lib/storedValueReader.js'
import type { NetworkProfile } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { getOpenOracleGameTuple, getOpenOracleHelperTuple, hasOpenOracleFlag, OPEN_ORACLE_FLAG_TIME_TYPE } from '@zoltar/open-oracle-shared/openOracle/openOracle'
import { loadSecurityPoolPriceSnapshot, type SecurityPoolPriceSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import type { ReadClient } from '@zoltar/ui-core-shared/types/contracts.js'
import { readRequiredMulticall } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import { statoblast_openOracle_OpenOracle_OpenOracle } from '../contractArtifact.js'
import { requireAddressValue, requireBigintValue, requireIntegerLikeValue, requireObjectValue, requireTupleValue } from './decoders.js'
import { getInfraContractAddresses } from './deploymentHelpers.js'
import { getOpenOracleSettleGasLimit } from './openOracle.js'
import { loadOpenOracleStoredState } from './openOracleState.js'
import { securityPoolReadClient, type SecurityPoolAccountSnapshot, type SecurityPoolTransaction } from './securityPool.js'
import { statoblastDisplayCache } from './statoblastPageCache.js'
import * as priceCopy from '../copy/securityPoolPrice.js'

const abi = parseAbi([
	'function reportCandidates(uint256 id) view returns (address sponsor,uint256 maxSettlementBaseFee)',
	'function reportOutcome(uint256 id) view returns (uint8)',
	'function pendingReportId() view returns (uint256)',
	'function sponsorOperationReport(address funder) view returns (uint256)',
	'function openOracle() view returns (address)',
	'function reportCallback() view returns (address)',
	'function tokenHolder(address owner,address token) view returns (uint256)',
	'function recoverReport(uint256 id)',
	'function withdrawTo(address token,uint256 amount,address to) returns (uint256)',
	'event PriceRequested(uint256 indexed reportId,uint256 pendingReportMaxSettlementBaseFeeAttoEthPerGas)',
])
const priceReportedEvent = {
	type: 'event',
	name: 'PriceReported',
	inputs: [
		{ type: 'uint256', name: 'reportId', indexed: true },
		{ type: 'uint256', name: 'price' },
		{ type: 'uint256', name: 'lastSettlementTimestamp' },
	],
} as const
const capitalPriceAcceptedEvent = {
	type: 'event',
	name: 'CapitalPriceAccepted',
	inputs: [
		{ type: 'uint256', name: 'price' },
		{ type: 'uint48', name: 'validUntil' },
	],
} as const
const priceReportedTopic = toEventSelector(priceReportedEvent)
const capitalPriceAcceptedTopic = toEventSelector(capitalPriceAcceptedEvent)
export async function loadSecurityPoolBranchPrice(client: ReadClient, securityPool: Address, owner: Address, universeId: bigint) {
	const snapshot = await loadSecurityPoolPriceSnapshot({ client: { ...securityPoolReadClient(client), getBalance: parameters => client.getBalance(parameters) }, securityPool, owner, universeId })
	const infrastructure = getInfraContractAddresses()
	if (getAddress(snapshot.factory) !== getAddress(infrastructure.securityPoolFactory) || getAddress(snapshot.zoltar) !== getAddress(infrastructure.zoltar)) throw new Error(priceErrors.feedMismatch)
	return snapshot
}

/** Authenticate one explicitly selected candidate and its stored oracle preimage. */
export async function loadSecurityPoolPriceReport(client: ReadClient, snapshot: SecurityPoolPriceSnapshot, reportId: bigint) {
	const observation = snapshot.observation
	if (observation === undefined || reportId <= 0n || reportId >= 1n << 256n) throw new Error(priceErrors.validReportId)
	const blockNumber = snapshot.blockNumber
	const [candidate, outcome] = await Promise.all([client.readContract({ abi, address: snapshot.feed, functionName: 'reportCandidates', args: [reportId], blockNumber }), client.readContract({ abi, address: snapshot.feed, functionName: 'reportOutcome', args: [reportId], blockNumber })])
	const tuple = requireTupleValue(candidate, 2, 'price report details')
	const sponsor = requireAddressValue(tuple[0], 'report funder')
	const maxSettlementBaseFee = requireBigintValue(tuple[1], 'report settlement base-fee ceiling')
	if (sponsor === zeroAddress) throw new Error(priceErrors.reportNotFromFeed)
	const pinned: Pick<ReadClient, 'readContract'> = { readContract: parameters => client.readContract({ ...parameters, blockNumber }) }
	// The sponsor is the report's OpenOracle reporter: released funding is its OpenOracle balance.
	const [state, wethCredit, repCredit, callbackValue] = await Promise.all([
		loadOpenOracleStoredState(pinned, observation.openOracle, reportId),
		client.readContract({ abi, address: observation.openOracle, functionName: 'tokenHolder', args: [sponsor, observation.weth], blockNumber }),
		client.readContract({ abi, address: observation.openOracle, functionName: 'tokenHolder', args: [sponsor, snapshot.repToken], blockNumber }),
		client.readContract({ abi, address: snapshot.feed, functionName: 'reportCallback', blockNumber }),
	])
	const game = state.latest.game
	// The feed opens its reports itself, with its implementation's settlement relay as callback.
	if (
		getAddress(state.latest.helper.creator) !== getAddress(snapshot.feed) ||
		getAddress(game.callbackContract) !== requireAddressValue(callbackValue, 'report settlement relay') ||
		getAddress(game.token1) !== observation.weth ||
		getAddress(game.token2) !== snapshot.repToken ||
		!hasOpenOracleFlag(game, OPEN_ORACLE_FLAG_TIME_TYPE)
	)
		throw new Error(priceErrors.reportReadMismatch)
	const [block, chain] = await Promise.all([client.getBlock({ blockNumber }), client.getChainId()])
	if (block.hash !== snapshot.blockHash || chain !== snapshot.chainId) throw new Error(priceErrors.reportStateChanged)
	const reportOutcome = BigInt(requireIntegerLikeValue(outcome, 'report outcome'))
	let recoveryBaseFeeBlocked = false
	if (state.settled && reportOutcome === 0n && block.baseFeePerGas !== undefined && block.baseFeePerGas > maxSettlementBaseFee) {
		// Only the feed can determine whether rejection retires this candidate or
		// executes canonical-price operations, which still enforce its fee ceiling.
		// Pass gasPrice so Geth eth_call preserves the pinned BASEFEE.
		try {
			await client.simulateContract({ account: snapshot.owner, address: snapshot.feed, abi, functionName: 'recoverReport', args: [reportId], blockNumber, gasPrice: block.baseFeePerGas })
		} catch (error) {
			if (getErrorDetail(error)?.includes('Base fee too high')) recoveryBaseFeeBlocked = true
			else throw error
		}
		const [finalBlock, finalChain] = await Promise.all([client.getBlock({ blockNumber }), client.getChainId()])
		if (finalBlock.hash !== snapshot.blockHash || finalChain !== snapshot.chainId) throw new Error(priceErrors.reportStateChanged)
	}
	return {
		reportId,
		sponsor,
		outcome: reportOutcome,
		state,
		reportedAt: state.latest.helper.blockTimestamp,
		eligibleAt: game.reportTimestamp + game.settlementTime,
		bounty: game.settlerRewardAttoEth,
		baseFeePerGas: block.baseFeePerGas,
		maxSettlementBaseFee,
		recoveryBaseFeeBlocked,
		wethCredit: releasedCredit(wethCredit),
		repCredit: releasedCredit(repCredit),
	}
}
function releasedCredit(value: unknown) {
	const amount = requireBigintValue(value, 'report funds available to withdraw')
	return amount > 1n ? amount - 1n : 0n
}
export type SecurityPoolPriceReport = Awaited<ReturnType<typeof loadSecurityPoolPriceReport>>

const reportPagePrefix = (pool: Address) => `price-report:${pool.toLowerCase()}:`

function knownReportId(value: string) {
	const decimal = value.replace(/:receipt$/u, '')
	if (!/^[1-9][0-9]{0,77}$/u.test(decimal)) return undefined
	const id = BigInt(decimal)
	return id < 1n << 256n ? id : undefined
}

export function rememberSecurityPoolPriceReport(profile: NetworkProfile, pool: Address, universeId: bigint, owner: Address, reportId: bigint, block: { number: bigint; timestamp: bigint }) {
	const page = `${reportPagePrefix(pool)}${reportId}:receipt`
	statoblastDisplayCache(profile, { universeId, owner, page }, value => (value === true ? value : undefined)).write(true, block)
}

function knownFundedReport(value: unknown) {
	return decodeStoredValue(value, read => {
		const reportId = read.bigint('reportId')
		const funder = read.address('funder')
		return reportId > 0n && reportId < 1n << 256n ? { reportId, funder } : undefined
	})
}

export function securityPoolPriceFundsCache(profile: NetworkProfile, pool: Address, universeId: bigint) {
	return statoblastDisplayCache(profile, { universeId, owner: undefined, page: `price-funds:${pool.toLowerCase()}` }, value => (Array.isArray(value) ? value.flatMap(item => knownFundedReport(item) ?? []) : undefined))
}

/**
 * Candidate lookups are limited to feed pointers and report identities observed on this device.
 * Every report locking funds in OpenOracle is listed. A funder's OpenOracle balance is one pooled
 * amount, not a per-report one, so it lists only that funder's latest known report.
 */
export async function loadSecurityPoolPriceFunds(client: Pick<ReadClient, 'multicall' | 'getBlock'>, profile: NetworkProfile, snapshot: Pick<SecurityPoolAccountSnapshot, 'securityPool' | 'universeId' | 'priceFeed' | 'repToken' | 'collateralToken' | 'blockNumber' | 'blockHash'>, wallet?: Address) {
	const { securityPool, universeId, priceFeed, repToken, collateralToken, blockNumber, blockHash } = snapshot
	if (priceFeed === zeroAddress) return []
	const calls = [
		{ abi, address: priceFeed, functionName: 'pendingReportId' },
		{ abi, address: priceFeed, functionName: 'openOracle' },
		{ abi, address: priceFeed, functionName: 'reportCallback' },
		...(wallet === undefined || wallet === zeroAddress ? [] : ([{ abi, address: priceFeed, functionName: 'sponsorOperationReport', args: [wallet] }] as const)),
	] as const
	const [pending, oracleValue, callbackValue, operation] = await readRequiredMulticall(client, calls, blockNumber)
	const pendingId = requireBigintValue(pending, 'pending price report ID')
	const oracle = requireAddressValue(oracleValue, 'price feed oracle')
	const reportCallback = requireAddressValue(callbackValue, 'report settlement relay')
	const requirePinnedBlock = async () => {
		const block = await client.getBlock({ blockNumber })
		if (block.hash !== blockHash) throw new Error(priceErrors.reportStateChanged)
	}
	const ids = new Set<bigint>()
	if (pendingId > 0n) ids.add(pendingId)
	if (operation !== undefined) {
		const operationId = requireBigintValue(operation, 'price report ID')
		if (operationId > 0n) ids.add(operationId)
	}
	const cache = securityPoolPriceFundsCache(profile, securityPool, universeId)
	for (const funded of cache.read()?.value ?? []) ids.add(funded.reportId)
	for (const suffix of cache.universePageSuffixes(reportPagePrefix(securityPool))) {
		const id = knownReportId(suffix)
		if (id !== undefined) ids.add(id)
	}
	if (ids.size === 0) {
		await requirePinnedBlock()
		return []
	}
	const reports = [...ids]
	const candidates = await readRequiredMulticall(
		client,
		reports.map(id => ({ abi, address: priceFeed, functionName: 'reportCandidates', args: [id] }) as const),
		blockNumber,
	)
	const registered = candidates.flatMap((value, index) => {
		const [sponsorValue] = requireTupleValue(value, 2, 'price report details')
		const funder = requireAddressValue(sponsorValue, 'report funder')
		const id = reports[index]
		return id !== undefined && funder !== zeroAddress ? [{ id, funder }] : []
	})
	if (registered.length === 0) {
		await requirePinnedBlock()
		return []
	}
	const funders = [...new Set(registered.map(({ funder }) => funder))]
	const [games, balances] = await Promise.all([
		readRequiredMulticall(
			client,
			registered.map(({ id }) => ({ abi: statoblast_openOracle_OpenOracle_OpenOracle.abi, address: oracle, functionName: 'storedGame', args: [id] }) as const),
			blockNumber,
		),
		readRequiredMulticall(
			client,
			funders.flatMap(
				funder =>
					[
						{ abi, address: oracle, functionName: 'tokenHolder', args: [funder, collateralToken] },
						{ abi, address: oracle, functionName: 'tokenHolder', args: [funder, repToken] },
					] as const,
			),
			blockNumber,
		),
	])
	await requirePinnedBlock()
	const funderHolds = new Set(funders.filter((_, index) => releasedCredit(balances[index * 2]) > 0n || releasedCredit(balances[index * 2 + 1]) > 0n))
	const locked = registered.filter(({ funder }, index) => {
		const [amount1, amount2, reporter, , settled, token1, , , , , , token2, , , , , callback] = requireTupleValue(games[index], 20, 'stored report')
		if (requireAddressValue(callback, 'report settlement relay') !== reportCallback || requireAddressValue(token1, 'report collateral') !== collateralToken || requireAddressValue(token2, 'report REP') !== repToken) throw new Error(priceErrors.reportFundingMismatch)
		return BigInt(requireIntegerLikeValue(settled, 'report settlement time')) === 0n && requireAddressValue(reporter, 'current reporter') === funder && (requireBigintValue(amount1, 'locked collateral') > 0n || requireBigintValue(amount2, 'locked REP') > 0n)
	})
	const latestHolding = new Map<Address, bigint>()
	for (const { id, funder } of registered) {
		if (!funderHolds.has(funder) || locked.some(report => report.funder === funder)) continue
		const latest = latestHolding.get(funder)
		if (latest === undefined || id > latest) latestHolding.set(funder, id)
	}
	return [...locked.map(({ id, funder }) => ({ reportId: id, funder })), ...[...latestHolding].map(([funder, reportId]) => ({ reportId, funder }))]
}

export function securityPoolPriceReportCache(profile: NetworkProfile, pool: Address, universeId: bigint, owner: Address, reportId: bigint) {
	return statoblastDisplayCache(profile, { universeId, owner, page: `${reportPagePrefix(pool)}${reportId}` }, value =>
		decodeStoredValue(value, read => ({
			reportId,
			sponsor: read.address('sponsor'),
			outcome: read.bigint('outcome'),
			state: { settled: read.record('state').boolean('settled') },
			reportedAt: read.optional('reportedAt', read.bigint),
			eligibleAt: read.bigint('eligibleAt'),
			bounty: read.optional('bounty', read.bigint),
			baseFeePerGas: read.optional('baseFeePerGas', read.bigint),
			maxSettlementBaseFee: read.bigint('maxSettlementBaseFee'),
			wethCredit: read.bigint('wethCredit'),
			repCredit: read.bigint('repCredit'),
			collateralToken: read.address('collateralToken'),
		})),
	)
}
export function buildSecurityPoolPriceSettlement(snapshot: SecurityPoolPriceSnapshot, report: SecurityPoolPriceReport): SecurityPoolTransaction {
	if (snapshot.observation === undefined) throw new Error(priceErrors.branchPriceUnavailable)
	return {
		account: snapshot.owner,
		to: snapshot.observation.openOracle,
		value: 0n,
		// loadSecurityPoolPriceReport proved the callback is this registered feed, which opened the report.
		gas: getOpenOracleSettleGasLimit(report.state.latest.game, true),
		data: encodeFunctionData({ abi: statoblast_openOracle_OpenOracle_OpenOracle.abi, functionName: 'settle', args: [report.reportId, getOpenOracleGameTuple(report.state.latest.game), getOpenOracleHelperTuple(report.state.latest.helper)] }),
	}
}
export function buildSecurityPoolPriceRecovery(snapshot: SecurityPoolPriceSnapshot, report: SecurityPoolPriceReport): SecurityPoolTransaction {
	return { account: snapshot.owner, to: snapshot.feed, value: 0n, data: encodeFunctionData({ abi, functionName: 'recoverReport', args: [report.reportId] }) }
}
/** OpenOracle withdraws one token per call, so the funder's balance returns collateral first and then REP. */
export function nextSecurityPoolPriceWithdrawal(report: Pick<SecurityPoolPriceReport, 'wethCredit' | 'repCredit'>) {
	return report.wethCredit === 0n && report.repCredit > 0n ? ('rep' as const) : ('collateral' as const)
}
export function buildSecurityPoolPriceFundingWithdrawal(snapshot: SecurityPoolPriceSnapshot, report: SecurityPoolPriceReport): SecurityPoolTransaction {
	return buildSecurityPoolPriceTokenWithdrawal(snapshot, report, nextSecurityPoolPriceWithdrawal(report), report.sponsor)
}
/** The sponsor is the report's OpenOracle reporter, so only it can withdraw its released funding. */
export function buildSecurityPoolPriceTokenWithdrawal(snapshot: SecurityPoolPriceSnapshot, report: SecurityPoolPriceReport, token: 'collateral' | 'rep', recipient: Address): SecurityPoolTransaction {
	const tokenAddress = token === 'rep' ? snapshot.repToken : snapshot.observation?.weth
	const oracle = snapshot.observation?.openOracle
	if (tokenAddress === undefined || oracle === undefined) throw new Error(priceErrors.branchPriceUnavailable)
	if (recipient === zeroAddress || recipient === oracle) throw new Error(priceCopy.invalidWithdrawalRecipient)
	if (getAddress(snapshot.owner) !== getAddress(report.sponsor)) throw new Error(priceCopy.withdrawalRequiresFunder)
	return { account: snapshot.owner, to: oracle, value: 0n, data: encodeFunctionData({ abi, functionName: 'withdrawTo', args: [tokenAddress, maxUint256, recipient] }) }
}
export function submittedSecurityPoolPriceReport(receipt: Pick<TransactionReceipt, 'logs'>, feed: Address) {
	for (const log of receipt.logs) {
		if (getAddress(log.address) !== getAddress(feed) || log.topics[0] !== toEventSelector(parseAbiItem('event PriceRequested(uint256 indexed reportId,uint256 pendingReportMaxSettlementBaseFeeAttoEthPerGas)'))) continue
		const decoded = decodeEventLog({ abi, data: log.data, topics: log.topics })
		if (decoded.eventName === 'PriceRequested') return requireBigintValue(Array.isArray(decoded.args) ? decoded.args[0] : Reflect.get(requireObjectValue(decoded.args, 'price report creation receipt'), 'reportId'), 'created report ID')
	}
	return undefined
}

/** Equal-time accepted candidates also emit PriceReported. Only a matching preceding ledger checkpoint proves canonical acceptance. */
export function acceptedSecurityPoolPriceReport(receipt: Pick<TransactionReceipt, 'logs'>, feed: Address, capitalLedger: Address, validitySeconds: bigint) {
	let checkpoint: { price: bigint; validUntil: bigint } | undefined
	let accepted: { reportId: bigint; price: bigint; observedAt: bigint } | undefined
	for (const log of receipt.logs) {
		if (log.removed) continue
		const address = getAddress(log.address)
		if (address === getAddress(capitalLedger) && log.topics[0] === capitalPriceAcceptedTopic) {
			const decoded = decodeEventLog({ abi: [capitalPriceAcceptedEvent] as const, data: log.data, topics: log.topics })
			checkpoint = { price: decoded.args.price, validUntil: BigInt(decoded.args.validUntil) }
		}
		if (address === getAddress(feed) && log.topics[0] === priceReportedTopic) {
			const decoded = decodeEventLog({ abi: [priceReportedEvent] as const, data: log.data, topics: log.topics })
			const { reportId, price, lastSettlementTimestamp: observedAt } = decoded.args
			if (checkpoint !== undefined && checkpoint.price === price && checkpoint.validUntil === observedAt + validitySeconds) accepted = { reportId, price, observedAt }
			checkpoint = undefined
		}
	}
	return accepted
}

export function acceptedSecurityPoolPriceCache(profile: NetworkProfile, pool: Address, universeId: bigint) {
	return statoblastDisplayCache(profile, { universeId, owner: undefined, page: `accepted-price-report:${pool.toLowerCase()}` }, value =>
		decodeStoredValue(value, read => ({
			feed: read.address('feed'),
			reportId: read.bigint('reportId'),
			price: read.bigint('price'),
			observedAt: read.bigint('observedAt'),
		})),
	)
}
