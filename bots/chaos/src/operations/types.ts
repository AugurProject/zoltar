import type { SecurityPoolCapitalSnapshot } from './security-pool-types.ts'
import type { ForkedCarryWithdrawalPresenceSnapshot, ForkedCarryWithdrawalSnapshot } from './carry-types.ts'
import type { UniverseUniswapSnapshot } from './uniswap-types.ts'
import type { OperationInputValues } from './input-values.ts'
import type { OperationDefinition } from './operation-definition.ts'
export type { OperationDefinition } from './operation-definition.ts'
import type { Address, Hash, Hex } from '@zoltar/bot-shared/ethereum'
import type { CanonicalUintString } from '../core/units.ts'

export type ChaosEcosystem = 'zoltar' | 'statoblast' | 'open-oracle' | 'trading'
export type OperationRisk = 'low' | 'medium' | 'high' | 'irreversible'
export type OperationClassification = 'selectable' | 'prerequisite' | 'lifecycle-obligation' | 'role-restricted' | 'excluded-dangerous'
export type OperationAbiEntryKind = 'fallback' | 'function' | 'receive'

interface SnapshotAnchor {
	baseFeePerGas: CanonicalUintString
	blockNumber: string
	blockHash: Hash
	timestamp: string
}

export interface TokenInventory {
	address: Address
	symbol: string
	balance: string
	allowances: Record<string, string>
	openOracleCredit: string
	/**
	 * Anchored OpenOracle internal allowance from this wallet to itself.
	 */
	openOracleInternalAllowanceToSelf: string
}

export interface ShareInventory {
	shareToken: Address
	universeId: string
	invalid: string
	yes: string
	no: string
	isApprovedForAll: Record<string, boolean>
	/** Already-minted child shares, keyed as `<sourceOutcome>:<targetForkOutcome>`. */
	migrationProgressByRoute: Record<string, string>
}

interface LpInventory {
	pair: Address
	balance: string
	allowanceToRouter: string
}

interface WalletInventory {
	address: Address
	ethBalanceAttoEth: CanonicalUintString
	openOracleEthCredit: string
	tokens: TokenInventory[]
	shares: ShareInventory[]
	lpTokens: LpInventory[]
}

export interface UniverseSnapshot {
	id: string
	repToken: Address
	forkTime: string
	forkQuestionId: string
	forkThresholdAttoRep: CanonicalUintString
	nonDecisionThresholdAttoRep: CanonicalUintString
	parentUniverseId?: string
	forkingOutcomeIndex?: string
	migrationBalance: string
	/** Canonical cumulative wallet REP split per fork outcome, reconstructed from Zoltar events. */
	migrationRepSplitProgressByOutcome: Record<string, string>
	knownChildOutcomes: string[]
}

export interface QuestionSnapshot {
	id: string
	createdAt: string
	startTime: string
	endTime: string
	numTicks: string
	kind: 'binary' | 'categorical' | 'scalar'
	outcomeLabels: string[]
}

/** Immutable coordinator inputs used to bound inclusion-time oracle funding. */
export interface OracleRequestFundingSnapshot {
	minimumRepReportAttoRep?: CanonicalUintString
	/** Shared feeds budget public settlement at this request-time fee multiplier. */
	settlementBountyMultiplierBps?: CanonicalUintString
	/** Shared feed collateral stake floor, in raw token units. */
	minimumReportCollateral?: CanonicalUintString
	collateralToken?: Address
	escalationHaltMultiplierBps: CanonicalUintString
	initialReportPriorityFeeAttoEthPerGas: CanonicalUintString
	settlementCallbackGasLimit: CanonicalUintString
}

interface DirectEscalationDepositQuoteSnapshot {
	/** Exact REP amount the game preview accepts from the wallet. */
	acceptedAmountAttoRep: CanonicalUintString
	/** Fixed calldata ceiling used by both the anchored preview and mutation. */
	maximumDepositAttoRep: CanonicalUintString
	/** Whether the exact wallet-originated mutation succeeded in anchored simulation. */
	mutationExpectedSuccess: boolean
	/** Exact resulting outcome balance returned by the canonical preview. */
	resultingCumulativeAmountAttoRep: CanonicalUintString
}

export interface PoolSnapshot {
	address: Address
	securityPool: Address
	parent: Address
	universeId: string
	questionId: string
	repToken: Address
	shareToken: Address
	coordinator: Address
	childPoolPreparations: Record<string, { securityPool: Address; branchReady: boolean; sourcePool: Address; sourceGame: Address; childUniverseId: string; childPool: Address; game: Address; historyReady: boolean }>
	/** Canonical price authority, shared by security pool questions. It creates every candidate report. */
	priceFeed: Address
	/** Settlement callback relay the feed binds into each report it creates. */
	reportCallback?: Address
	/** Funding sponsor of each current or retained shared candidate, keyed by report ID. */
	reportSponsors?: Readonly<Record<string, Address>>
	/** Conservative report exposure across this feed at the snapshot block. */
	oracleExposureAttoEth: CanonicalUintString
	escalationGame: Address
	/** Canonical operational-resolution state used to classify inherited carry work. */
	escalationResolved: boolean
	/** Whether the escalation game has installed the inherited carry its claims need. */
	forkCarryInitialized: boolean
	/** Canonical final escalation outcome, or the contract's unresolved sentinel. */
	escalationFinalQuestionResolution: number
	systemState: number
	awaitingForkContinuation: boolean
	questionOutcome: number
	settlementCollateralAttoEth: CanonicalUintString
	purchaseQuote?: { spender: Address; mintAttoEth: CanonicalUintString; feeAttoEth: CanonicalUintString; minimumShares: string } | undefined
	projectedSettlementCollateralAttoEth: CanonicalUintString
	shareTokenSupplyAttoShares: CanonicalUintString
	additionalMintCapacityAttoEth: CanonicalUintString
	securityPoolTime: string
	lastSettlementSecurityPoolTime: string
	escalationRepBalanceAttoRep: CanonicalUintString
	escalationResidualSweepExpectedSuccess: boolean
	requestPriceCostAttoEth: CanonicalUintString
	lastRepPerEthPrice: string
	minimumToken1ReportAttoEth: CanonicalUintString
	oracleRequestFunding: OracleRequestFundingSnapshot
	pendingReportId: string
	pendingReportSettled: boolean
	ownQuestionForkReady: boolean
	ownQuestionForkShortfallAttoRep: CanonicalUintString
	ownQuestionForkSpender: Address
	escalationCanTriggerOwnFork: boolean
	escalationForkContinuation: boolean
	escalationForkCarryFundingComplete: boolean
	escalationForkResumedAt: string
	escalationGameEndTime: string
	escalationHasReachedNonDecision: boolean
	escalationNonDecisionState: number
	initialEscalationGameDepositAttoRep: CanonicalUintString
	escalationStartBondAttoRep: CanonicalUintString
	escalationNonDecisionThresholdAttoRep: CanonicalUintString
	escalationOutcomeBalancesAttoRep: [CanonicalUintString, CanonicalUintString, CanonicalUintString]
	/** Anchored direct-wallet quotes for outcomes Invalid/Yes/No. */
	directEscalationDepositQuotes: [DirectEscalationDepositQuoteSnapshot, DirectEscalationDepositQuoteSnapshot, DirectEscalationDepositQuoteSnapshot]
	/** Maximum arguments proven by anchored simulation for outcomes Invalid/Yes/No. */
	safeEscalationDepositMaximumsAttoRep: [CanonicalUintString, CanonicalUintString, CanonicalUintString]
}

export interface EscalationDepositSnapshot {
	pool: Address
	escalationGame: Address
	vault: Address
	outcome: number
	/** Index in the game's deposit list for `outcome`. */
	depositIndex: string
	/** Game address, outcome and index packed as claims and settlements name the deposit. */
	depositId: string
	amountAttoRep: CanonicalUintString
	claimed: boolean
}

export interface MigrationRepSplitProgressSnapshot {
	universeId: string
	outcomeIndex: string
	childUniverseId: string
	childMigrationRepAmountAttoRep: CanonicalUintString
}

export interface AuctionBidSnapshot {
	bidId: string
	lots: CanonicalUintString
	minimumAttoRepPerLot: CanonicalUintString
	settled: boolean
}

export interface AuctionRefundSnapshot {
	generation: Hash
	pendingAttoEth: CanonicalUintString
}

export interface AuctionSnapshot {
	openingExpectedSuccess: boolean
	collateralToken: Address
	walletCollateral: CanonicalUintString
	collateralAllowance: CanonicalUintString
	address: Address
	engine: Address
	securityPool: Address
	universeId: string
	forkController: Address
	endTime: string
	opened: boolean
	finalized: boolean
	lotAttoEth: CanonicalUintString
	repGrid: CanonicalUintString
	unroundedCollateralAttoRepPerLot: CanonicalUintString
	maximumBidAttoRepPerLot: CanonicalUintString
	maximumAdmissibleBidAttoRepPerLot: CanonicalUintString
	bids: AuctionBidSnapshot[]
	/** The wallet's bids whose unused collateral it can take back at the anchor block. */
	refundableBidIds: string[]
	/** The capital ledger that records this auction's bids as claimed. */
	capital: Address
	/** The wallet's bids the ledger has not marked claimed and can claim at the anchor block. */
	claimableBidIds: string[]
	/** The wallet's bids the ledger has not marked claimed, whether or not a claim succeeds at the anchor block. */
	unclaimedBidIds: string[]
}

export interface OracleGameSnapshot {
	reportId: string
	openOracle: Address
	stateHash: Hash
	currentAmount1: string
	currentAmount2: string
	currentReporter: Address
	reportTimestamp: string
	settlementTime: string
	settlementTimestamp: string
	token1: Address
	token2: Address
	disputeDelay: string
	multiplier: number
	escalationHalt: string
	flags: number
	game: {
		lastReportOppoTime: string
		protocolFeeRecipient: Address
		settlerReward: string
		numReports: number
		feePercentage: number
		callbackContract: Address
		callbackGasLimit: number
		protocolFee: number
	}
	helper: {
		creator: Address
		blockTimestamp: string
		blockNumber: string
	}
	settleAfterTimestamp?: string
	disputeAfterTimestamp?: string
	disputeBeforeTimestamp?: string
}

export interface PairSnapshot {
	address: Address
	pool: Address
	shareToken: Address
	universeId: string
	feeBps: number
	status: number
	yesReserve: string
	noReserve: string
	/** Live ERC-1155 balances used after the pair synchronizes at execution. */
	totalSupply: string
	walletLiquidity: string
}

export interface EcosystemDeployments {
	multicall3?: Address
	zoltar: Address
	questionData: Address
	securityPoolFactory: Address
	questionForker: Address
	openOracle: Address
	weth: Address
	tradingFactory: Address
	tradingRouter: Address
	uniswapV3Factory?: Address | undefined
}

/** Machine-readable reasons why bounded discovery cannot yet authorize execution. */
export type DiscoveryIssue =
	| { kind: 'registry'; collection: 'questions' | 'pools' | 'vaults'; label: string; authenticated: string; canonicalCount: string; residentLimit: string }
	| { kind: 'universe-limit'; retained: number; limit: number }
	| { kind: 'pool-prerequisites'; authenticated: string; canonicalCount: string }
	| { kind: 'share-fanout'; plannedFanout: string; limit: number }

export interface EcosystemSnapshot {
	schemaVersion: 1
	chainId: number
	anchor: SnapshotAnchor
	deployments: EcosystemDeployments
	wallet: WalletInventory
	questions: QuestionSnapshot[]
	universes: UniverseSnapshot[]
	pools: PoolSnapshot[]
	securityPoolCapital: SecurityPoolCapitalSnapshot[]
	escalationDeposits: EscalationDepositSnapshot[]
	/** Verified, unconsumed inherited deposits owned by the configured wallet. */
	forkedCarryWithdrawals?: ForkedCarryWithdrawalSnapshot[]
	/** Complete raw identities used for lifecycle absence confirmation. */
	forkedCarryWithdrawalPresence?: ForkedCarryWithdrawalPresenceSnapshot[]
	auctions: AuctionSnapshot[]
	reports: OracleGameSnapshot[]
	pairs: PairSnapshot[]
	tradingDeployment?: { factory: boolean; router: boolean }
	genesisUniswap?: { factory: boolean; initialized: boolean; liquidity: string; pool?: Address | undefined; proxy: boolean; seeder: boolean }
	universeUniswap?: UniverseUniswapSnapshot
	discoveryIssues: DiscoveryIssue[]
	warnings: string[]
}

export interface EligibilityResult {
	eligible: boolean
	blockers: string[]
}

export type OperationEvidence =
	| { kind: 'event'; emitter: Address; topic0: Hash; signature: string }
	| {
			kind: 'decoded-event-field'
			emitter: Address
			topic0: Hash
			signature: string
			abi: string
			indexed: Record<string, string>
			field: string
			equals: string | number | boolean
			/** A missing receipt event leaves a lifecycle workflow pending for canonical discovery. */
			canonicalLifecycleConfirmation?: true
	  }
	| { kind: 'balance-change'; account: Address; asset: 'ETH' | Address; direction: 'increase' | 'decrease' | 'any' }
	| { kind: 'storage-postcondition'; contract: Address; abi: string; functionName: string; args: Array<string | boolean>; relation: 'changed' | 'equals' | 'greater-than' | 'at-least'; expected?: string }
	| { kind: 'receipt-success' }

/**
 * Maximum principal that a step can debit from the chaos wallet, excluding gas.
 *
 * The executor treats these declarations as fail-closed limits and sums them
 * across a multi-step plan. An ERC-1155 entry identifies one token id; callers
 * must emit a separate entry for every outcome share consumed by a batch call.
 */
export type OperationWalletAssetDebit =
	| { kind: 'native'; asset: 'ETH'; amount: string }
	| { kind: 'erc20'; asset: Address; amount: string; category: 'rep' | 'weth' | 'lp-token' | 'other' }
	| { kind: 'erc1155'; asset: Address; tokenId: string; amount: string; category: 'outcome-share' }
	| { kind: 'open-oracle-credit'; openOracle: Address; asset: 'ETH' | Address; amount: string; category: 'rep' | 'weth' | 'other' }

/**
 * An exact read-only call that must succeed at the same canonical block as the
 * transaction simulation. This is needed when an outer protocol call catches
 * a downstream revert and reports semantic failure through an event instead of
 * reverting the transaction itself.
 */
export interface OperationPreflightCall {
	caller: Address
	data: Hex
	expectedResult: Hex
	label: string
	to: Address
	value?: string
}

export interface OperationStep {
	id: string
	label: string
	to: Address
	data: Hex
	value?: string
	gasLimit: string
	evidence: OperationEvidence[]
	preflightCalls: OperationPreflightCall[]
	walletAssetDebits: OperationWalletAssetDebit[]
}

export interface OperationTerminalSubmission {
	kind: 'private-next-block'
	maximumFeePerGas: CanonicalUintString
}

export type OperationContinuationDisposition = 'cleanup-only'

export interface OperationPlan {
	id: string
	definitionId: string
	ecosystem: ChaosEcosystem
	label: string
	risk: OperationRisk
	classification: 'selectable' | 'lifecycle-obligation'
	priority: 'random' | 'urgent'
	obligation: boolean
	createdAtBlock: string
	deadlineTimestamp?: string
	/** Semantic protocol deadline. Passing it can terminally supersede an obligation. */
	semanticDeadlineBlockNumber?: string
	/** Transaction/calldata horizon. Passing it requires rediscovery, never obligation tombstoning. */
	lastValidBlockNumber?: string
	/** Seed that must be reused when rebuilding a durable workflow after restart. */
	planningSeed: number
	operationInputs?: OperationInputValues
	inputSources?: Record<string, 'custom' | 'chaosbot'>
	steps: OperationStep[]
	/** Explicitly identifies a continuation plan that only unwinds confirmed preparation. */
	continuationDisposition?: OperationContinuationDisposition
	/** Maximum additional revoke transactions needed after a terminal step failure. */
	maximumCleanupTransactionCount?: number
	/** A fresh signing constraint that applies only to the terminal step. */
	terminalSubmission?: OperationTerminalSubmission
	postconditions: string[]
	metadata: Record<string, string | number | boolean>
}

export type OperationPlanDraft = Omit<OperationPlan, 'planningSeed'>

/** Configured immutable-topology envelopes that novel plans must preserve. */
export interface ImmutableTopologyPlanningCapacity {
	maxPools: number
	maxQuestions: number
	maxUniverses: number
	maximumAggregateItems: number
}

export interface PlanningOptions {
	/** Retained from the reviewed or durable plan; builders must revalidate against canonical state. */
	reviewedDeadlineTimestamp?: string | undefined
	operationInputs?: OperationInputValues

	seed: number
	/** Exact linked topology selected by the genesis initializer. Ordinary random planning leaves this absent. */
	genesisInitializationTarget?: {
		pair?: Address | undefined
		pool?: Address | undefined
		questionId?: string | undefined
		universeId: string
	}
	allowHighRisk?: boolean
	allowIrreversibleOperations?: boolean
	/** Required before a plan may create a question, universe, or pool. */
	immutableTopologyCapacity?: ImmutableTopologyPlanningCapacity
	maximumBlockIntervalSeconds: number
	maxEthSpendAttoEth?: CanonicalUintString
	maximumGasCostAttoEth?: CanonicalUintString
	maxRepSpendAttoRep?: CanonicalUintString
	minimumEthReserveAttoEth?: CanonicalUintString
	minimumRepReserveAttoRep?: CanonicalUintString
	submissionMode?: 'private' | 'public'
	workflowValidForBlocks?: number
}

export interface OperationContinuationContext {
	confirmedStepIds: readonly string[]
	continuationDisposition?: OperationContinuationDisposition
	previousPlan: OperationPlan
}

export interface EvaluatedOperation {
	definition: Omit<OperationDefinition, 'evaluate' | 'buildPlan' | 'buildContinuationPlan' | 'buildLifecyclePlans' | 'enumerateLifecycleObstructingPresence' | 'enumerateLifecyclePresence'>
	eligibility: EligibilityResult
	plan?: OperationPlan
}

export interface CanonicalLifecyclePresence {
	definitionId: string
	ecosystem: ChaosEcosystem
	metadata: Record<string, string | number | boolean>
	/** True only while this exact raw identity is canonically due. */
	blocksNovelty: boolean
}
