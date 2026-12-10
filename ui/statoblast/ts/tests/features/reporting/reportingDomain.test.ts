import { computeEscalationFinalityElapsed } from '@zoltar/statoblast-shared/escalationGame/escalationMath'
import { getReportingMaxContribution } from '@zoltar/ui-statoblast-shared/features/reporting/lib/reportingMaxContribution.js'
import { getDisplayedLeadingEscalationOutcome, hasReportingOpened } from '@zoltar/ui-statoblast-shared/features/reporting/lib/reporting.js'
import { createMarketDetails as marketDetailsFixture } from '@zoltar/ui-core-shared/tests/testUtils/marketFixtures.js'
/// <reference types="bun-types" />

import { zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import type { MarketDetails } from '@zoltar/ui-core-shared/types/contracts.js'
import type { ActiveReportingDetails, ReportingDetails } from '@zoltar/ui-statoblast-shared/types/contracts.js'
import {
	getEscalationDepositClaimAmount,
	getEscalationPhase,
	getStrictLeadingEscalationOutcome,
	getImportedEscalationDepositClaimAmount,
	getRemainingSelectedOutcomeContributionCapacity,
	getReportingMaxProfitContribution,
	getReportingMinimumOutcomeChangeContribution,
	getReportingForkTriggerAmount,
	previewReportingContribution,
	previewReportingDeadline,
} from '@zoltar/ui-statoblast-shared/features/reporting/lib/reportingDomain.js'
import { describe, expect, test } from 'bun:test'
import { getSecondLargestEscalationBalance } from '@zoltar/ui-statoblast-shared/lib/reportingOutcomeBalances.js'

const ATTO_REP = 10n ** 18n

function rep(value: bigint) {
	return value * ATTO_REP
}

type ReportingSide = ActiveReportingDetails['sides'][number]

const SIDE_LABELS = { invalid: 'Invalid', no: 'No', yes: 'Yes' } as const

function side(key: ReportingSide['key'], balance: bigint, overrides: Partial<ReportingSide> = {}): ReportingSide {
	return { balance, deposits: [], importedUserDeposits: [], key, label: SIDE_LABELS[key], userDeposits: [], ...overrides }
}

function createMarketDetails(): MarketDetails {
	return marketDetailsFixture({
		endTime: 100n,
	})
}

function createReportingDetails(overrides: Partial<ActiveReportingDetails> = {}): ActiveReportingDetails {
	return {
		bindingCapital: rep(10n),
		settlementCollateralAttoEth: 1n,
		currentRequiredBond: rep(20n),
		currentTime: 150n,
		escalationEndTime: 300n,
		escalationGameAddress: zeroAddress,
		forkThresholdAttoRep: rep(200n),
		hasReachedNonDecision: false,
		marketDetails: createMarketDetails(),
		nonDecisionThresholdAttoRep: rep(100n),
		questionOutcome: 'none',
		questionLedgerAddress: zeroAddress,
		sides: [side('invalid', rep(1n)), side('yes', rep(5n)), side('no', rep(8n))],
		activationTime: 120n,
		startBondAttoRep: rep(3n),
		status: 'active',
		systemState: 'operational',
		totalCostAttoRep: rep(20n),
		universeId: 1n,
		settlementState: 'locked',
		parentWithdrawalEnabled: false,
		...overrides,
	}
}

/** 1000 REP backs Yes, the required bond is 1000 REP, and the non-decision threshold is 2000 REP. */
function createThousandRepOnYesDetails() {
	return createReportingDetails({
		currentRequiredBond: rep(1_000n),
		nonDecisionThresholdAttoRep: rep(2_000n),
		sides: [side('invalid', 0n), side('yes', rep(1_000n)), side('no', 0n)],
		startBondAttoRep: rep(1n),
	})
}

function createNotStartedReportingDetails(overrides: Partial<Extract<ReportingDetails, { status: 'not-started' }>> = {}): ReportingDetails {
	return {
		settlementCollateralAttoEth: 1n,
		currentTime: 150n,
		forkThresholdAttoRep: rep(100n),
		marketDetails: createMarketDetails(),
		nonDecisionThresholdAttoRep: rep(50n),
		questionOutcome: 'none',
		questionLedgerAddress: zeroAddress,
		startBondAttoRep: rep(3n),
		status: 'not-started',
		systemState: 'operational',
		universeId: 1n,
		settlementState: 'locked',
		parentWithdrawalEnabled: false,
		...overrides,
	}
}

describe('reportingDomain', () => {
	test('getEscalationPhase prioritizes non-decision before timeout', () => {
		const details = createReportingDetails({
			currentTime: 300n,
			escalationEndTime: 300n,
			hasReachedNonDecision: true,
		})

		expect(getEscalationPhase(details)).toBe('Fork Triggered')
	})

	test('getEscalationPhase keeps the exact timeout boundary active and times out one second later', () => {
		expect(
			getEscalationPhase(
				createReportingDetails({
					currentTime: 300n,
					escalationEndTime: 300n,
				}),
			),
		).toBe('Active')

		expect(
			getEscalationPhase(
				createReportingDetails({
					currentTime: 301n,
					escalationEndTime: 300n,
				}),
			),
		).toBe('Timed Out')
	})

	test('getEscalationPhase stays pending at the activation timestamp because the contract clock starts after it', () => {
		expect(getEscalationPhase(createReportingDetails({ activationTime: 200n, currentTime: 200n }))).toBe('Pending Start')
		expect(getEscalationPhase(createReportingDetails({ activationTime: 200n, currentTime: 201n }))).toBe('Active')
		// A continuation that has not resumed has no curve start and no deadline yet.
		const unresumed = createReportingDetails({ activationTime: undefined, forkContinuation: true, forkResumed: false, escalationEndTime: 2n ** 256n - 1n, currentTime: 201n })
		expect(getEscalationPhase(unresumed)).toBe('Pending Start')
		expect(previewReportingDeadline(unresumed, 'yes', rep(10n))).toBeUndefined()
	})

	test('getReportingMinimumOutcomeChangeContribution returns the smallest strict lead', () => {
		expect(getReportingMinimumOutcomeChangeContribution(createReportingDetails(), 'yes')).toEqual({
			amountAttoRep: rep(3n) + 1n,
			reason: undefined,
		})
	})

	test('getReportingMinimumOutcomeChangeContribution returns 1000 REP plus one attoREP for 1000 REP on yes and no selected', () => {
		const details = createThousandRepOnYesDetails()

		expect(getReportingMinimumOutcomeChangeContribution(details, 'no')).toEqual({
			amountAttoRep: rep(1_000n) + 1n,
			reason: undefined,
		})
	})

	test('presets preserve fractional REP when disputing 1.1 REP', () => {
		const details = createReportingDetails({
			sides: [side('invalid', 0n), side('yes', rep(11n) / 10n), side('no', 0n)],
			startBondAttoRep: rep(1n),
		})
		expect(getReportingMinimumOutcomeChangeContribution(details, 'no')).toEqual({ amountAttoRep: rep(11n) / 10n + 1n, reason: undefined })
		expect(getReportingMaxProfitContribution(details, 'no')).toEqual({ amountAttoRep: rep(165n) / 100n, reason: undefined })
	})

	test('presets preserve fractional start bonds and remaining threshold room', () => {
		const details = createReportingDetails({
			startBondAttoRep: rep(11n) / 10n,
			nonDecisionThresholdAttoRep: rep(21n) / 10n,
			sides: [side('invalid', 0n), side('yes', rep(21n) / 10n), side('no', rep(2n))],
		})
		expect(getReportingMinimumOutcomeChangeContribution(details, 'no')).toEqual({ amountAttoRep: rep(11n) / 10n, reason: undefined })
		// Yes already sits at the threshold, so filling No would trigger the fork rather than earn a reward.
		expect(getReportingMaxProfitContribution(details, 'no')).toEqual({ amountAttoRep: undefined, reason: 'Full reward share is unavailable because matching the other side would end reporting without a decision.' })
	})

	test('getReportingMinimumOutcomeChangeContribution respects startBondAttoRep when the lead delta is smaller than the minimum report', () => {
		const details = createReportingDetails({
			sides: [side('invalid', 0n), side('yes', rep(5n)), side('no', rep(5n))],
			startBondAttoRep: rep(3n),
		})

		expect(getReportingMinimumOutcomeChangeContribution(details, 'no')).toEqual({
			amountAttoRep: rep(3n),
			reason: undefined,
		})
	})

	test.each([
		{ name: 'until pool-level question finalization', overrides: { questionOutcome: 'none' } },
		{ name: 'when a child outcome is known before the pool becomes operational', overrides: { questionOutcome: 'yes', systemState: 'forkMigration' } },
	] satisfies { name: string; overrides: Partial<ActiveReportingDetails> }[])('getImportedEscalationDepositClaimAmount stays pending $name', ({ overrides }) => {
		const importedDeposit = { amountAttoRep: rep(2n), cumulativeAmountAttoRep: rep(1n), depositor: zeroAddress, originGame: zeroAddress, depositIndex: 7n, depositId: 7n }
		const details = createReportingDetails({
			...overrides,
			sides: [side('invalid', rep(1n)), side('yes', rep(5n), { importedUserDeposits: [importedDeposit] }), side('no', rep(8n))],
		})

		expect(getImportedEscalationDepositClaimAmount(details, 'yes', importedDeposit)).toBeUndefined()
	})

	test('getImportedEscalationDepositClaimAmount treats imported cumulative depth as the post-deposit boundary', () => {
		const details = createReportingDetails({
			bindingCapital: rep(20n),
			questionOutcome: 'yes',
			sides: [side('invalid', 0n), side('yes', rep(34n)), side('no', rep(20n))],
		})

		expect(
			getImportedEscalationDepositClaimAmount(details, 'yes', {
				amountAttoRep: rep(14n),
				cumulativeAmountAttoRep: rep(34n),
				depositor: zeroAddress,
				originGame: zeroAddress,
				depositIndex: 1n,
				depositId: 1n,
			}),
		).toBe(rep(18n))
	})

	test('getReportingMinimumOutcomeChangeContribution disables the preset when the selected side already leads', () => {
		const details = createReportingDetails({
			sides: [side('yes', rep(9n)), side('no', rep(8n)), side('invalid', rep(2n))],
		})

		expect(getReportingMinimumOutcomeChangeContribution(details, 'yes')).toEqual({
			amountAttoRep: undefined,
			reason: 'Selected side already leads.',
		})
	})

	test('getReportingMinimumOutcomeChangeContribution falls back to the remaining threshold room when the selected side cannot take the lead', () => {
		const details = createReportingDetails({
			nonDecisionThresholdAttoRep: rep(20n),
			sides: [side('invalid', 0n), side('yes', rep(20n)), side('no', rep(19n))],
			startBondAttoRep: rep(1n),
		})

		expect(getReportingMinimumOutcomeChangeContribution(details, 'no')).toEqual({
			amountAttoRep: rep(1n),
			reason: undefined,
		})
	})

	test('getReportingMaxProfitContribution fills the remaining reward window', () => {
		expect(getReportingMaxProfitContribution(createReportingDetails(), 'yes')).toEqual({
			amountAttoRep: rep(7n),
			reason: undefined,
		})
	})

	test('getReportingMaxProfitContribution returns 1500 REP for 1000 REP on yes and no selected', () => {
		const details = createThousandRepOnYesDetails()

		expect(getReportingMaxProfitContribution(details, 'no')).toEqual({
			amountAttoRep: rep(1_500n),
			reason: undefined,
		})
	})

	test('getReportingMaxProfitContribution is unavailable when the reward window is already filled', () => {
		const details = createReportingDetails({
			sides: [side('yes', rep(15n)), side('no', rep(8n)), side('invalid', rep(2n))],
		})

		expect(getReportingMaxProfitContribution(details, 'yes')).toEqual({
			amountAttoRep: undefined,
			reason: 'Full reward share is unavailable because the reward window is already filled on the selected side.',
		})
	})

	test('getReportingMaxProfitContribution reports unavailable when the selected side is not present', () => {
		expect(
			getReportingMaxProfitContribution(
				createReportingDetails({
					sides: [side('yes', rep(10n)), side('no', rep(8n))],
				}),
				'invalid',
			),
		).toEqual({
			amountAttoRep: undefined,
			reason: 'Selected side is unavailable.',
		})
	})

	test('projecting an invalid-side report preserves branch coverage in balance recalculation helpers', () => {
		const details = createReportingDetails({
			nonDecisionThresholdAttoRep: rep(5000n),
			sides: [side('invalid', rep(10n)), side('yes', rep(4n)), side('no', rep(10n))],
			startBondAttoRep: rep(1n),
		})

		expect(previewReportingContribution(details, 'invalid', rep(1n))).toEqual({
			actualDepositAmount: rep(1n),
			reason: undefined,
			tieAdjusted: false,
		})
	})

	test('getReportingMinimumOutcomeChangeContribution returns the first-report minimum before the escalation game exists', () => {
		expect(getReportingMinimumOutcomeChangeContribution(createNotStartedReportingDetails(), 'yes')).toEqual({
			amountAttoRep: rep(3n),
			reason: undefined,
		})
	})

	test('getReportingMaxProfitContribution is unavailable before the escalation game exists', () => {
		expect(getReportingMaxProfitContribution(createNotStartedReportingDetails(), 'yes')).toEqual({
			amountAttoRep: undefined,
			reason: 'Full reward share becomes available after the first report.',
		})
	})

	test('reporting preset helpers disable both presets once the escalation game is resolved', () => {
		const details = createReportingDetails({
			questionOutcome: 'yes',
		})

		expect(getReportingMinimumOutcomeChangeContribution(details, 'yes')).toEqual({
			amountAttoRep: undefined,
			reason: 'Reporting has already resolved.',
		})
		expect(getReportingMaxProfitContribution(details, 'yes')).toEqual({
			amountAttoRep: undefined,
			reason: 'Reporting has already resolved.',
		})
	})

	test('previewReportingContribution rejects a pre-start amount below the first-report minimum', () => {
		expect(previewReportingContribution(createNotStartedReportingDetails(), 'yes', rep(2n))).toEqual({
			actualDepositAmount: undefined,
			reason: 'Enter at least 3\u00a0REP to start the reporting game.',
		})
	})

	test('previewReportingContribution accepts a valid pre-start amount', () => {
		expect(previewReportingContribution(createNotStartedReportingDetails(), 'yes', rep(3n))).toEqual({
			actualDepositAmount: rep(3n),
			reason: undefined,
			tieAdjusted: false,
		})
	})

	test('returns reward-window metadata in no-op forms and missing-side paths', () => {
		const details = createReportingDetails({
			sides: [side('invalid', rep(2n)), side('yes', rep(3n))],
		})
		expect(getRemainingSelectedOutcomeContributionCapacity(details, 'no')).toBe(0n)
		expect(getRemainingSelectedOutcomeContributionCapacity({ ...details, nonDecisionThresholdAttoRep: rep(20n) }, 'invalid')).toBe(rep(18n))
	})

	test('preview helpers return zero-state messages for resolved and full-side states', () => {
		expect(
			previewReportingContribution(
				{
					...createReportingDetails(),
					questionOutcome: 'yes',
				},
				'yes',
				rep(1n),
			),
		).toEqual({
			actualDepositAmount: undefined,
			reason: 'Reporting has already resolved.',
		})
		expect(
			previewReportingContribution(
				{
					...createReportingDetails(),
					nonDecisionThresholdAttoRep: rep(10n),
					sides: [side('yes', rep(10n)), side('no', 0n), side('invalid', 0n)],
				},
				'yes',
				rep(1n),
			),
		).toEqual({
			actualDepositAmount: undefined,
			reason: 'Selected side is already full at 10\u00a0REP.',
		})
	})

	test('uses the reward floor when the selected resolved side has no reward-eligible principal', () => {
		const details = createReportingDetails({
			questionOutcome: 'yes',
			parentWithdrawalEnabled: true,
			settlementState: 'resolved',
			sides: [side('yes', 0n), side('no', rep(10n)), side('invalid', rep(10n))],
		})

		expect(
			getEscalationDepositClaimAmount(details, 'yes', {
				amountAttoRep: rep(1n),
				cumulativeAmountAttoRep: rep(1n),
				depositIndex: 0n,
				depositor: zeroAddress,
			}),
		).toBe(rep(1n))
	})

	test('returns selected-side lookup errors for missing active reporting sides', () => {
		expect(
			previewReportingContribution(
				{
					...createReportingDetails(),
					sides: [side('no', rep(1n)), side('invalid', rep(1n))],
				},
				'yes',
				rep(1n),
			),
		).toEqual({
			actualDepositAmount: undefined,
			reason: 'Select a valid reporting outcome.',
		})
	})
})

test('only a unique positive balance leads, including auction and threshold ties', () => {
	const details = createReportingDetails()
	expect(getStrictLeadingEscalationOutcome(details.sides)).toBe('no')
	for (const balance of [rep(8n), details.nonDecisionThresholdAttoRep]) {
		const sides = details.sides.map(side => ({ ...side, balance }))
		expect(getStrictLeadingEscalationOutcome(sides)).toBeUndefined()
	}
	const sides = details.sides.map(side => ({ ...side, balance: side.key === 'invalid' ? 0n : rep(8n) }))
	expect(getStrictLeadingEscalationOutcome(sides)).toBeUndefined()
})

test('larger tying reports lose one atto-REP below the threshold but can tie at the fork threshold', () => {
	const details = createReportingDetails()
	expect(previewReportingContribution(details, 'invalid', rep(7n))).toEqual({ actualDepositAmount: rep(7n) - 1n, reason: undefined, tieAdjusted: true })
	const fullSide = { ...details, sides: details.sides.map(side => ({ ...side, balance: side.key === 'no' ? details.nonDecisionThresholdAttoRep : side.balance })) }
	expect(previewReportingContribution(fullSide, 'yes', rep(95n))).toEqual({ actualDepositAmount: rep(95n), reason: undefined, tieAdjusted: false })
	// A threshold cap one attoREP below the offer is not a tie trim.
	expect(previewReportingContribution(fullSide, 'yes', rep(95n) + 1n)).toEqual({ actualDepositAmount: rep(95n), reason: undefined, tieAdjusted: false })
})

test('all-zero balances select Invalid, matching post-timeout resolution', () => {
	const details = createReportingDetails()
	expect(getStrictLeadingEscalationOutcome(details.sides.map(side => ({ ...side, balance: 0n })))).toBe('invalid')
})

test('display leaders exclude all-zero balances but retain unique positive leaders', () => {
	const details = createReportingDetails()
	expect(getDisplayedLeadingEscalationOutcome(details.sides)).toBe('no')
	expect(getDisplayedLeadingEscalationOutcome(details.sides.map(side => ({ ...side, balance: 0n })))).toBeUndefined()
	expect(getDisplayedLeadingEscalationOutcome(details.sides.map(side => ({ ...side, balance: rep(8n) })))).toBeUndefined()
})

describe('deposit deadline preview', () => {
	test('uses the projected median balance, including deposits that leave the timer unchanged', () => {
		const details = createReportingDetails({ currentRequiredBond: rep(3n) })
		const elapsed = (amount: bigint) => computeEscalationFinalityElapsed(details.startBondAttoRep, details.nonDecisionThresholdAttoRep, amount)
		details.escalationEndTime = curveStart(details) + elapsed(rep(5n))
		expect(previewReportingDeadline(details, 'no', rep(10n))).toEqual({ deadline: details.escalationEndTime, extension: 0n, reachesNonDecision: false })
		expect(previewReportingDeadline(details, 'yes', rep(10n))).toEqual({ deadline: curveStart(details) + elapsed(rep(8n)), extension: elapsed(rep(8n)) - elapsed(rep(5n)), reachesNonDecision: false })
	})
	test('shows the initial response window and handles a fork instead of inventing a deadline', () => {
		const initial = createNotStartedReportingDetails()
		expect(previewReportingDeadline(initial, 'yes', initial.startBondAttoRep)?.deadline).toBe(initial.currentTime + 3n * 86400n)
		const details = createReportingDetails({ currentRequiredBond: rep(3n) })
		details.sides = details.sides.map(side => ({ ...side, balance: side.key === 'yes' ? details.nonDecisionThresholdAttoRep : 0n }))
		expect(previewReportingDeadline(details, 'no', details.nonDecisionThresholdAttoRep)?.reachesNonDecision).toBe(true)
	})
	test('preserves pending activation time in a resumed reporting deadline preview', () => {
		const pending = 2n * 86400n
		// Resumed at 100 with the source's activation still `pending`: the curve starts at 100 + pending.
		const details = createReportingDetails({ forkContinuation: true, forkResumed: true, activationTime: 100n + pending, currentRequiredBond: rep(3n), escalationEndTime: 259300n })
		const curve = computeEscalationFinalityElapsed(details.startBondAttoRep, details.nonDecisionThresholdAttoRep, rep(8n))
		const deadline = 100n + pending + curve
		expect(previewReportingDeadline(details, 'yes', rep(10n))).toEqual({ deadline, extension: deadline - details.escalationEndTime, reachesNonDecision: false })
	})

	test('projects only remaining curve time when a resumed report takes the lead', () => {
		const base = createReportingDetails()
		const elapsed = (value: bigint) => computeEscalationFinalityElapsed(base.startBondAttoRep, base.nonDecisionThresholdAttoRep, rep(value))
		const inheritedElapsed = elapsed(5n) - 100n
		// Resumed at 100 with `inheritedElapsed` already on the curve: the curve started at 100 - inheritedElapsed.
		const details = createReportingDetails({ forkContinuation: true, forkResumed: true, activationTime: 100n - inheritedElapsed, currentRequiredBond: rep(3n), escalationEndTime: 200n })
		const deadline = 100n + elapsed(8n) - inheritedElapsed
		expect(previewReportingDeadline(details, 'yes', rep(10n))).toEqual({ deadline, extension: deadline - 200n, reachesNonDecision: false })
	})

	test('a report taking the lead projects the curve crossing of the new median, with no restart', () => {
		const details = createLateDetails({ sides: [side('invalid', rep(1n)), side('yes', rep(5n)), side('no', rep(6n))] })
		const elapsed = (amount: bigint) => computeEscalationFinalityElapsed(details.startBondAttoRep, details.nonDecisionThresholdAttoRep, amount)
		// Yes 5 -> 9 overtakes No 6; the median becomes No's 6 REP, and nothing restarts a three-day period.
		const deadline = curveStart(details) + elapsed(rep(6n))
		expect(previewReportingDeadline(details, 'yes', rep(4n))).toEqual({ deadline, extension: deadline - details.escalationEndTime, reachesNonDecision: false })
		expect(deadline).toBeLessThan(details.currentTime + 3n * 86400n)
	})
})

function curveStart(details: Pick<ActiveReportingDetails, 'activationTime'>) {
	if (details.activationTime === undefined) throw new Error('Expected a started curve')
	return details.activationTime
}

/** Ten seconds before the curve passes the 5 REP median (by default No leads Yes 8 to 5). */
function createLateDetails(overrides: Partial<ActiveReportingDetails> = {}) {
	const base = createReportingDetails()
	const escalationEndTime = curveStart(base) + computeEscalationFinalityElapsed(base.startBondAttoRep, base.nonDecisionThresholdAttoRep, rep(5n))
	return createReportingDetails({ currentTime: escalationEndTime - 10n, escalationEndTime, ...overrides })
}

describe('reports late in the game', () => {
	test('accepts any report of at least the start bond while the game is open, whatever the curve', () => {
		const details = createLateDetails()
		expect(previewReportingContribution(details, 'invalid', rep(3n))).toEqual({ actualDepositAmount: rep(3n), reason: undefined, tieAdjusted: false })
		expect(previewReportingContribution(details, 'no', rep(3n))).toEqual({ actualDepositAmount: rep(3n), reason: undefined, tieAdjusted: false })
		expect(previewReportingContribution(details, 'invalid', rep(3n) - 1n).actualDepositAmount).toBeUndefined()
	})
	test('the lead preset is the smallest amount that leads, at least the start bond', () => {
		const details = createLateDetails()
		expect(getReportingMinimumOutcomeChangeContribution(details, 'yes')).toEqual({ amountAttoRep: rep(3n) + 1n, reason: undefined })
		expect(getReportingMinimumOutcomeChangeContribution(details, 'invalid')).toEqual({ amountAttoRep: rep(7n) + 1n, reason: undefined })
	})
	test('Max follows the funding source', () => {
		const details = createLateDetails()
		const base = { details, forkConfirmed: false, selectedOutcome: 'yes', usesWalletFunding: true } as const
		expect(getReportingMaxContribution({ ...base, availableReportingRep: rep(10n) })).toEqual({ amountAttoRep: rep(10n), reason: undefined, stopsBelowFork: false })
	})
})

describe('fork-triggering reports', () => {
	const forkReadyDetails = () => createReportingDetails({ nonDecisionThresholdAttoRep: rep(20n), sides: [side('invalid', 0n), side('yes', rep(20n)), side('no', rep(12n))], startBondAttoRep: rep(1n) })
	test('a side reaching the threshold while another side is already there triggers the fork', () => {
		expect(getReportingForkTriggerAmount(forkReadyDetails(), 'no')).toBe(rep(8n))
		expect(getReportingForkTriggerAmount(forkReadyDetails(), 'invalid')).toBe(rep(20n))
	})
	test('filling a side to the threshold alone does not trigger the fork', () => {
		const details = createReportingDetails({ nonDecisionThresholdAttoRep: rep(20n), sides: [side('invalid', 0n), side('yes', rep(19n)), side('no', rep(12n))] })
		expect(getReportingForkTriggerAmount(details, 'no')).toBeUndefined()
		expect(getReportingForkTriggerAmount(details, 'yes')).toBeUndefined()
		expect(getReportingForkTriggerAmount(forkReadyDetails(), 'yes')).toBeUndefined()
		expect(getReportingForkTriggerAmount(createNotStartedReportingDetails(), 'yes')).toBeUndefined()
		expect(getReportingForkTriggerAmount({ ...forkReadyDetails(), hasReachedNonDecision: true }, 'no')).toBeUndefined()
	})
	test('Full reward share never fills a fork-triggering amount', () => {
		expect(getReportingMaxProfitContribution(forkReadyDetails(), 'no')).toEqual({ amountAttoRep: undefined, reason: 'Full reward share is unavailable because matching the other side would end reporting without a decision.' })
	})
	test('fork progress follows the second-largest side', () => {
		expect(getSecondLargestEscalationBalance([side('invalid', rep(1n)), side('yes', rep(5n)), side('no', rep(8n))])).toBe(rep(5n))
		expect(getSecondLargestEscalationBalance([side('invalid', rep(8n)), side('yes', rep(8n)), side('no', 0n)])).toBe(rep(8n))
		expect(getSecondLargestEscalationBalance([side('yes', rep(3n))])).toBe(0n)
	})
})

describe('reporting opening boundary', () => {
	// The contracts accept reporting once block.timestamp >= the question end time.
	test('reporting opens at the question end timestamp', () => {
		expect(hasReportingOpened(100n, 99n)).toBe(false)
		expect(hasReportingOpened(100n, 100n)).toBe(true)
		expect(hasReportingOpened(100n, 101n)).toBe(true)
		expect(hasReportingOpened(100n, undefined)).toBe(undefined)
	})
})
