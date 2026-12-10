import { deployment as deploymentCopy } from '../copy/securityPoolTransactions.js'
import { registrationForkThresholdTooLow } from '../copy/securityPool.js'
import { poolErrors, contractCodeUnverified, contractSettingsMismatch } from '../copy/protocolErrors.js'
import { currentStateCheckFailed } from '@zoltar/ui-core-shared/copy/transaction.js'
import { withTimeout } from '@zoltar/ui-core-shared/lib/promise.js'
import { getMulticall3Address } from '@zoltar/ui-zoltar-shared/protocol/zoltarDeploymentHelpers.js'
import type { PublicClient } from '@zoltar/core-shared/evm/ethereum'
import { collateralPresentation } from './collateral.js'
import { nonDecisionThresholdAttoRep } from '@zoltar/statoblast-shared/escalationGame/escalationMath'
import { checksTransactionReview } from './reviewedClient.js'
import { encodeAbiParameters, encodeFunctionData, getAddress, parseAbi, parseAbiParameters, zeroAddress, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import {
	buildSecurityPoolDeploymentRequest,
	securityPoolAddressFromDeploymentLogs,
	loadSecurityPoolCapitalSnapshot,
	loadSecurityPoolClaimableEarnings,
	addressCloneBindings,
	boundCloneRuntimeCode,
	capitalCloneBindings,
	feeStreamsCloneBindings,
	verifyBoundCloneCode,
	verifyBoundCloneOf,
	SECURITY_POOL_BINDING_WORDS,
	type SecurityPoolReadClient,
	type SecurityPoolEconomicsConfig,
	type SecurityPoolOriginConfig,
} from '@zoltar/statoblast-shared/statoblast/securityPool'
import type { ReadClient, WriteClient } from '@zoltar/ui-core-shared/wallet/clients.js'
import { Zoltar_Zoltar } from '@zoltar/ui-core-shared/contractArtifact.js'
import { ABIS } from '@zoltar/ui-core-shared/abis.js'
import { waitForSubmittedTransactionReceipt, type SubmittedTransactionReceiptOptions } from '@zoltar/ui-core-shared/transactions/transactionReceipt.js'
import { statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact, statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact } from '../contractArtifact.js'
import { getInfraContractAddresses, getSecurityPoolImplementationAddress } from './deploymentHelpers.js'
import { invalidPool, missingPoolContract } from '../copy/watchlist.js'
import { positionNeedsConfirmedBlock, transactionOwnerRequired } from '../copy/securityPool.js'
import { requireAddressValue, requireBigintValue } from './decoders.js'
import { readRequiredMulticall } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import { loadSecurityPoolAdmission } from './securityPoolAdmission.js'

export type SecurityPoolTransaction = {
	account: Address
	to?: Address
	data: Hex
	value?: bigint
	gas?: bigint
	nonce?: bigint
	reviewDescription?: string
	readReviewRows?: (() => readonly { label: string; value: string }[]) | undefined
	validateBeforeSubmit?: () => Promise<void>
	refreshReviewData?: () => Promise<Hex>
}
const linksAbi = parseAbi([
	'function zoltar() view returns (address)',
	'function ledger() view returns (address)',
	'function feeStreams() view returns (address)',
	'function lifecycleDelegate() view returns (address)',
	'function repairAuctionDelegate() view returns (address)',
	'function repairAuctionImplementation() view returns (address)',
	'function services() view returns (address)',
	'function forkAuthority() view returns (address)',
	'function getRepToken(uint248 universeId) view returns (address)',
	'function getForkTime(uint248 universeId) view returns (uint256)',
	'function isSecurityPool(address securityPool) view returns (bool)',
])

export function verifyRuntimeCode(actual: Hex | undefined, expected: Hex, references: Readonly<Record<string, readonly { start: number; length: number }[]>>, label: string) {
	if (actual === undefined || actual.length !== expected.length) throw new Error(contractCodeUnverified(label))
	for (const entries of Object.values(references)) {
		let immutableValue: string | undefined
		for (const entry of entries) {
			const value = actual.slice(2 + entry.start * 2, 2 + (entry.start + entry.length) * 2).toLowerCase()
			if (immutableValue !== undefined && immutableValue !== value) throw new Error(contractSettingsMismatch(label))
			immutableValue = value
		}
	}
	const mask = (code: string) => {
		let masked = code.toLowerCase()
		for (const entry of Object.values(references).flat()) {
			const start = 2 + entry.start * 2
			const length = entry.length * 2
			if (start < 2 || start + length > code.length) throw new Error(poolErrors.deploymentCode)
			masked = masked.slice(0, start) + '0'.repeat(length) + masked.slice(start + length)
		}
		return masked
	}
	if (mask(actual) !== mask(expected)) throw new Error(contractCodeUnverified(label))
}

/** Verify that `securityPool` is a clone of the canonical security pool implementation; the factory authenticates its configuration. */
export async function verifySecurityPoolClone(client: Pick<ReadClient, 'getCode'>, securityPool: Address, blockNumber: bigint) {
	verifyBoundCloneOf(await client.getCode({ address: securityPool, blockNumber }), getSecurityPoolImplementationAddress(), SECURITY_POOL_BINDING_WORDS, 'security pool')
}

/** Verify that `address` is the canonical bound clone of a shared module implementation with the expected bindings. */
async function verifyModuleClone(client: Pick<ReadClient, 'getCode'>, address: Address, implementation: Address, bindings: Hex, label: string, blockNumber: bigint) {
	verifyBoundCloneCode(await client.getCode({ address, blockNumber }), boundCloneRuntimeCode(implementation, bindings), label)
}

/** A commitment index clone is bound to its capital ledger. */
export async function verifyCapitalModuleClone(client: Pick<ReadClient, 'getCode'>, address: Address, implementation: Address, ledger: Address, label: string, blockNumber: bigint) {
	await verifyModuleClone(client, address, implementation, addressCloneBindings(ledger), label, blockNumber)
}

/** A fee streams clone binds its capital ledger and the security pool's purchase- and resolution-fee periods. */
export async function verifyFeeStreamsClone(client: ReadClient, securityPool: Address, address: Address, ledger: Address, blockNumber: bigint) {
	const [purchaseFeePeriod, resolutionFeePeriod] = await Promise.all([
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'purchaseFeePeriod', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'resolutionFeePeriod', blockNumber }),
	])
	await verifyModuleClone(client, address, getInfraContractAddresses().securityPoolCapitalFeeStreamsImplementation, feeStreamsCloneBindings({ capitalLedger: ledger, purchaseFeePeriod, resolutionFeePeriod }), 'pool fees contract', blockNumber)
}

/** A capital ledger clone binds its universe, REP token, pool, protocol, pool economics, the shared capital delegates, and the pool's services and fork coordinator. */
export async function verifyCapitalLedgerClone(client: ReadClient, securityPool: Address, ledger: Address, universeId: bigint, repToken: Address, blockNumber: bigint) {
	const infrastructure = getInfraContractAddresses()
	const [securityMultiplierBps, minimumCommitmentAttoEth, services, forkAuthority] = await Promise.all([
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'statoblastSecurityMultiplierBps', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'minimumCommitmentAttoEth', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'services', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'forkController', blockNumber }),
	])
	const bindings = capitalCloneBindings({
		universeId,
		repToken,
		securityPool,
		zoltar: infrastructure.zoltar,
		securityMultiplierBps,
		minimumCommitmentAttoEth,
		lifecycleDelegate: infrastructure.securityPoolCapitalLifecycleDelegate,
		repairAuctionDelegate: infrastructure.securityPoolCapitalRepairAuctionDelegate,
		services,
		forkAuthority,
	})
	await verifyModuleClone(client, ledger, infrastructure.securityPoolCapitalLedgerImplementation, bindings, 'capital contract', blockNumber)
}

/**
 * The canonical factory deploys every security pool from its pinned creation code and shared module implementations,
 * sets it up completely in the same transaction, and records it.
 * Runtime code alone proves nothing about the constructor arguments, so this record is what authenticates the modules.
 */
export async function requireCanonicalSecurityPool(client: Pick<ReadClient, 'readContract'>, securityPool: Address, blockNumber: bigint, readUnverifiedCode?: ReadClient['getCode']) {
	const recorded = await client.readContract({ address: getInfraContractAddresses().securityPoolFactory, abi: linksAbi, functionName: 'isSecurityPool', args: [securityPool], blockNumber })
	if (recorded === true) return
	if (readUnverifiedCode === undefined) throw new Error(poolErrors.poolUnverified)
	const code = await readUnverifiedCode({ address: securityPool, blockNumber })
	throw new Error(code === undefined || code === '0x' ? missingPoolContract : invalidPool)
}

export async function isUniverseForked(client: Pick<ReadClient, 'readContract'>, universeId: bigint) {
	const address = getInfraContractAddresses().zoltar
	const repToken = requireAddressValue(await client.readContract({ abi: Zoltar_Zoltar.abi, address, functionName: 'getRepToken', args: [universeId] }), 'origin REP token')
	if (repToken === zeroAddress) throw new Error(deploymentCopy.originMissing)
	const forkTime = requireBigintValue(await client.readContract({ abi: linksAbi, address, functionName: 'getForkTime', args: [universeId] }), 'universe fork time')
	if (forkTime !== 0n) return true
	const [thresholdValue, supplyValue] = await Promise.all([client.readContract({ abi: Zoltar_Zoltar.abi, address, functionName: 'getForkThresholdAttoRep', args: [universeId] }), client.readContract({ abi: Zoltar_Zoltar.abi, address, functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [universeId] })])
	const threshold = nonDecisionThresholdAttoRep(requireBigintValue(thresholdValue, 'fork threshold'))
	const supply = requireBigintValue(supplyValue, 'universe REP supply')
	const supplyDeposit = supply / 10_000_000n
	const initialDeposit = supplyDeposit > 10n ** 18n ? supplyDeposit : 10n ** 18n
	if (threshold <= initialDeposit) throw new Error(registrationForkThresholdTooLow)
	return false
}

/**
 * Authenticate the actual custody tree before offering approvals or transactions.
 * `fromDirectLink` explains an address that is not a canonical security pool instead of reporting a generic failure.
 */
export async function loadSecurityPoolAccount(client: ReadClient, securityPool: Address, owner: Address | undefined, universeId: bigint, questionStart = 0n, admissionStart = 0n, includeQuestions = true, fromDirectLink = false) {
	const anchor = await client.getBlock()
	const blockNumber = anchor.number
	if (blockNumber === undefined || anchor.hash === undefined) throw new Error(positionNeedsConfirmedBlock)
	await requireCanonicalSecurityPool(client, securityPool, blockNumber, fromDirectLink ? request => client.getCode(request) : undefined)
	const snapshot = await loadSecurityPoolCapitalSnapshot({ client: securityPoolReadClient(client), securityPool, owner, universeId, blockNumber })
	if (snapshot.blockHash !== anchor.hash) throw new Error(poolErrors.poolChanged)
	await verifySecurityPoolClone(client, securityPool, blockNumber)
	const [factory, zoltar, originUniverseId, admissionAddress, settlement, reporters, forkController, feeStreamsValue, lifecycleValue, services, capitalServicesValue, capitalForkValue, questionCount, auctionDelegateValue, auctionImplementationValue] = await Promise.all([
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'factory', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'zoltar', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'originUniverseId', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'questionAdmissionPolicy', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'settlement', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'reporters', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'forkController', blockNumber }),
		client.readContract({ address: snapshot.capitalLedger, abi: linksAbi, functionName: 'feeStreams', blockNumber }),
		client.readContract({ address: snapshot.capitalLedger, abi: linksAbi, functionName: 'lifecycleDelegate', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'services', blockNumber }),
		client.readContract({ address: snapshot.capitalLedger, abi: linksAbi, functionName: 'services', blockNumber }),
		client.readContract({ address: snapshot.capitalLedger, abi: linksAbi, functionName: 'forkAuthority', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'questionCount', blockNumber }),
		client.readContract({ address: snapshot.capitalLedger, abi: linksAbi, functionName: 'repairAuctionDelegate', blockNumber }),
		client.readContract({ address: securityPool, abi: linksAbi, functionName: 'repairAuctionImplementation', blockNumber }),
	])
	const feeStreams = requireAddressValue(feeStreamsValue, 'pool fees contract')
	const infrastructure = getInfraContractAddresses()
	if (getAddress(factory) !== getAddress(infrastructure.securityPoolFactory) || getAddress(zoltar) !== getAddress(infrastructure.zoltar)) throw new Error(poolErrors.protocolMismatch)
	// The capital ledger clone binds these delegates; this check reports a mismatch before the clone verification does.
	if (getAddress(requireAddressValue(lifecycleValue, 'pool setup contract')) !== getAddress(infrastructure.securityPoolCapitalLifecycleDelegate) || getAddress(requireAddressValue(auctionDelegateValue, 'pool auction contract')) !== getAddress(infrastructure.securityPoolCapitalRepairAuctionDelegate))
		throw new Error(poolErrors.capitalDelegatesMismatch)
	if (getAddress(requireAddressValue(auctionImplementationValue, 'auction contract')) !== getAddress(infrastructure.securityPoolRepairAuctionImplementation)) throw new Error(poolErrors.auctionContractMismatch)
	if (requireAddressValue(capitalServicesValue, 'pool operations address') !== getAddress(services)) throw new Error(poolErrors.poolServicesMismatch)
	if (requireAddressValue(capitalForkValue, 'fork settings for pool capital') !== getAddress(forkController)) throw new Error(poolErrors.poolForkMismatch)
	const start = questionStart > questionCount ? 0n : questionStart
	const collateralToken = await client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'collateralToken', blockNumber })
	const collateral = collateralPresentation(collateralToken)
	const [walletCollateral, collateralAllowance] = await Promise.all([
		owner === undefined ? 0n : client.readContract({ address: collateralToken, abi: ABIS.mainnet.erc20, functionName: 'balanceOf', args: [owner], blockNumber }),
		owner === undefined ? 0n : client.readContract({ address: collateralToken, abi: ABIS.mainnet.erc20, functionName: 'allowance', args: [owner, services], blockNumber }),
	])
	const [questions, admission, walletAttoRep, allowanceAttoRep, walletAttoEth, bookValue, minimumOutcomeRate] = await Promise.all([
		includeQuestions ? client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'getQuestions', args: [start, 64n], blockNumber }) : [],
		loadSecurityPoolAdmission(client, admissionAddress, originUniverseId, blockNumber, admissionStart),
		owner === undefined ? 0n : client.readContract({ address: snapshot.repToken, abi: ABIS.mainnet.erc20, functionName: 'balanceOf', args: [owner], blockNumber }),
		owner === undefined ? 0n : client.readContract({ address: snapshot.repToken, abi: ABIS.mainnet.erc20, functionName: 'allowance', args: [owner, snapshot.capitalLedger], blockNumber }),
		owner === undefined ? 0n : client.getBalance({ address: owner, blockNumber }),
		client.readContract({ address: settlement, abi: linksAbi, functionName: 'ledger', blockNumber }),
		client.readContract({ address: securityPool, abi: securityPoolArtifact.abi, functionName: 'minimumOutcomeRate', blockNumber }),
	])
	const book = requireAddressValue(bookValue, 'payout records')
	const poolBinding = addressCloneBindings(securityPool)
	await Promise.all([
		verifyCapitalLedgerClone(client, securityPool, snapshot.capitalLedger, universeId, snapshot.repToken, blockNumber),
		verifyCapitalModuleClone(client, snapshot.commitmentIndex, infrastructure.securityPoolCommitmentIndexImplementation, snapshot.capitalLedger, 'pool capacity contract', blockNumber),
		verifyFeeStreamsClone(client, securityPool, feeStreams, snapshot.capitalLedger, blockNumber),
		verifyModuleClone(client, settlement, infrastructure.securityPoolSettlementImplementation, encodeAbiParameters(parseAbiParameters('address, address'), [securityPool, collateralToken]), 'payout contract', blockNumber),
		verifyModuleClone(client, book, infrastructure.securityPoolSettlementBookImplementation, encodeAbiParameters(parseAbiParameters('address, uint256'), [settlement, minimumOutcomeRate]), 'payout records', blockNumber),
		verifyModuleClone(client, reporters, infrastructure.securityPoolReporterLedgerImplementation, encodeAbiParameters(parseAbiParameters('address, address'), [securityPool, zoltar]), 'reporting contract', blockNumber),
		verifyModuleClone(client, forkController, infrastructure.securityPoolForkCoordinatorImplementation, encodeAbiParameters(parseAbiParameters('address, address, uint248'), [securityPool, zoltar, originUniverseId]), 'fork contract', blockNumber),
		verifyModuleClone(client, services, infrastructure.securityPoolServicesImplementation, poolBinding, 'pool operations contract', blockNumber),
	])
	if (requireAddressValue(await client.readContract({ address: zoltar, abi: linksAbi, functionName: 'getRepToken', args: [universeId], blockNumber }), 'universe REP token') !== snapshot.repToken) throw new Error(poolErrors.modulesMismatch)

	const [block, chainId] = await Promise.all([client.getBlock({ blockNumber }), client.getChainId()])
	if (block.hash !== snapshot.blockHash || chainId !== snapshot.chainId) throw new Error(poolErrors.poolChanged)
	// The credited amounts stand in when the preview fails: the account stays usable and claiming still pays the full amount.
	const [claimableEarnings, liquidationDuration] = await Promise.all([
		owner === undefined ? undefined : loadSecurityPoolClaimableEarnings(snapshot, async (contracts, block) => await readRequiredMulticall(client, contracts, block)).catch(() => undefined),
		client
			.readContract({ address: snapshot.commitmentIndex, abi: indexArtifact.abi, functionName: 'LIQUIDATION_AUCTION_DURATION', blockNumber })
			.then(value => requireBigintValue(value, 'liquidation duration'))
			.catch(() => undefined),
	])
	return {
		...snapshot,
		...(claimableEarnings === undefined ? {} : { claimableEarnings }),
		...(liquidationDuration === undefined ? {} : { liquidationDuration }),
		collateralToken,
		collateral,
		walletCollateral,
		collateralAllowance,
		services,
		originUniverseId,
		questionAdmissionPolicy: admissionAddress,
		admission,
		questions,
		questionCount,
		questionStart: start,
		walletAttoRep,
		allowanceAttoRep,
		walletAttoEth,
		forkController,
	}
}
export type SecurityPoolAccountSnapshot = Awaited<ReturnType<typeof loadSecurityPoolAccount>>

export function securityPoolCreationRequest(owner: Address, origin: SecurityPoolOriginConfig, maximumQuestionHorizonSeconds: bigint, questionAdmissionPolicy: Address, economics: SecurityPoolEconomicsConfig) {
	return buildSecurityPoolDeploymentRequest({ owner, origin, maximumQuestionHorizonSeconds, questionAdmissionPolicy, economics, factory: getInfraContractAddresses().securityPoolFactory })
}
/** The factory creates the security pool, so its address comes from the factory's deployment event, not the receipt. */
export function securityPoolAddressFromCreationReceipt(receipt: { logs: Parameters<typeof securityPoolAddressFromDeploymentLogs>[0] }) {
	return securityPoolAddressFromDeploymentLogs(receipt.logs, getInfraContractAddresses().securityPoolFactory)
}
export function securityPoolContractRequest(account: Address, to: Address, functionName: string, args: readonly unknown[] = []): SecurityPoolTransaction {
	return { account, to, value: 0n, data: encodeFunctionData({ abi: securityPoolArtifact.abi, functionName, args }) }
}

export async function sendSecurityPoolTransaction(client: WriteClient, request: SecurityPoolTransaction, title: string, validate: () => Promise<void> = async () => undefined, receiptOptions?: SubmittedTransactionReceiptOptions) {
	const captured = { ...request }
	if (getAddress(captured.account) !== getAddress(client.account.address)) throw new Error(transactionOwnerRequired)
	const validateCaptured = async () => {
		await validate()
		await captured.validateBeforeSubmit?.()
	}
	const gas = captured.gas === undefined ? {} : { gas: captured.gas }
	const simulate = () => withTimeout(client.call({ account: client.account, to: captured.to, data: captured.data, value: captured.value, ...gas }), 15_000, currentStateCheckFailed)
	const reviewChecksTransaction = checksTransactionReview(client)
	if (!reviewChecksTransaction) {
		await validateCaptured()
		await simulate()
	}
	const checkedAt = performance.now()
	const review = { functionName: title, contractAddress: captured.to, data: captured.data, value: captured.value, reviewTitle: title, reviewDescription: captured.reviewDescription, ...gas }
	client.onTransactionPlan?.([
		{
			...review,
			requireReview: true,
			readReviewRows: captured.readReviewRows,
			...(captured.refreshReviewData === undefined ? {} : { refreshReviewData: captured.refreshReviewData }),
			validateBeforeSubmit: async () => {
				await validateCaptured()
				if (!reviewChecksTransaction && performance.now() - checkedAt > 30_000) await simulate()
			},
		},
	])
	client.onTransactionPrepared?.({ ...review, args: undefined, chainName: client.chain.name, account: client.account })
	const hash = await client.sendTransaction({ to: captured.to, data: captured.data, value: captured.value, nonce: captured.nonce, ...gas })
	const result = await waitForSubmittedTransactionReceipt(client, hash, receiptOptions)
	return { hash: result.hash, receipt: result.receipt }
}

export function securityPoolReadClient(client: ReadClient): SecurityPoolReadClient & Pick<PublicClient, 'multicall'> {
	return {
		multicall: parameters => client.multicall({ ...parameters, multicallAddress: getMulticall3Address() }),
		getChainId: () => client.getChainId(),
		getCode: parameters => client.getCode(parameters),
		readContract: parameters => client.readContract(parameters),
		getBlock: async parameters => {
			const block = await client.getBlock(parameters)
			if (block.number === undefined || block.hash === undefined) throw new Error(poolErrors.poolReadBlock)
			return { number: block.number, hash: block.hash, timestamp: block.timestamp, baseFeePerGas: block.baseFeePerGas }
		},
	}
}
