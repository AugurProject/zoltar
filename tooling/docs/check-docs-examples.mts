import { readFile } from 'node:fs/promises'
import assert from 'node:assert/strict'
import { checkEscalationResponseExamples } from './check-docs-worked-examples.mts'
import { Window } from 'happy-dom'
import { computeCanonicalEscalationBindingCapital, computeCanonicalEscalationDeadlineDays, calculateEscalationDepositModel, calculateForkThresholdSeries, calculateResolutionModel, ESCALATION_TIME_LENGTH_SECONDS } from '../../docs/charts/chartModels'
import { getWinningEscalationDepositClaimAmount } from '../../shared/statoblast/ts/escalationGame/escalationMath'
import { centeredDiagramScrollLeft, updateDiagramControl } from '../../docs/charts/diagramControl'

function checkDiagramControlStates(): void {
	const window = new Window()
	try {
		assert.equal(centeredDiagramScrollLeft(330, 1120), 395, 'wide diagrams must open at their horizontal center')
		assert.equal(centeredDiagramScrollLeft(1120, 1120), 0, 'fitted diagrams must keep their initial horizontal position')
		assert.equal(centeredDiagramScrollLeft(1120, 900), 0, 'narrow diagrams must not produce a negative scroll position')
		const button = window.document.createElement('button')
		const cue = window.document.createElement('span')
		button.setAttribute('aria-pressed', 'true')

		updateDiagramControl(button, cue, true)
		assert.equal(button.textContent, 'Exit full screen', 'expanded mode must name the action that returns to the document')
		assert.equal(button.getAttribute('aria-pressed'), null, 'an action-labeled diagram control must not announce a contradictory pressed state')
		assert.equal(button.getAttribute('aria-expanded'), 'true', 'expanded mode must expose its relationship to the full-screen diagram')
		assert.equal(button.getAttribute('aria-label'), 'Exit full-screen diagram', 'expanded mode must expose a complete accessible action name')
		assert.equal(button.getAttribute('title'), 'Exit full-screen diagram', 'expanded mode must expose its action on hover')
		assert.equal(cue.textContent, 'Scroll to inspect detailed labels. Press Escape to close.', 'expanded mode must explain diagram inspection and keyboard exit')

		updateDiagramControl(button, cue, false)
		assert.equal(button.textContent, 'Full screen', 'document mode must keep the visible action concise')
		assert.equal(button.getAttribute('aria-pressed'), null, 'document mode must remain an action button rather than a stateful toggle')
		assert.equal(button.getAttribute('aria-expanded'), 'false', 'document mode must expose that the full-screen diagram is closed')
		assert.equal(button.getAttribute('aria-label'), 'View diagram full screen', 'document mode must expose a complete accessible action name')
		assert.equal(button.getAttribute('title'), 'View diagram full screen', 'document mode must expose its action on hover')
		assert.equal(cue.textContent, 'Use full screen to inspect detailed labels.', 'document mode must explain the available detail control')
	} finally {
		window.close()
	}
}

function blockWithId(html: string, id: string): string {
	const start = html.indexOf(`id="${id}"`)
	assert.notEqual(start, -1, `Missing documentation block #${id}`)
	const end = html.indexOf('</div>', start)
	assert.notEqual(end, -1, `Documentation block #${id} has no closing div`)
	return html.slice(start, end)
}

checkDiagramControlStates()

const openOracleHtml = await readFile('docs/reference/open-oracle.html', 'utf8')
assert.doesNotMatch(blockWithId(openOracleHtml, 'eq-openoracle-initial-report-size'), /<mi>(?:R|P|e|E|Q|N|D|T|H|m|u|F)<\/mi>/, 'dynamic report equation should use descriptive domain names instead of one-letter identifiers')

const chartRuntimeSource = await readFile('docs/charts/chartRuntime.ts', 'utf8')
assert.doesNotMatch(chartRuntimeSource, /normalizedEscalationCost|escalationCostChart|requiredRepFraction/i, 'escalation chart runtime should use cumulative binding-capital terminology')
assert.match(chartRuntimeSource, /ESCALATION_ACTIVATION_DELAY_DAYS \+ ESCALATION_TIME_LENGTH_DAYS \+ 1/, 'escalation Plot should sample every day from game start through day 52')
assert.match(chartRuntimeSource, /ticks: spec\.width < 720 \? \[0, 52\] : \[0, 3, 52\]/, 'whitepaper escalation Plot should preserve all milestone ticks on wide screens without colliding day 0 and day 3 on narrow screens')
assert.equal(computeCanonicalEscalationBindingCapital(1, 10, 3), 1, 'canonical escalation fixture should start at the configured start bond on activation')
assert.equal(computeCanonicalEscalationBindingCapital(1, 10, 52), 10, 'canonical escalation fixture should end at the configured threshold after seven weeks')
const oneThirdPowerOfTwoTimeDays = Number.parseInt((ESCALATION_TIME_LENGTH_SECONDS / 3n).toString(), 10) / 86_400
assert.equal(computeCanonicalEscalationBindingCapital(1, 8, 3 + oneThirdPowerOfTwoTimeDays), 2, 'canonical escalation fixture should match the contract one-third-time power-of-two ratio')
assert.equal(computeCanonicalEscalationDeadlineDays(1, 8, 2), 3 + oneThirdPowerOfTwoTimeDays + 2 / 86_400, 'canonical deadline includes the two-second forward-curve plateau at 2 REP')
const payoutFixture = 10n ** 18n
assert.equal(
	getWinningEscalationDepositClaimAmount({
		bindingCapitalAttoRep: 10n * payoutFixture,
		cumulativeAmountAttoRep: 15n * payoutFixture,
		depositAmountAttoRep: 5n * payoutFixture,
		winningOutcomeBalanceAttoRep: 15n * payoutFixture,
	}),
	7n * payoutFixture,
	'published payout example should match the shared contract fixture for principal plus escalation reward',
)
assert.equal(
	getWinningEscalationDepositClaimAmount({
		bindingCapitalAttoRep: 10n * payoutFixture,
		cumulativeAmountAttoRep: 20n * payoutFixture,
		depositAmountAttoRep: 5n * payoutFixture,
		winningOutcomeBalanceAttoRep: 20n * payoutFixture,
	}),
	5n * payoutFixture,
	'an above-cap winning deposit should return exactly its principal',
)
const forkThresholdSeries = calculateForkThresholdSeries(21)
assert.equal(forkThresholdSeries.length, 21, 'fork-threshold Plot should include genesis plus twenty descendants')
assert.deepEqual(forkThresholdSeries[0], { forkThresholdRep: 5, generation: 0, theoreticalSupply: 100 }, 'fork-threshold Plot should begin from the genesis theoretical supply and five-percent threshold')
assert.ok((forkThresholdSeries[20]?.theoreticalSupply ?? 0) < (forkThresholdSeries[19]?.theoreticalSupply ?? 0), 'fork-threshold Plot should decay monotonically by generation')
assert.equal(forkThresholdSeries[20]?.forkThresholdRep, (forkThresholdSeries[20]?.theoreticalSupply ?? 0) / 20, 'fork-threshold Plot should keep the threshold at five percent of theoretical supply')
const clippedDeposit = calculateEscalationDepositModel({
	invalidBalance: 1,
	noBalance: 7,
	nonDecisionThreshold: 10,
	proposedDeposit: 5,
	repeatDeposit: true,
	startBond: 2,
	yesBalance: 9,
})
assert.equal(clippedDeposit.accepted, 3, 'deposit chart should clip accepted REP to remaining threshold room')
const tieAdjustedDeposit = calculateEscalationDepositModel({
	invalidBalance: 1,
	noBalance: 7,
	nonDecisionThreshold: 20,
	proposedDeposit: 2,
	repeatDeposit: true,
	startBond: 1,
	yesBalance: 9,
})
assert.equal(tieAdjustedDeposit.acceptedAttoRep, 1_999_999_999_999_999_999n, 'deposit chart should preserve the one-attoREP tie adjustment')
assert.equal(tieAdjustedDeposit.noAfterAttoRep, 8_999_999_999_999_999_999n, 'deposit chart should preserve the tie-adjusted post-deposit balance')
const normalizedFirstDeposit = calculateEscalationDepositModel({
	invalidBalance: 0,
	noBalance: 0,
	nonDecisionThreshold: 5,
	proposedDeposit: 5,
	repeatDeposit: false,
	startBond: 10,
	yesBalance: 0,
})
assert.equal(normalizedFirstDeposit.effectiveStartBondAttoRep, 4_999_999_999_999_999_999n, 'first-deposit Plot should normalize an over-threshold configured bond down by one attoREP')
assert.equal(normalizedFirstDeposit.acceptedAttoRep, 5_000_000_000_000_000_000n, 'first-deposit Plot should accept a threshold-reaching deposit after bond normalization')
assert.equal(normalizedFirstDeposit.previewReverts, false, 'first-deposit Plot should not apply invalid stored-game parameter rules')
assert.equal(
	calculateEscalationDepositModel({
		invalidBalance: 10,
		noBalance: 0,
		nonDecisionThreshold: 10,
		proposedDeposit: 2,
		repeatDeposit: true,
		startBond: 2,
		yesBalance: 10,
	}).previewReverts,
	true,
	'repeat-deposit Plot should reject a game whose non-decision state was already reached',
)
checkEscalationResponseExamples()
assert.deepEqual(calculateResolutionModel({ invalidBalance: 4, noBalance: 7, runningCost: 5, yesBalance: 6 }), { atCost: 2, result: 'None' }, 'resolution chart should keep two outcomes at cost unresolved')
assert.deepEqual(calculateResolutionModel({ invalidBalance: 0, noBalance: 0, runningCost: 5, yesBalance: 0 }), { atCost: 0, result: 'Invalid' }, 'resolution chart should resolve an empty timed-out game to Invalid')
