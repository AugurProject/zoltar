import type { SecurityPoolKind } from './security-pool-helpers.ts'
import type { UniswapPriceObservation } from './chart-values.ts'

export interface AmmPriceHistoryRecord {
	timestamp: string
	block_number: string
	conditional_yes_bps: string
	conditional_no_bps: string
	yes_reserve_atto_shares: string
	no_reserve_atto_shares: string
}

export interface RepEthPriceHistoryRecord {
	timestamp: string
	settlement_timestamp: string
	block_number: string
	event_name: string
	report_id: string
	rep_per_eth_1e18: string
}

import type { EntityHistoryCoverageValue, JsonRecord, JsonValue } from './api-validation.ts'

import type { ActivityDetailFocusSnapshot } from './activity-detail-dom.ts'
import type { HistoryInvalidationReason } from './history-evidence.ts'

declare global {
	interface Error {
		status?: number
	}
	interface Window {
		__demoTransactionRequests?: number
		__demoRouteRequestsInFlight?: number
		__demoMaxRouteRequestsInFlight?: number
		/** Set while the demo holds an older risk-history page (`riskHistoryAppendHold=1`); calling it answers the request. */
		__demoReleaseRiskHistoryAppend?: () => void
	}
}

export type StateTab = 'pools' | 'questions' | 'universes'

export interface NetworkRecord {
	native_symbol?: string
	confirmation_depth?: string
	chain_id: string
	enabled?: boolean
	id: string
	name: string
	start_block: string
	indexed_block: string | null
	indexed_hash: string | null
	indexed_timestamp: string | null
	observed_block: string | null
	finalized_block: string | null
	phase: string
	last_poll_at: string | null
	last_success_at: string | null
	consecutive_failures: number
	last_error: string | null
	explorer_base_url: string
	last_reorg_at?: string | null
	next_retry_at?: string | null
}

export interface ContractRecord {
	chain_id: string
	address: string
	label: string
	kind: string
	provenance: string
	discovery_block: string | null
	discovery_tx_hash: string | null
	deployment_block: string | null
	deployment_timestamp: string | null
	deployment_block_exact: boolean | null
	deployment_checked_block: string | null
	explorer_base_url: string
}

export interface ActivityRecord {
	chain_id: string
	network_id: string
	block_number: string
	block_hash: string
	block_timestamp: string
	transaction_index: number
	log_index: number
	tx_hash: string
	emitter_address: string
	contract_label: string | null
	contract_kind: string | null
	event_name: string | null
	summary: string
	decode_status: string
	canonical: boolean
	finalized: boolean
	topics: string[]
	data: string
	arguments: Record<string, JsonValue> | null
	display_arguments: Record<string, JsonValue> | null
	argument_schema: Array<ArgumentDefinition & { indexed?: boolean }> | null
	origin_address: string | null
	explorer_base_url: string
	to_address?: string | null
	value?: string
	input?: string
	gas_used?: string
	contract_provenance?: string | null
	event_signature?: string | null
	action_summary?: string | null
	action_arguments?: Record<string, JsonValue> | null
	action_display_arguments?: Record<string, JsonValue> | null
	action_argument_schema?: ArgumentDefinition[] | null
	receipt?: Record<string, JsonValue>
	relatedLogs?: RelatedLogRecord[]
	function_name?: string | null
	function_signature?: string | null
}

interface TokenBalanceRecord {
	address: string
	balance: string
	contractLabel?: string | null
	name?: string | null
	universeId?: string | null
	symbol: string | null
	decimals: number | null
	blockNumber: string
}

export interface RichListRecord {
	chain_id: string
	network_id?: string
	explorer_base_url: string
	address: string
	label: string | null | undefined
	kind: string | null | undefined
	largest_rep_token_address: string | null
	largest_rep_balance: string | null
	largest_rep_decimals: number | null
	largest_rep_symbol: string | null
	weth_balance?: string
	native_balance?: string
	transaction_count: string | number
	interaction_count: string | number
	pool_count: string | number
	rep_balances: TokenBalanceRecord[]
	weth_balances: TokenBalanceRecord[]
	native_balance_detail: { balance: string; blockNumber: string } | null
	sampled_native_count?: string | number
	sampled_rep_token_count?: string | number
	rep_token_count?: string | number
	sampled_weth_token_count?: string | number
	weth_token_count?: string | number
	oldest_balance_block?: string | null
	last_balance_refresh?: string | null
	rep_balances_truncated?: boolean
	weth_balances_truncated?: boolean
	pool_associations: Array<{ address: string; label: string | null; questionTitle: string | null }>
	// The latest tagged read of each capital position the address owns, one per universe ledger.
	capital_position_count?: number
	capital_positions?: Array<{
		ledgerAddress: string
		securityPool: string | null
		universeId: string | null
		readStatus: string
		principalAttoRep: string | null
		commitmentAttoEth: string | null
		healthFactorBps: string | null
		unclaimedFeesAttoEth: string | null
		unclaimedFeesAttoRep: string | null
		collateral: { address?: string; symbol: string; decimals: number } | null
		blockNumber: string
	}>
	share_positions?: JsonRecord
	escalation_positions_truncated?: boolean
	escalation_positions?: JsonRecord[]
	escalation_payouts?: JsonRecord
	escalation_claims_truncated?: boolean
	escalation_claims?: JsonRecord[]
	auction_claims_truncated?: boolean
	auction_claims?: JsonRecord[]
	lp_positions?: JsonRecord[]
	trading_pnl?: JsonRecord
	fork_participation?: JsonRecord[]
	report_participation?: JsonRecord[]
	securityPoolPagination?: JsonRecord
}

export type PoolRecord = {
	chain_id: string
	network_id: string
	pool_address: string
	parent_address: string
	universe_id: string
	question_id: string
	question_title: string
	coordinator_address: string
	share_token_address: string
	security_multiplier_bps: string
	initial_priority_fee_atto_eth_per_gas: string
	settlement_collateral_atto_eth: string
	share_token_supply_atto_shares: string
	child_count: string
	snapshot_block: string
} & { current_state?: Record<string, JsonValue> | undefined }

export type QuestionRecord = {
	chain_id: string
	network_id: string
	question_id: string
	title: string
	description: string
	created_timestamp: string
	/** Exact uint48 Unix seconds, serialized as decimal text. */
	start_time: string
	/** Exact uint48 Unix seconds, serialized as decimal text. */
	end_time: string
	num_ticks: string
	display_value_min: string
	display_value_max: string
	answer_unit: string
	outcome_options: string[]
	pool_count: string
	fork_count: string
} & { block_number?: string | undefined }

export type UniverseRecord =
	| {
			chain_id: string
			network_id: string
			universe_id: string
			parent_universe_id: string
			forking_outcome_index: string
			reputation_token_address: string
			theoretical_supply_atto_rep: string
			/** The parent fork question recorded for a child universe. */
			inherited_fork_question_id?: string | null
			active_fork_question_id: string
			active_fork_time: string
			forker_address: string
			fork_threshold_atto_rep: string
			migration_rep_balance_atto_rep: string
			child_count: string
			pool_count: string
	  }
	| {
			chain_id: string
			network_id: string
			universe_id: string
			parent_universe_id: string
			forking_outcome_index: string
			reputation_token_address: string
			theoretical_supply_atto_rep: string
			inherited_fork_question_id?: string | null
			active_fork_question_id: null
			active_fork_time: null
			child_count: string
			pool_count: string
			forker_address?: undefined
			fork_threshold_atto_rep?: undefined
			migration_rep_balance_atto_rep?: undefined
	  }

export type StateEntity = PoolRecord | QuestionRecord | UniverseRecord

export interface StateCatalog {
	pools: PoolRecord[]
	questions: QuestionRecord[]
	universes: UniverseRecord[]
	poolStates?: Array<{
		chain_id: string
		pool_address: string
		event_name: string
		state: Record<string, JsonValue>
		block_number?: string
		log_index?: number
	}>
	truncated?: Record<string, boolean> | undefined
	limit?: number
	offset?: number
	catalogVersion: string
	totals?: Record<'pools' | 'questions' | 'universes', number>
}

export interface AccountReference {
	chain_id: string
	address: string
	label?: string | null | undefined
	explorer_base_url?: string | undefined
}

export interface AccountTransaction extends AccountReference {
	tx_hash: string
	block_hash: string
	block_number: string
	block_timestamp: string
	transaction_index: number
	from_address: string
	to_address: string | null
	to_label: string | null
	to_kind: string | null
	value: string
	status: string
	gas_used: string
	function_name: string | null
	function_signature: string | null
	action_summary: string | null
	action_arguments: Record<string, JsonValue> | null
	action_display_arguments: Record<string, JsonValue> | null
	action_argument_schema: ArgumentDefinition[] | null
	explorer_base_url: string
	roles?: string[]
	pool_addresses?: string[] | null
}

export interface ArgumentDefinition {
	index: number
	name: string
	type: string
	indexed?: boolean
}

export interface AccountTransactionState {
	key: string
	account: AccountReference
	items?: AccountTransaction[]
	loaded: AccountTransaction[]
	total: number
	nextPageCursor?: string | undefined
	snapshotCursor?: string
	snapshotBlock?: string
	pageError?: string | undefined
	pageErrorAppend: boolean
	pageLoading: boolean
}

export interface DialogSnapshot {
	loadedCount: number
	expandedKeys: string[]
	anchorKey?: string | undefined
	anchorTop?: number | undefined
	focusKey?: string | undefined
	focusIndex: number
	outsideFocus?: string | undefined
	scrollTop: number
}

export interface CanonicalRecovery {
	title: string
	detail: string
	pendingRefresh: boolean
	logToRefresh?: ActivityRecord | undefined
	accountToRefresh?: AccountReference | undefined
	promise: Promise<boolean>
	chainId?: string | undefined
	accountDialogSnapshot?: DialogSnapshot | undefined
}

export interface AddressIdentity {
	chainId: number
	address: string
	label?: string
	kind?: string
}

export interface ChartRow {
	timestamp: string
	[key: string]: JsonValue | undefined
}

export interface ChartDefinition<T extends { timestamp: string }> {
	key: Extract<keyof T, string>
	label: string
	decimals?: number | undefined
	unit?: string
	className?: string
	pointLabel?: (row: T) => string
}

export interface EntityHistory {
	snapshots: ChartRow[]
	events: ChartRow[]
	ammPrices: AmmPriceHistoryRecord[]
	repEthPrices: RepEthPriceHistoryRecord[]
	uniswapRepEthPrices: UniswapPriceObservation[]
	openOracleHistory: ChartRow[]
	market?: { pair_address?: string | null; fee_bps?: string | number | null } | null
	pools: JsonValue[]
	forks: JsonValue[]
	truncated?: boolean
	limit?: number
	offset?: number
	loadedOffset?: number
	coverage?: EntityHistoryCoverageValue
}

export interface ItemsPage<T> {
	items: T[]
	nextCursor?: string
	total?: number
	limit?: number
	offset?: number
	snapshotCursor?: string
	snapshotBlock?: string
}

export interface NetworkResponse extends ItemsPage<NetworkRecord> {
	serverTime?: string
	freshnessThresholdMs?: number
	clientClockOffsetMs?: number
	writtenAt?: number
}

interface RelatedLogRecord {
	log_index: number
	emitter_address: string
	event_name: string | null
	summary: string
}

export interface LogDetail extends ActivityRecord {
	to_address: string | null
	value: string
	input: string
	gas_used: string
	contract_provenance: string | null
	event_signature: string | null
	function_signature: string | null
	action_summary: string | null
	action_arguments: Record<string, JsonValue> | null
	action_display_arguments: Record<string, JsonValue> | null
	action_argument_schema: ArgumentDefinition[] | null
	receipt: Record<string, JsonValue>
	relatedLogs: RelatedLogRecord[]
}

export interface SelectEntityOptions {
	preserveDetail?: boolean
	quiet?: boolean
	pagination?: boolean
	historyTargetOffset?: number
	contextVersion?: number
	suppliedHistory?: EntityHistory | undefined
}

export interface RenderEntityListOptions {
	refreshSelected?: boolean
	live?: boolean
	selectedHistory?: EntityHistory | undefined
	detailGateReserved?: boolean
}

export interface LiveChangeOptions {
	live?: boolean
	selector?: string
}

export interface LoadOptions {
	append?: boolean
	live?: boolean
	replaceDepth?: number | undefined
	contextVersion?: number
	retainVisibleDepth?: boolean
	securityPoolTarget?: { readonly kind: SecurityPoolKind; readonly count: number }
}

export interface DetailOptions {
	live?: boolean
	canonicalRecovery?: boolean
	/** Scrolls the opened drawer into view, as for a deep link opened after the route scrolled to the top. */
	reveal?: boolean
	contextVersion?: number
}

export interface AccountDetailOptions extends DetailOptions {
	restoreSnapshot?: DialogSnapshot | undefined
}

export interface LiveEventPayload {
	chainId: string | number
	blockNumber?: string | number
	depth?: string | number
	reason?: HistoryInvalidationReason
}

export type PoolStateRecord = NonNullable<StateCatalog['poolStates']>[number]

export type PagedOperationsCatalogSection = 'auctions' | 'escalations' | 'forks' | 'integrity' | 'reports' | 'timeline' | 'trading'

export type OperationsCatalogSection = PagedOperationsCatalogSection | 'risk'

export type OperationsRenderContext = {
	readonly focusHref?: string
	readonly focusLoadMore: boolean
	readonly focusDetailCollection?: 'decisions' | 'evidence'
	readonly focusRiskKind?: 'pool'
	readonly focusHistoryMore: boolean
	readonly focusViewportTop?: number
	readonly scrollY: number
}

export type OperationsDetailRoute = {
	readonly kind: 'auction' | 'capital' | 'escalation' | 'fork' | 'pool' | 'report' | 'trading'
	readonly identity: readonly string[]
}

export type LogReference = Pick<ActivityRecord, 'chain_id' | 'block_hash' | 'tx_hash' | 'log_index'>

export interface ProtocolAddressLinkOptions {
	knownLabel?: unknown
	chainId?: string | undefined
	className?: string
	compact?: boolean
}

export interface DetailContextSnapshot extends ActivityDetailFocusSnapshot {
	scrollTop: number
}

export type SecurityPoolData = JsonRecord | Pick<RichListRecord, 'lp_positions' | 'fork_participation' | 'report_participation' | 'escalation_positions' | 'securityPoolPagination'>

export type OperationsRoutePosition = { readonly scrollY: number; readonly focusedIndex?: number }
