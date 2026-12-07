import assert from '../../testSupport/simulator/utils/assert'
import { beforeEach, describe, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import type { AnvilWindowEthereum } from '../../testSupport/simulator/AnvilWindowEthereum'
import { createWriteClient, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { contractExists } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { getActivationTime, getBalances, getQuestionResolution, readEscalationGameEndDate, readCarryTotal } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { statoblast_EscalationGame_EscalationGame, statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier, test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as escalationGameProofTestPoolArtifact } from '../../types/contractArtifact'
import { ESCALATION_TIME_LENGTH, FRESH_FORK_RESPONSE_PERIOD } from './carryHelpers'
import { useEscalationGameFixture } from './fixture'

describe('Escalation Game: lifecycle and guards', () => {
	const fixture = useEscalationGameFixture()
	const {
		reportBond,
		nonDecisionThresholdAttoRep,
		deployEscalationGameTestQuestionLedger,
		deployEscalationGameWithProofPool,
		startEscalation,
		startEscalationFromFork,
		resumeEscalationFromFork,
		fundEscalationGame,
		depositOnOutcomeViaProofTestQuestionLedger,
		depositOnOutcomeViaTestQuestionLedger,
		withdrawCarriedDepositViaTestQuestionLedger,
		initializeCarryViaTestQuestionLedger,
		initializeCarryFromSourceViaTestQuestionLedger,
		deployForkContinuationEscalationGame,
	} = fixture
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient

	beforeEach(() => {
		mockWindow = fixture.mockWindow
		client = fixture.client
	})

	test('#1669 the deposit preview rejects an unresumed continuation and opens after resume', async () => {
		const child = await deployForkContinuationEscalationGame()
		const preview = () => client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'previewDepositOnOutcome', args: [QuestionOutcome.Yes, reportBond] })
		await assert.rejects(preview(), /Invalid deposit preview/)
		await initializeCarryViaTestQuestionLedger(child.testQuestionLedgerAddress, [0n, 0n, 0n])
		await resumeEscalationFromFork(child.escalationGameAddress)
		assert.deepStrictEqual(await preview(), [reportBond, reportBond])
	})

	test('a start-bond lead flip at activation buys no response period beyond the curve', async () => {
		const { escalationGameAddress: game, testQuestionLedgerAddress: pool } = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaTestQuestionLedger(pool, client.account.address, QuestionOutcome.Yes, reportBond)
		const activation = await getActivationTime(client, game)
		assert.strictEqual(await readEscalationGameEndDate(client, game), activation)
		await mockWindow.setTime(activation - 1n)
		await depositOnOutcomeViaTestQuestionLedger(pool, client.account.address, QuestionOutcome.No, 2n * reportBond)
		assert.strictEqual((await client.getBlock()).timestamp, activation)
		// The deadline is the curve crossing of the median (Yes's start bond), not a fresh response period.
		const end = await readEscalationGameEndDate(client, game)
		const median = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getBindingCapitalAttoRep' })
		const curveAt = (elapsed: bigint) => client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'computeIterativeAttritionCostAttoRep', args: [elapsed] })
		assert.ok((await curveAt(end - activation)) <= median)
		assert.ok((await curveAt(end - activation + 1n)) > median)
		assert.ok(end < activation + FRESH_FORK_RESPONSE_PERIOD)
		const finalResolution = () => client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getFinalQuestionResolution' })
		await mockWindow.setTime(end + 1n)
		assert.strictEqual(await finalResolution(), BigInt(QuestionOutcome.No))
	})

	test('can start a game', async () => {
		const { escalationGameAddress: escalationGame, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		assert.ok(await contractExists(client, escalationGame), 'game was deployed')
		const outcomeBalances = await getBalances(client, escalationGame)
		assert.strictEqual(outcomeBalances.yes, 0n, 'yes stake')
		assert.strictEqual(outcomeBalances.no, 0n, 'no stake')
		assert.strictEqual(outcomeBalances.invalid, 0n, 'invalid stake')

		const activationTime = await getActivationTime(client, escalationGame)
		assert.strictEqual(activationTime !== 0n, true, 'game was started')
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, reportBond)
		const outcomeBalancesAfterDeposit = await getBalances(client, escalationGame)
		assert.strictEqual(outcomeBalancesAfterDeposit.yes, 0n, 'yes stake')
		assert.strictEqual(outcomeBalancesAfterDeposit.no, reportBond, 'no stake')
		assert.strictEqual(outcomeBalancesAfterDeposit.invalid, 0n, 'invalid stake')
	})

	test('start and fork-resume lifecycle guards report every reachable failure reason', async () => {
		const attacker = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const unauthorized = await deployEscalationGameWithProofPool()
		await assert.rejects(
			attacker.writeContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: unauthorized.escalationGameAddress,
				functionName: 'start',
				args: [reportBond, nonDecisionThresholdAttoRep],
			}),
			/execution reverted/,
		)

		const thresholdTooLow = await deployEscalationGameWithProofPool()
		await assert.rejects(startEscalation(thresholdTooLow.escalationGameAddress, reportBond, reportBond), /Invalid game start/)
		const zeroBond = await deployEscalationGameWithProofPool()
		await assert.rejects(startEscalation(zeroBond.escalationGameAddress, 0n, reportBond), /Invalid game start/)
		const subRepBond = await deployEscalationGameWithProofPool()
		await startEscalation(subRepBond.escalationGameAddress, 1n, 2n)
		assert.strictEqual(
			await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: subRepBond.escalationGameAddress,
				functionName: 'startBondAttoRep',
				args: [],
			}),
			1n,
			'a positive one-attoREP bond must remain available when live REP supply falls below one whole REP',
		)

		const alreadyStarted = await deployEscalationGameTestQuestionLedger()
		await assert.rejects(startEscalation(alreadyStarted.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep), /Invalid game start/)
		await assert.rejects(resumeEscalationFromFork(alreadyStarted.escalationGameAddress), /No fork mode/)

		const excessiveForkTime = await deployEscalationGameWithProofPool()
		await assert.rejects(startEscalationFromFork(excessiveForkTime.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, ESCALATION_TIME_LENGTH + 1n), /execution reverted|Reverted without a reason/i)

		const fork = await deployForkContinuationEscalationGame()
		await assert.rejects(
			attacker.writeContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: fork.escalationGameAddress,
				functionName: 'resumeFromFork',
				args: [],
			}),
			/Only pool/,
		)
		await assert.rejects(resumeEscalationFromFork(fork.escalationGameAddress), /Fork carry underfunded/)
		await initializeCarryViaTestQuestionLedger(fork.testQuestionLedgerAddress, [0n, 0n, 0n])
		await resumeEscalationFromFork(fork.escalationGameAddress)
		await assert.rejects(resumeEscalationFromFork(fork.escalationGameAddress), /Fork resumed/)
	})

	test('carry installation guards reject wrong callers, modes and repeated installs', async () => {
		const normal = await deployEscalationGameTestQuestionLedger()
		await assert.rejects(initializeCarryViaTestQuestionLedger(normal.testQuestionLedgerAddress, [0n, 0n, 0n]), /No fork mode/)

		const unauthorized = await deployForkContinuationEscalationGame()
		await assert.rejects(
			client.writeContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: unauthorized.escalationGameAddress,
				functionName: 'initializeForkCarry',
				args: [unauthorized.testQuestionLedgerAddress],
			}),
			/Only pool/,
		)

		const repeated = await deployForkContinuationEscalationGame()
		await initializeCarryViaTestQuestionLedger(repeated.testQuestionLedgerAddress, [0n, 0n, 0n])
		await assert.rejects(initializeCarryViaTestQuestionLedger(repeated.testQuestionLedgerAddress, [0n, 0n, 0n]), /Carry initialized/)
	})

	test('deposit preview rejects a tie trim that accepts zero REP (#1413)', async () => {
		const { escalationGameAddress, testQuestionLedgerAddress } = await deployEscalationGameWithProofPool()
		await startEscalation(escalationGameAddress, 1n, 2n)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 1n)
		const preview = (amount: bigint) => client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGameAddress, functionName: 'previewDepositOnOutcome', args: [QuestionOutcome.No, amount] })
		await assert.rejects(preview(1n), /Invalid deposit preview/)
		assert.deepStrictEqual(await preview(2n), [2n, 2n])
	})

	test('deposit preview and recording guards cover resolved and full outcomes', async () => {
		const record = (testQuestionLedgerAddress: Address, amountAttoRep: bigint, expectedCumulativeAmount: bigint) =>
			client.writeContract({
				abi: escalationGameProofTestPoolArtifact.abi,
				address: testQuestionLedgerAddress,
				functionName: 'recordDeposit',
				args: [client.account.address, QuestionOutcome.Yes, amountAttoRep, expectedCumulativeAmount],
			})

		const fresh = await deployEscalationGameTestQuestionLedger()
		await assert.rejects(
			client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: fresh.escalationGameAddress,
				functionName: 'previewDepositOnOutcome',
				args: [QuestionOutcome.None, reportBond],
			}),
			/Invalid deposit preview/,
		)

		const full = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(full.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, nonDecisionThresholdAttoRep)
		await assert.rejects(
			client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: full.escalationGameAddress,
				functionName: 'previewDepositOnOutcome',
				args: [QuestionOutcome.Yes, reportBond],
			}),
			/Invalid deposit preview/,
		)
		await assert.rejects(record(full.testQuestionLedgerAddress, reportBond, nonDecisionThresholdAttoRep + reportBond), /Outcome full/)

		const resolved = await deployEscalationGameWithProofPool()
		await startEscalationFromFork(resolved.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, ESCALATION_TIME_LENGTH, QuestionOutcome.Yes)
		await initializeCarryViaTestQuestionLedger(resolved.testQuestionLedgerAddress, [0n, 0n, 0n])
		await resumeEscalationFromFork(resolved.escalationGameAddress)
		await mockWindow.advanceTime(FRESH_FORK_RESPONSE_PERIOD + 1n)
		await assert.rejects(
			client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: resolved.escalationGameAddress,
				functionName: 'previewDepositOnOutcome',
				args: [QuestionOutcome.Yes, reportBond],
			}),
			/Invalid deposit preview/,
		)
		await assert.rejects(depositOnOutcomeViaProofTestQuestionLedger(resolved.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond), /Invalid deposit preview/)
	})

	for (const elapsed of [1n, FRESH_FORK_RESPONSE_PERIOD - 1n, FRESH_FORK_RESPONSE_PERIOD, FRESH_FORK_RESPONSE_PERIOD + 1n]) {
		test(`an expired continuation rejects a response at elapsed ${elapsed} without a fresh grace period`, async () => {
			const parent = await deployEscalationGameTestQuestionLedger()
			await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 100n * reportBond)
			const child = await deployForkContinuationEscalationGame(0n, 100n * reportBond)
			await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
			await fundEscalationGame(child.escalationGameAddress, 300n * reportBond)
			await resumeEscalationFromFork(child.escalationGameAddress)
			const resumedAt = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'forkResumedAt' })
			const beforeBoundary = await mockWindow.anvilSnapshot()
			await mockWindow.setTime(resumedAt + elapsed)
			assert.strictEqual(await getQuestionResolution(client, child.escalationGameAddress), QuestionOutcome.Yes)
			const finalResolution = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'getFinalQuestionResolution' })
			const preview = () => client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'previewDepositOnOutcome', args: [QuestionOutcome.No, 300n * reportBond] })
			// Deposit in a transaction as well: the preview inside execution must not diverge from the read-only quote.
			const record = () => depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 300n * reportBond)
			const recordAtBoundary = async () => {
				await mockWindow.anvilRevert(beforeBoundary)
				if (elapsed > 1n) await mockWindow.setTime(resumedAt + elapsed - 1n)
				return record()
			}
			assert.strictEqual(await readEscalationGameEndDate(client, child.escalationGameAddress), resumedAt)
			assert.strictEqual(finalResolution, BigInt(QuestionOutcome.Yes))
			await assert.rejects(preview(), /Invalid deposit preview/)
			await assert.rejects(recordAtBoundary(), /Invalid deposit preview/)
			assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.No), 0n)
		})
	}

	test('proof verifier public boundaries expose deterministic error reasons', async () => {
		const { proofVerifierAddress } = await deployEscalationGameWithProofPool()
		const verifierAbi = statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi

		await assert.rejects(client.readContract({ abi: verifierAbi, address: proofVerifierAddress, functionName: 'computeIterativeAttritionCostAttoRep', args: [1n, 2n, 0n, 2n, 1n] }), /Time too high/)
	})

	test('proof verifier preserves exact power-of-two logarithm components', async () => {
		const { proofVerifierAddress } = await deployEscalationGameWithProofPool()
		const verifierAbi = statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi
		const lowValue = 10n ** 18n
		const ln2Scaled = 693_147n

		for (let exponent = 1n; exponent <= 8n; exponent++) {
			const highValue = lowValue << exponent
			assert.strictEqual(
				await client.readContract({
					abi: verifierAbi,
					address: proofVerifierAddress,
					functionName: 'computeLnRatioScaled',
					args: [lowValue, highValue],
				}),
				exponent * ln2Scaled,
				`exact 2^${exponent} ratio should preserve its logarithm component`,
			)
		}

		const belowBoundary = await client.readContract({
			abi: verifierAbi,
			address: proofVerifierAddress,
			functionName: 'computeLnRatioScaled',
			args: [lowValue, 2n * lowValue - 1n],
		})
		const aboveBoundary = await client.readContract({
			abi: verifierAbi,
			address: proofVerifierAddress,
			functionName: 'computeLnRatioScaled',
			args: [lowValue, 2n * lowValue + 1n],
		})
		assert.ok(belowBoundary > 0n && belowBoundary <= ln2Scaled, 'ratio immediately below two should remain positive and bounded')
		assert.ok(aboveBoundary >= ln2Scaled, 'ratio immediately above two should retain the normalized ln(2) component')
	})

	test('a rejected carried claim leaves the inherited carry untouched', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		const parentCarryTotal = await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.Yes)

		const child = await deployEscalationGameWithProofPool()
		await startEscalationFromFork(child.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, ESCALATION_TIME_LENGTH, QuestionOutcome.Yes, parentCarryTotal)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await resumeEscalationFromFork(child.escalationGameAddress)
		await mockWindow.advanceTime(FRESH_FORK_RESPONSE_PERIOD + 1n)
		assert.strictEqual(await getQuestionResolution(client, child.escalationGameAddress), QuestionOutcome.Yes, 'the carried balances should resolve to the fixed child outcome')

		const claim = (origin: Address, depositIndex: bigint) => withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, origin, QuestionOutcome.Yes, depositIndex)
		await assert.rejects(claim(parent.escalationGameAddress, 1n), /Bad deposit index/)
		await assert.rejects(claim(child.escalationGameAddress, 0n), /Not a carried game/)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), parentCarryTotal, 'a rejected claim must preserve the inherited carry total')
		await claim(parent.escalationGameAddress, 0n)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n)
	})
})
