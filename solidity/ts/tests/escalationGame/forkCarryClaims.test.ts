import assert from '../../testSupport/simulator/utils/assert'
import { beforeEach, describe, test } from 'bun:test'
import { decodeEventLog, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import type { AnvilWindowEthereum } from '../../testSupport/simulator/AnvilWindowEthereum'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { MAX_UINT256 } from '../../testSupport/simulator/utils/constants'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { depositIdOf, getActivationTime, readCarryTotal, readForkCarryInitialized, readIsDepositConsumed } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { statoblast_EscalationGame_EscalationGame, test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger } from '../../types/contractArtifact'
import { isIgnorableLogDecodeError } from '../logDecodeErrors'
import { FRESH_FORK_RESPONSE_PERIOD, ESCALATION_TIME_LENGTH } from './carryHelpers'
import { useEscalationGameFixture } from './fixture'

describe('Escalation Game: deposit lists and carried claims', () => {
	const fixture = useEscalationGameFixture()
	const {
		reportBond,
		recursiveResolutionTargetCost,
		fundEscalationGame,
		advanceForkContinuationPastStart,
		resumeEscalationFromFork,
		depositOnOutcomeViaProofTestQuestionLedger,
		assertEscrowAccounting,
		withdrawCarriedDepositViaTestQuestionLedger,
		withdrawLocalDepositViaTestQuestionLedger,
		assertOutcomeCarryTotalsMatchComponents,
		initializeCarryViaTestQuestionLedger,
		initializeCarryFromSourceViaTestQuestionLedger,
		deployEscalationGameTestQuestionLedger,
		deployForkContinuationEscalationGame,
	} = fixture
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient

	beforeEach(() => {
		mockWindow = fixture.mockWindow
		client = fixture.client
	})

	const readDeposits = async (game: Address, outcome: QuestionOutcome, start = 0n, count = MAX_UINT256) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getDeposits', args: [outcome, start, count] })
	const readDepositCount = async (game: Address, outcome: QuestionOutcome) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getDepositCount', args: [outcome] })
	const readDeposit = async (game: Address, outcome: QuestionOutcome, index: bigint) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getDeposit', args: [outcome, index] })

	// A child continuing `parent`, resumed and past its curve so `Yes` is final.
	const deployFinalChildOf = async (parent: Address) => {
		const child = await deployForkContinuationEscalationGame(0n, await readCarryTotal(client, parent, QuestionOutcome.Yes))
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)
		return child
	}

	test('each outcome keeps its accepted deposits in arrival order; consumption is tracked separately', async () => {
		const { escalationGameAddress, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		const hash = await depositOnOutcomeViaProofTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 2n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 3n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, reportBond)
		const depositEvent = (await client.waitForTransactionReceipt({ hash })).logs
			.map(log => {
				try {
					return decodeEventLog({ abi: statoblast_EscalationGame_EscalationGame.abi, data: log.data, topics: log.topics })
				} catch (error) {
					if (!isIgnorableLogDecodeError(error)) throw error
					return undefined
				}
			})
			.find(log => log?.eventName === 'DepositOnOutcome')
		if (depositEvent?.eventName !== 'DepositOnOutcome') throw new Error('DepositOnOutcome log missing')
		assert.strictEqual(depositEvent.args.depositIndex, 0n, 'the event names the index in the outcome deposit list')
		assert.strictEqual(await readDepositCount(escalationGameAddress, QuestionOutcome.Yes), 3n)
		assert.strictEqual(await readDepositCount(escalationGameAddress, QuestionOutcome.No), 1n)
		assert.strictEqual(await readDepositCount(escalationGameAddress, QuestionOutcome.None), 0n)
		assert.deepStrictEqual(await readDeposits(escalationGameAddress, QuestionOutcome.None), [])
		assert.deepStrictEqual(await readDeposits(escalationGameAddress, QuestionOutcome.Yes), [
			{ depositor: client.account.address, amountAttoRep: reportBond, cumulativeAmountAttoRep: reportBond },
			{ depositor: client.account.address, amountAttoRep: 2n * reportBond, cumulativeAmountAttoRep: 3n * reportBond },
			{ depositor: client.account.address, amountAttoRep: 3n * reportBond, cumulativeAmountAttoRep: 6n * reportBond },
		])
		assert.deepStrictEqual(await readDeposits(escalationGameAddress, QuestionOutcome.Yes, 1n, 1n), [{ depositor: client.account.address, amountAttoRep: 2n * reportBond, cumulativeAmountAttoRep: 3n * reportBond }])
		assert.deepStrictEqual(await readDeposits(escalationGameAddress, QuestionOutcome.Yes, 5n, 2n), [])
		await assert.rejects(readDeposit(escalationGameAddress, QuestionOutcome.Yes, 3n), /Bad deposit index/)
		await assertEscrowAccounting(escalationGameAddress, 7n * reportBond)

		const activationTime = await getActivationTime(client, escalationGameAddress)
		await mockWindow.setTime(activationTime + ESCALATION_TIME_LENGTH + 1n)
		await withdrawLocalDepositViaTestQuestionLedger(testQuestionLedgerAddress, 1n, QuestionOutcome.Yes)
		assert.strictEqual(await readIsDepositConsumed(client, escalationGameAddress, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, 1n)), true)
		assert.strictEqual(await readIsDepositConsumed(client, escalationGameAddress, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, 0n)), false)
		assert.strictEqual(await readIsDepositConsumed(client, escalationGameAddress, depositIdOf(escalationGameAddress, QuestionOutcome.No, 1n)), false)
		assert.strictEqual((await readDeposit(escalationGameAddress, QuestionOutcome.Yes, 1n)).amountAttoRep, 2n * reportBond, 'a claim never edits the stored deposit')
		assert.strictEqual(await readCarryTotal(client, escalationGameAddress, QuestionOutcome.Yes), 4n * reportBond, 'claiming the middle deposit removes only its principal')
		await assertOutcomeCarryTotalsMatchComponents(escalationGameAddress)
	})

	test('an empty fork carry installs and records its source game', async () => {
		const child = await deployForkContinuationEscalationGame()
		await initializeCarryViaTestQuestionLedger(child.testQuestionLedgerAddress, [0n, 0n, 0n])
		assert.strictEqual(await readForkCarryInitialized(client, child.escalationGameAddress), true, 'an empty carry should not look uninitialized')
		assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'sourceGame' }), child.testQuestionLedgerAddress)
		assert.deepStrictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'getCarryTotalsAttoRep' }), [0n, 0n, 0n])
	})

	test('a continuation claims each carried deposit by looking it up in its source game', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 2n * reportBond)
		const child = await deployFinalChildOf(parent.escalationGameAddress)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 3n * reportBond)

		for (const index of [0n, 1n]) {
			const depositId = depositIdOf(parent.escalationGameAddress, QuestionOutcome.Yes, index)
			assert.strictEqual(await readIsDepositConsumed(client, child.escalationGameAddress, depositId), false)
			await withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress, QuestionOutcome.Yes, index)
			assert.strictEqual(await readIsDepositConsumed(client, child.escalationGameAddress, depositId), true, 'the child records the carried claim')
			assert.strictEqual(await readIsDepositConsumed(client, parent.escalationGameAddress, depositId), false, 'the source game is never written')
		}
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n)
		await assertOutcomeCarryTotalsMatchComponents(child.escalationGameAddress)
	})

	test('a carried deposit larger than the inherited total cannot consume unrelated local principal', async () => {
		const child = await deployForkContinuationEscalationGame(-FRESH_FORK_RESPONSE_PERIOD)
		// The stand-in source exports a smaller Yes total than the deposit it later reports at index 0.
		await initializeCarryViaTestQuestionLedger(child.testQuestionLedgerAddress, [0n, reportBond, 0n])
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger.abi,
				address: child.testQuestionLedgerAddress,
				functionName: 'setStubDeposit',
				args: [QuestionOutcome.Yes, { depositor: client.account.address, amountAttoRep: 3n * reportBond, cumulativeAmountAttoRep: 3n * reportBond }],
			}),
		)
		await resumeEscalationFromFork(child.escalationGameAddress)
		await depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 2n * reportBond)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)
		await assert.rejects(withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, child.testQuestionLedgerAddress, QuestionOutcome.Yes, 0n), /Carried source low/)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 3n * reportBond, 'rejection must preserve both inherited and local unresolved principal')
		await withdrawLocalDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, 0n, QuestionOutcome.Yes)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), reportBond, 'the independently funded local deposit must still settle')
		await assertOutcomeCarryTotalsMatchComponents(child.escalationGameAddress)
	})

	test('carried claims reject double claims, bad indexes, foreign games, losing outcomes and claims before finality', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 2n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, reportBond)
		const unrelated = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(unrelated.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)

		const carried = await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.Yes)
		const child = await deployForkContinuationEscalationGame(0n, carried + (await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.No)))
		await assert.rejects(withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress, QuestionOutcome.Yes, 0n), /Question not final/)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)

		const claim = (origin: Address, outcome: QuestionOutcome, index: bigint) => withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, origin, outcome, index)
		await assert.rejects(claim(parent.escalationGameAddress, QuestionOutcome.No, 0n), /Not winning outcome/)
		await assert.rejects(claim(parent.escalationGameAddress, QuestionOutcome.Yes, 1n), /Bad deposit index/)
		await assert.rejects(claim(unrelated.escalationGameAddress, QuestionOutcome.Yes, 0n), /Not a carried game/)
		await assert.rejects(claim(child.escalationGameAddress, QuestionOutcome.Yes, 0n), /Not a carried game/)
		await assert.rejects(claim(zeroAddress, QuestionOutcome.Yes, 0n), /Not a carried game/)
		await claim(parent.escalationGameAddress, QuestionOutcome.Yes, 0n)
		await assert.rejects(claim(parent.escalationGameAddress, QuestionOutcome.Yes, 0n), /Deposit settled/)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n)
		assert.strictEqual(await readIsDepositConsumed(client, child.escalationGameAddress, depositIdOf(unrelated.escalationGameAddress, QuestionOutcome.Yes, 0n)), false)
	})

	test('a carry is unfunded until its backing arrives', async () => {
		const child = await deployForkContinuationEscalationGame(0n, 2n * reportBond)
		await assert.rejects(advanceForkContinuationPastStart(child.escalationGameAddress), /Fork carry underfunded/)
		await initializeCarryViaTestQuestionLedger(child.testQuestionLedgerAddress, [0n, reportBond, 0n])
		await assert.rejects(advanceForkContinuationPastStart(child.escalationGameAddress), /Fork carry underfunded/)
		await fundEscalationGame(child.escalationGameAddress, reportBond)
		await advanceForkContinuationPastStart(child.escalationGameAddress)
	})
})
