import assert from 'node:assert/strict'
import { computeCanonicalEscalationDeadlineDays, projectDocumentationEscalationDeposit } from '../../docs/charts/chartModels'

// Worked examples in the reference pages, recomputed from the contract rules they illustrate.

export function checkEscalationResponseExamples(): void {
	const rep = (amount: bigint) => amount * 10n ** 18n
	const deposit = (amountRep: number, elapsedDays: number) => projectDocumentationEscalationDeposit({ amountRep, balances: [0n, rep(3n), rep(2n)], elapsedDays, nonDecisionThresholdRep: 10, outcome: 'invalid', startBondRep: 1 })
	const openDay = computeCanonicalEscalationDeadlineDays(1, 10, 2)
	assert.equal(deposit(1, openDay - 1).projection?.acceptedAmountAttoRep, rep(1n), 'escalation simulator should accept a start-bond deposit below the curve while the game is open')
	assert.equal(deposit(1, openDay + 1).gameClosed, true, 'escalation simulator should close the game once the curve passes the median and one outcome leads')
	assert.equal(deposit(1, openDay + 1).projection, undefined, 'escalation simulator should reject every deposit once the game is closed')
	assert.ok(computeCanonicalEscalationDeadlineDays(1, 10, 3) > openDay, 'raising the median should move the curve deadline later')
	assert.ok(computeCanonicalEscalationDeadlineDays(1, 10, 9.9) <= 52, 'no curve deadline should pass activation plus the escalation interval')
}
