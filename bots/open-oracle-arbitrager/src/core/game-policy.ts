import type { Address } from '@zoltar/bot-shared/ethereum'
import { sameAddress } from '@zoltar/core-shared/evm/address'
import { unlistedCollateralReason } from '#core/collateral-valuation'
import { OPEN_ORACLE_FLAG_STORE_ALL, OPEN_ORACLE_FLAG_TIME_TYPE, type OpenOracleStatePreimage } from '@zoltar/open-oracle-shared/openOracle/openOracle'

const MAX_SAFE_CALLBACK_GAS_LIMIT = 10_000_000n
const MAX_SAFE_SETTLEMENT_BLOCKS = 50_400n
const MAX_SAFE_SETTLEMENT_SECONDS = 604_800n
const MAX_SAFE_MULTIPLIER = 200n

export type CoordinatorGamePolicy = {
	callbackGasLimit: bigint
	/**
	 * Operator-allowlisted report collateral the coordinator may use as `token1` instead of its WETH: shared price feeds
	 * start each security pool's report with that security pool's collateral token.
	 */
	collateralTokens?: readonly Address[] | undefined
	coordinator: Address
	/** A shared feed creates each candidate itself; this maps each authenticated candidate's report ID to its funding sponsor. */
	reportSponsors?: Readonly<Record<string, Address>>
	/** Settlement callback relay a shared feed binds into its reports; other coordinators receive their own callback. */
	reportCallback?: Address
	disputeDelay: bigint
	feePercentage: bigint
	flags: bigint
	multiplier: bigint
	openOracle: Address
	protocolFee: bigint
	protocolFeeRecipient: Address
	settlementTime: bigint
	token1: Address
	token2: Address
}

function fieldMismatch(actual: bigint, expected: bigint, name: string) {
	return actual === expected ? undefined : `${name} differs from the approved coordinator template`
}

/** A shared-feed report may add its sponsor's operation gas to the template callback gas, and the feed accepts its price like any other. */
function callbackGasMismatch(actual: bigint, policy: CoordinatorGamePolicy) {
	if (policy.reportSponsors === undefined) return fieldMismatch(actual, policy.callbackGasLimit, 'Callback gas limit')
	return actual >= policy.callbackGasLimit && actual <= MAX_SAFE_CALLBACK_GAS_LIMIT ? undefined : 'Callback gas limit is outside the approved shared-feed range'
}

export function coordinatorPolicySafetyMismatch(policy: CoordinatorGamePolicy) {
	if ((policy.flags & OPEN_ORACLE_FLAG_STORE_ALL) === 0n) return 'Stored OpenOracle state is required for durable lifecycle recovery'
	if (policy.callbackGasLimit > MAX_SAFE_CALLBACK_GAS_LIMIT) return 'Callback gas limit exceeds the arbitrager safety bound'
	const maximumSettlementTime = (policy.flags & OPEN_ORACLE_FLAG_TIME_TYPE) === 0n ? MAX_SAFE_SETTLEMENT_BLOCKS : MAX_SAFE_SETTLEMENT_SECONDS
	if (policy.settlementTime > maximumSettlementTime) return 'Settlement time exceeds the arbitrager safety bound'
	if (policy.multiplier > MAX_SAFE_MULTIPLIER) return 'Multiplier exceeds the arbitrager safety bound'
	return undefined
}

export function gamePolicyMismatch(report: OpenOracleStatePreimage, policies: readonly CoordinatorGamePolicy[], expectedOpenOracle: Address) {
	const authenticated = (candidate: CoordinatorGamePolicy) => candidate.reportSponsors === undefined || candidate.reportSponsors[report.helper.reportId.toString()] !== undefined
	const policy = policies.find(candidate => sameAddress(candidate.coordinator, report.helper.creator) && authenticated(candidate))
	if (policy === undefined) return 'Report creator is not an approved coordinator'
	if (!sameAddress(policy.openOracle, expectedOpenOracle)) return 'Coordinator is bound to a different OpenOracle'
	const game = report.game
	if (!sameAddress(game.callbackContract, policy.reportCallback ?? policy.coordinator)) return 'Settlement callback is not the report coordinator'
	if (!sameAddress(game.token2, policy.token2)) return 'Token pair differs from the approved coordinator template'
	if (!sameAddress(game.token1, policy.token1) && !(policy.collateralTokens ?? []).some(collateral => sameAddress(collateral, game.token1))) return unlistedCollateralReason(game.token1)
	if (!sameAddress(game.protocolFeeRecipient, policy.protocolFeeRecipient)) return 'Protocol fee recipient differs from the approved coordinator template'
	const mismatch =
		callbackGasMismatch(game.callbackGasLimit, policy) ??
		fieldMismatch(game.settlementTime, policy.settlementTime, 'Settlement time') ??
		fieldMismatch(game.disputeDelay, policy.disputeDelay, 'Dispute delay') ??
		fieldMismatch(game.feePercentage, policy.feePercentage, 'Fee percentage') ??
		fieldMismatch(game.protocolFee, policy.protocolFee, 'Protocol fee') ??
		fieldMismatch(game.multiplier, policy.multiplier, 'Multiplier') ??
		fieldMismatch(game.flags, policy.flags, 'Flags')
	if (mismatch !== undefined) return mismatch
	return coordinatorPolicySafetyMismatch(policy)
}

export function retainedReportIds(reports: ReadonlyMap<bigint, { latest: OpenOracleStatePreimage }>, policies: readonly CoordinatorGamePolicy[], expectedOpenOracle: Address, maximumUntrustedReports: number) {
	const trustedIds = [...reports.entries()].filter(([, report]) => gamePolicyMismatch(report.latest, policies, expectedOpenOracle) === undefined).map(([id]) => id)
	if (policies.length !== 0) return new Set(trustedIds)
	const newestFirst = (left: bigint, right: bigint) => {
		if (left > right) return -1
		if (left < right) return 1
		return 0
	}
	return new Set([...reports.keys()].sort(newestFirst).slice(0, maximumUntrustedReports))
}
