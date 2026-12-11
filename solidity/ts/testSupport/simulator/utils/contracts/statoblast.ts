import { type Address, decodeEventLog, getAddress, type Hex, parseAbiItem, toEventSelector, type TransactionLog, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import {
	decodeOpenOracleStatePreimage,
	getOpenOracleGameTuple,
	getOpenOracleHelperTuple,
	hasOpenOracleFlag,
	OPEN_ORACLE_FLAG_TIME_TYPE,
	OPEN_ORACLE_FLAG_TRACK_DISPUTES,
	OPEN_ORACLE_REPORT_DISPUTED_TOPIC,
	OPEN_ORACLE_REPORT_SETTLED_TOPIC,
	OPEN_ORACLE_REPORT_SUBMITTED_TOPIC,
	type OpenOracleStatePreimage,
} from '@zoltar/open-oracle-shared/openOracle/openOracle'
import { type ReadClient, type WriteClient, writeContractAndWait } from '../clients'
import { WETH_ADDRESS } from '../constants'
import { statoblast_openOracle_OpenOracle_OpenOracle, statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed, statoblast_tokens_ShareToken_ShareToken } from '../../../../types/contractArtifact'
import type { QuestionOutcome } from '../../types/types'
import { getInfraContractAddresses } from './deployStatoblast'
import { HIGH_GAS_SIMULATOR_WRITE_GAS } from '../constants'
import { requireAddress } from '../utilities'
const PRICE_PRECISION = 10n ** 18n
const ERC20_APPROVE_ABI = [
	{
		type: 'function',
		name: 'approve',
		stateMutability: 'nonpayable',
		inputs: [
			{ name: 'spender', type: 'address' },
			{ name: 'amount', type: 'uint256' },
		],
		outputs: [{ name: '', type: 'bool' }],
	},
	{
		type: 'function',
		name: 'balanceOf',
		stateMutability: 'view',
		inputs: [{ name: 'account', type: 'address' }],
		outputs: [{ name: '', type: 'uint256' }],
	},
] as const

export const getDefaultInitialReportPrice = async (client: ReadClient, priceFeed: Address) => {
	const lastPrice = await getLastPrice(client, priceFeed)
	return lastPrice > 0n ? lastPrice : PRICE_PRECISION
}

export const fundCoordinatorInitialReport = async (client: WriteClient, priceFeed: Address, proposedRepPerEthPrice: bigint, requestedInitialAttoWeth = 0n) => {
	const feed = priceFeed
	const rawReputationTokenAddress = await client.readContract({ abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi, functionName: 'reputationToken', address: priceFeed })
	const minimumToken1ReportAttoEth = await client.readContract({
		abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
		functionName: 'minimumToken1ReportAttoEthForPrice',
		address: feed,
		args: [proposedRepPerEthPrice],
	})
	const reputationTokenAddress = requireAddress(rawReputationTokenAddress, 'Oracle coordinator reputation token')
	const bufferedMinimumToken1Report = minimumToken1ReportAttoEth * 2n
	const maximumInitialAttoWeth = requestedInitialAttoWeth > bufferedMinimumToken1Report ? requestedInitialAttoWeth : bufferedMinimumToken1Report
	const maximumAmount2 = (maximumInitialAttoWeth * proposedRepPerEthPrice + PRICE_PRECISION - 1n) / PRICE_PRECISION
	const wethBalanceAttoEth: bigint = await client.readContract({
		abi: ERC20_APPROVE_ABI,
		functionName: 'balanceOf',
		address: WETH_ADDRESS,
		args: [client.account.address],
	})
	if (wethBalanceAttoEth < maximumInitialAttoWeth) {
		await wrapWeth(client, maximumInitialAttoWeth - wethBalanceAttoEth)
	}
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: ERC20_APPROVE_ABI,
			functionName: 'approve',
			address: WETH_ADDRESS,
			args: [priceFeed, maximumInitialAttoWeth],
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
		}),
	)
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: ERC20_APPROVE_ABI,
			functionName: 'approve',
			address: reputationTokenAddress,
			args: [priceFeed, maximumAmount2],
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
		}),
	)
	return { maximumAmount2, maximumInitialAttoWeth, minimumToken1ReportAttoEth, proposedRepPerEthPrice, requestedInitialAttoWeth }
}

export const requestPrice = async (client: WriteClient, priceFeed: Address) => {
	const costAttoEth = await getRequestPriceCostAttoEth(client, priceFeed)
	return await requestPriceWithValue(client, priceFeed, costAttoEth, await getDefaultInitialReportPrice(client, priceFeed))
}

export const requestPriceWithValue = async (client: WriteClient, priceFeed: Address, value: bigint, proposedRepPerEthPrice?: bigint, requestedInitialAttoWeth = 0n, bountyAttoEth = value) => {
	const resolvedInitialReportPrice = proposedRepPerEthPrice ?? (await getDefaultInitialReportPrice(client, priceFeed))
	const { minimumToken1ReportAttoEth } = await fundCoordinatorInitialReport(client, priceFeed, resolvedInitialReportPrice, requestedInitialAttoWeth)
	const budget = requestedInitialAttoWeth > minimumToken1ReportAttoEth ? requestedInitialAttoWeth : minimumToken1ReportAttoEth
	return await writeContractAndWait(client, () =>
		client.writeContract({
			abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
			functionName: 'requestSecurityPoolPrice',
			address: priceFeed,
			args: [resolvedInitialReportPrice, budget, bountyAttoEth],
			value,
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
		}),
	)
}

export const recoverSettledPendingReport = async (client: WriteClient, priceFeed: Address) =>
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
			functionName: 'recoverSettledPendingReport',
			address: priceFeed,
			args: [],
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
		}),
	)

export const getPendingReportId = async (client: ReadClient, priceFeed: Address) =>
	await client.readContract({
		abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
		functionName: 'pendingReportId',
		address: priceFeed,
		args: [],
	})

/** The pending candidate's base-fee ceiling; zero once no report is pending. */
export const getPendingReportMaxSettlementBaseFee = async (client: ReadClient, priceFeed: Address) => {
	const [, maxSettlementBaseFee] = await client.readContract({
		abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
		functionName: 'reportCandidates',
		address: priceFeed,
		args: [await getPendingReportId(client, priceFeed)],
	})
	return maxSettlementBaseFee
}

export const getIsPriceValid = async (client: ReadClient, priceFeed: Address) =>
	await client.readContract({
		abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
		functionName: 'isPriceValid',
		address: priceFeed,
		args: [],
	})

interface ExtraReportData {
	stateHash: Hex
	callbackContract: Address
	numReports: number
	callbackGasLimit: number
	protocolFeeRecipient: Address
	trackDisputes: boolean
}

interface ReportStatus {
	currentAmount1: bigint
	currentAmount2: bigint
	currentReporter: Address
	reportTimestamp: bigint
	settlementTimestamp: bigint
	initialReporter: Address
	lastReportOppoTime: bigint
}

type OpenOracleEventState = {
	initial: OpenOracleStatePreimage
	latest: OpenOracleStatePreimage
	reportCount: number
	settlementBlockNumber: bigint | undefined
}

function compareOpenOracleLogs(left: TransactionLog, right: TransactionLog) {
	const leftBlock = left.blockNumber ?? -1n
	const rightBlock = right.blockNumber ?? -1n
	if (leftBlock !== rightBlock) return leftBlock < rightBlock ? -1 : 1
	const leftIndex = left.logIndex ?? -1n
	const rightIndex = right.logIndex ?? -1n
	if (leftIndex === rightIndex) return 0
	return leftIndex < rightIndex ? -1 : 1
}

export const loadOpenOracleEventState = async (client: ReadClient, reportId: bigint): Promise<OpenOracleEventState> => {
	const address = getInfraContractAddresses().openOracle
	const logs = await client.getLogs({ address, fromBlock: 0n })
	let state: OpenOracleEventState | undefined
	for (const log of [...logs].sort(compareOpenOracleLogs)) {
		const signature = log.topics[0]?.toLowerCase()
		const reportIdTopic = log.topics[1]
		if (reportIdTopic === undefined || BigInt(reportIdTopic) !== reportId) continue
		if (signature === OPEN_ORACLE_REPORT_SUBMITTED_TOPIC.toLowerCase() || signature === OPEN_ORACLE_REPORT_DISPUTED_TOPIC.toLowerCase()) {
			const preimage = decodeOpenOracleStatePreimage(log.data, reportId)
			state = state === undefined ? { initial: preimage, latest: preimage, reportCount: 1, settlementBlockNumber: undefined } : { ...state, latest: preimage, reportCount: state.reportCount + 1 }
		} else if (signature === OPEN_ORACLE_REPORT_SETTLED_TOPIC.toLowerCase() && state !== undefined) {
			state.settlementBlockNumber = log.blockNumber ?? undefined
		}
	}
	if (state === undefined) throw new Error(`OpenOracle report ${reportId.toString()} does not exist`)
	if (state.settlementBlockNumber !== undefined) {
		const block = await client.getBlock({ blockNumber: state.settlementBlockNumber })
		const settlementTimestamp = hasOpenOracleFlag(state.latest.game, OPEN_ORACLE_FLAG_TIME_TYPE) ? block.timestamp : state.settlementBlockNumber
		state.latest = { ...state.latest, game: { ...state.latest.game, settlementTimestamp } }
	}
	return state
}

export const getOpenOracleExtraData = async (client: ReadClient, extraDataId: bigint): Promise<ExtraReportData> => {
	const state = await loadOpenOracleEventState(client, extraDataId)
	const stateHash = await client.readContract({
		abi: statoblast_openOracle_OpenOracle_OpenOracle.abi,
		functionName: 'oracleGame',
		address: getInfraContractAddresses().openOracle,
		args: [extraDataId],
	})
	return {
		stateHash,
		callbackContract: state.latest.game.callbackContract,
		numReports: state.reportCount,
		callbackGasLimit: Number.parseInt(state.latest.game.callbackGasLimit.toString(), 10),
		protocolFeeRecipient: state.latest.game.protocolFeeRecipient,
		trackDisputes: hasOpenOracleFlag(state.latest.game, OPEN_ORACLE_FLAG_TRACK_DISPUTES),
	}
}

export const getOpenOracleReportStatus = async (client: ReadClient, reportId: bigint): Promise<ReportStatus> => {
	const state = await loadOpenOracleEventState(client, reportId)
	return {
		currentAmount1: state.latest.game.currentAmount1,
		currentAmount2: state.latest.game.currentAmount2,
		currentReporter: state.latest.game.currentReporter,
		reportTimestamp: state.latest.game.reportTimestamp,
		settlementTimestamp: state.latest.game.settlementTimestamp,
		initialReporter: state.initial.game.currentReporter,
		lastReportOppoTime: state.latest.game.lastReportOppoTime,
	}
}

export const openOracleSettle = async (client: WriteClient, reportId: bigint) => {
	const state = await loadOpenOracleEventState(client, reportId)
	return await writeContractAndWait(client, () =>
		client.writeContract({
			abi: statoblast_openOracle_OpenOracle_OpenOracle.abi,
			functionName: 'settle',
			address: getInfraContractAddresses().openOracle,
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
			args: [reportId, getOpenOracleGameTuple(state.latest.game), getOpenOracleHelperTuple(state.latest.helper)],
		}),
	)
}

/// Withdraws a settled, undisputed shared-feed report's funding from the sponsor's OpenOracle
/// internal balance. Only the exact settled amounts are withdrawn, so credit from other reports stays.
export const withdrawSettledReportFunding = async (client: WriteClient, reportId: bigint) => {
	const { game } = (await loadOpenOracleEventState(client, reportId)).latest
	if (game.currentReporter.toLowerCase() !== client.account.address.toLowerCase()) throw new Error(`Report ${reportId} is credited to ${game.currentReporter}, not ${client.account.address}`)
	for (const [token, amount] of [
		[game.token1, game.currentAmount1],
		[game.token2, game.currentAmount2],
	] as const) {
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_openOracle_OpenOracle_OpenOracle.abi, functionName: 'withdraw', address: getInfraContractAddresses().openOracle, args: [token, amount] }))
	}
}

export const openOracleSettleWithGasPrice = async (client: WriteClient, reportId: bigint, gasPrice: bigint) => {
	const state = await loadOpenOracleEventState(client, reportId)
	return await writeContractAndWait(client, () =>
		client.writeContract({
			abi: statoblast_openOracle_OpenOracle_OpenOracle.abi,
			functionName: 'settle',
			address: getInfraContractAddresses().openOracle,
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
			gasPrice,
			args: [reportId, getOpenOracleGameTuple(state.latest.game), getOpenOracleHelperTuple(state.latest.helper)],
		}),
	)
}

export const getRequestPriceCostAttoEth = async (client: ReadClient, priceFeed: Address) =>
	await client.readContract({
		abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
		functionName: 'getRequestPriceCostAttoEth',
		address: priceFeed,
		args: [],
	})

export const wrapWeth = async (client: WriteClient, amount: bigint) => {
	const wethAbi = [
		{
			type: 'function',
			name: 'deposit',
			stateMutability: 'payable',
			inputs: [],
			outputs: [],
		},
	]
	return await writeContractAndWait(client, () =>
		client.writeContract({
			abi: wethAbi,
			address: WETH_ADDRESS,
			functionName: 'deposit',
			value: amount,
		}),
	)
}

interface ReportMeta {
	exactToken1Report: bigint
	escalationHalt: bigint
	fee: bigint
	settlerRewardAttoEth: bigint
	token1: Address
	settlementTime: bigint
	token2: Address
	timeType: boolean
	feePercentage: bigint
	protocolFee: bigint
	multiplier: bigint
	disputeDelay: bigint
}

export const getOpenOracleReportMeta = async (client: ReadClient, reportId: bigint): Promise<ReportMeta> => {
	const state = await loadOpenOracleEventState(client, reportId)
	const game = state.latest.game
	return {
		exactToken1Report: state.initial.game.currentAmount1,
		escalationHalt: game.escalationHalt,
		fee: 0n,
		settlerRewardAttoEth: game.settlerRewardAttoEth,
		token1: game.token1,
		settlementTime: game.settlementTime,
		token2: game.token2,
		timeType: hasOpenOracleFlag(game, OPEN_ORACLE_FLAG_TIME_TYPE),
		feePercentage: game.feePercentage,
		protocolFee: game.protocolFee,
		multiplier: game.multiplier,
		disputeDelay: game.disputeDelay,
	}
}

export const getLastPrice = async (client: ReadClient, priceFeed: Address) =>
	await client.readContract({
		abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi,
		functionName: 'lastPrice',
		address: priceFeed,
		args: [],
	})

export const balanceOfShares = async (client: ReadClient, shareTokenAddress: Address, universeId: bigint, account: Address) =>
	await client.readContract({
		abi: statoblast_tokens_ShareToken_ShareToken.abi,
		functionName: 'balanceOfShares',
		address: shareTokenAddress,
		args: [universeId, account],
	})

const getTokenId = (universeId: bigint, outcome: QuestionOutcome) => {
	const universeMask = (1n << 248n) - 1n
	return ((universeId & universeMask) << 8n) | (BigInt(outcome) & 255n)
}

export const migrateShares = async (client: WriteClient, shareTokenAddress: Address, fromUniverseId: bigint, outcome: QuestionOutcome, targetOutcomeIndexes: (number | bigint)[]) =>
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: statoblast_tokens_ShareToken_ShareToken.abi,
			functionName: 'migrate',
			address: shareTokenAddress,
			args: [getTokenId(fromUniverseId, outcome), targetOutcomeIndexes.map(value => BigInt(value))],
			gas: HIGH_GAS_SIMULATOR_WRITE_GAS,
		}),
	)

/** Supply of one share token id, rebuilt from its mint and burn events: the token keeps no supply on-chain. */
export const shareTokenSupply = async (client: Pick<WriteClient, 'getLogs'>, shareTokenAddress: Address, tokenId: bigint) => {
	const abi = statoblast_tokens_ShareToken_ShareToken.abi
	const transferTopics = new Set([
		toEventSelector(parseAbiItem('event TransferSingle(address indexed operator, address indexed from, address indexed to, uint256 id, uint256 value)')),
		toEventSelector(parseAbiItem('event TransferBatch(address indexed operator, address indexed from, address indexed to, uint256[] ids, uint256[] values)')),
	])
	const logs = await client.getLogs({ address: shareTokenAddress, fromBlock: 0n })
	const minted = (from: Address, to: Address, amount: bigint) => (from === zeroAddress ? amount : 0n) - (to === zeroAddress ? amount : 0n)
	let supply = 0n
	for (const log of logs) {
		const topic = log.topics[0]
		if (topic === undefined || !transferTopics.has(topic)) continue
		const event = decodeEventLog({ abi, data: log.data, topics: log.topics })
		if (event.eventName === 'TransferSingle') {
			if (event.args.id === tokenId) supply += minted(getAddress(event.args.from), getAddress(event.args.to), event.args.value)
		} else if (event.eventName === 'TransferBatch') {
			const { from, to, ids, values } = event.args
			if (ids.length !== values.length) throw new Error('Malformed TransferBatch event')
			for (let index = 0; index < ids.length; index++) {
				const value = values[index]
				if (value === undefined) throw new Error('TransferBatch value missing')
				if (ids[index] === tokenId) supply += minted(getAddress(from), getAddress(to), value)
			}
		}
	}
	return supply
}

/** Supply of one outcome's shares in `universeId`, rebuilt from mint and burn events. */
export const outcomeShareSupply = async (client: Pick<WriteClient, 'getLogs'>, shareTokenAddress: Address, universeId: bigint, outcome: number | bigint) => await shareTokenSupply(client, shareTokenAddress, (universeId << 8n) | BigInt(outcome))
