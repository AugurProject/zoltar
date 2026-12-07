import assert from '../../testSupport/simulator/utils/assert'
import { beforeEach, describe, test } from 'bun:test'
import type { AnvilWindowEthereum } from '../../testSupport/simulator/AnvilWindowEthereum'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { DAY, TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { addressString } from '../../testSupport/simulator/utils/bigint'
import { getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { depositIdOf, getEscrowedRepByVault, readCarryTotal, readEscalationGameEndDate, readIsDepositConsumed } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { statoblast_EscalationGame_EscalationGame, test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as proofLedgerArtifact } from '../../types/contractArtifact'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { ESCALATION_TIME_LENGTH, FRESH_FORK_RESPONSE_PERIOD } from './carryHelpers'
import { useEscalationGameFixture } from './fixture'

describe('Escalation Game: carried claim payouts', () => {
	const fixture = useEscalationGameFixture()
	const {
		reportBond,
		nonDecisionThresholdAttoRep,
		recursiveResolutionTargetCost,
		deployEscalationGameTestQuestionLedger,
		deployEscalationGameWithProofPool,
		startEscalationFromFork,
		resumeEscalationFromFork,
		fundEscalationGame,
		advanceForkContinuationPastStart,
		depositOnOutcomeViaProofTestQuestionLedger,
		withdrawCarriedDepositViaTestQuestionLedger,
		initializeCarryFromSourceViaTestQuestionLedger,
		deployForkContinuationEscalationGame,
	} = fixture
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient

	beforeEach(() => {
		mockWindow = fixture.mockWindow
		client = fixture.client
	})

	// The game's REP lives in its security pool reporter custody, not in the game contract.
	const readBacking = async (escalationGameAddress: Address) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGameAddress, functionName: 'getDisputeBackingAttoRep' })

	const readDepositCount = async (game: Address, outcome: QuestionOutcome) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getDepositCount', args: [outcome] })
	const claimCarried = async (child: { testQuestionLedgerAddress: Address }, origin: Address, outcome: QuestionOutcome, index: bigint) => await withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, origin, outcome, index)

	// Test-only: empties the game's reporter custody by moving its REP out as the game itself.
	const drainReporterCustody = async (testQuestionLedgerAddress: Address, escalationGameAddress: Address) => {
		await mockWindow.impersonateAccount(escalationGameAddress)
		await mockWindow.setBalance(escalationGameAddress, 10n ** 18n)
		const game = createWriteClient(mockWindow, BigInt(escalationGameAddress))
		const amountAttoRep = await readBacking(escalationGameAddress)
		await writeContractAndWait(game, () => game.writeContract({ abi: proofLedgerArtifact.abi, address: testQuestionLedgerAddress, functionName: 'transferFromGame', args: [escalationGameAddress, client.account.address, amountAttoRep] }))
	}

	test('#1670 exact payout exhaustion still reconciles inherited logical escrow', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 100n * reportBond)
		const child = await deployEscalationGameWithProofPool()
		await startEscalationFromFork(child.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, -FRESH_FORK_RESPONSE_PERIOD, QuestionOutcome.None, 100n * reportBond)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await resumeEscalationFromFork(child.escalationGameAddress)
		await depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 300n * reportBond)
		await mockWindow.setTime((await readEscalationGameEndDate(client, child.escalationGameAddress)) + DAY)
		await fixture.claimWinningDepositAndReadClaimLog(child.testQuestionLedgerAddress, 0n, QuestionOutcome.Yes)
		assert.strictEqual(await readBacking(child.escalationGameAddress), 0n, 'winner payout and haircut exhaust custody exactly')
		assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'totalDisputeStakedAttoRep' }), 100n * reportBond)
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'sweepResidualRepToQuestionLedger' }))
		assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'totalDisputeStakedAttoRep' }), 0n)
	})

	test('a carried claim pays the source game depositor without consulting vault escrow', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		const child = await deployForkContinuationEscalationGame(0n, await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.Yes))
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)

		const walletBalanceBefore = await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)
		await claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n)
		assert.strictEqual((await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)) - walletBalanceBefore, reportBond, 'the looked-up depositor should receive the aggregate-backed REP')
	})

	test('a carried claim needs no per-vault escrow record', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		const child = await deployForkContinuationEscalationGame(0n, await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.Yes))
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)

		await claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n, 'a carried claim should consume the winning liability')
	})

	test('aggregate-funded fork carry pays winning claims without vault migration and retires losing principal', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, addressString(TEST_ADDRESSES[2]), QuestionOutcome.Invalid, reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, addressString(TEST_ADDRESSES[1]), QuestionOutcome.No, 2n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 3n * reportBond)

		const parentInvalidTotal = await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.Invalid)
		const parentYesTotal = await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.Yes)
		const parentNoTotal = await readCarryTotal(client, parent.escalationGameAddress, QuestionOutcome.No)

		const child = await deployEscalationGameWithProofPool()
		await startEscalationFromFork(child.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, ESCALATION_TIME_LENGTH, QuestionOutcome.Yes, parentInvalidTotal + parentYesTotal + parentNoTotal)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await resumeEscalationFromFork(child.escalationGameAddress)
		await mockWindow.advanceTime(FRESH_FORK_RESPONSE_PERIOD + 1n)

		const winnerBalanceBefore = await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)
		await claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n)

		assert.ok((await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)) > winnerBalanceBefore, 'the looked-up winner should be paid from aggregate child REP')
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n, 'the winning claim should consume its liability')
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.No), 0n, 'the losing outcome should terminate without per-deposit claims')

		const residualRep = await readBacking(child.escalationGameAddress)
		assert.ok(residualRep > 0n, 'three nonzero outcome buckets should leave terminal losing carry after the winner is paid')
		await writeContractAndWait(client, async () =>
			client.writeContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: child.escalationGameAddress,
				functionName: 'sweepResidualRepToQuestionLedger',
				args: [],
			}),
		)
		assert.strictEqual(await readBacking(child.escalationGameAddress), 0n, 'terminal losing carry should become sweepable after every logical liability is zero')
	})

	test('carried claims reserve unpaid burns against actual tokens', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 100n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 20n * reportBond)
		const child = await deployForkContinuationEscalationGame(0n, 120n * reportBond)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await resumeEscalationFromFork(child.escalationGameAddress)
		await depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 300n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 300n * reportBond)
		await mockWindow.setTime((await readEscalationGameEndDate(client, child.escalationGameAddress)) + DAY)
		await drainReporterCustody(child.testQuestionLedgerAddress, child.escalationGameAddress)
		await fundEscalationGame(child.escalationGameAddress, 148n * reportBond)
		const yesCarryBefore = await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes)
		const walletBefore = await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)
		await assert.rejects(claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n), /Escrow low/)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), yesCarryBefore, 'failed funding check must not consume the deposit')
		assert.strictEqual(await readIsDepositConsumed(client, child.escalationGameAddress, depositIdOf(parent.escalationGameAddress, QuestionOutcome.Yes, 0n)), false, 'failed funding check must not record the deposit as consumed')
		assert.strictEqual(await getERC20Balance(client, getRepTokenAddress(0n), client.account.address), walletBefore, 'failed funding check must not pay the winner')
		await fundEscalationGame(child.escalationGameAddress, 32n * reportBond)
		await claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n)
		assert.strictEqual(await readBacking(child.escalationGameAddress), 0n, 'payout plus burn consumes the funded tokens')
		assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'totalDisputeStakedAttoRep' }), 600n * reportBond, 'token expenditure must preserve local principal accounting')
	})

	test('losing carried claims are unnecessary and cannot drain aggregate backing', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 2n * reportBond)
		const child = await deployForkContinuationEscalationGame(0n, 3n * reportBond)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)
		const walletBalanceBefore = await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)
		await assert.rejects(claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n), /Not winning outcome/)
		assert.strictEqual(await getERC20Balance(client, getRepTokenAddress(0n), client.account.address), walletBalanceBefore, 'a losing claim must not transfer REP')
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n, 'the losing inherited outcome should already be terminal')
	})

	test('carried winner payout applies the inherited reward schedule in child REP', async () => {
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, addressString(TEST_ADDRESSES[1]), QuestionOutcome.Yes, reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, addressString(TEST_ADDRESSES[2]), QuestionOutcome.No, reportBond)
		const child = await deployForkContinuationEscalationGame(0n, 3n * reportBond)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await advanceForkContinuationPastStart(child.escalationGameAddress, recursiveResolutionTargetCost)

		const walletBalanceBefore = await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)
		await claimCarried(child, parent.escalationGameAddress, QuestionOutcome.Yes, 0n)
		const walletBalanceAfter = await getERC20Balance(client, getRepTokenAddress(0n), client.account.address)
		assert.ok(walletBalanceAfter - walletBalanceBefore > reportBond, 'a carried winning claim should receive reward upside, not only its principal')
	})

	test('fork continuation inherits claim commitments without copying payout bundles', async () => {
		const source = await deployEscalationGameTestQuestionLedger()
		for (let ownerIndex = 1; ownerIndex <= 9; ownerIndex++) {
			await depositOnOutcomeViaProofTestQuestionLedger(source.testQuestionLedgerAddress, addressString(0x0000000000030000000000000000000000000000n + BigInt(ownerIndex)), QuestionOutcome.Yes, reportBond)
		}
		const sourceCarryTotal = await readCarryTotal(client, source.escalationGameAddress, QuestionOutcome.Yes)

		const child = await deployForkContinuationEscalationGame()
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, source.escalationGameAddress)
		await resumeEscalationFromFork(child.escalationGameAddress)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), sourceCarryTotal)
		assert.strictEqual(await readDepositCount(child.escalationGameAddress, QuestionOutcome.Yes), 0n, 'carried deposits stay in the source game')
		assert.ok((await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: child.escalationGameAddress, functionName: 'forkResumedAt', args: [] })) > 0n, 'continuation should resume in one call regardless of reporter count')
	})

	test('sybil reporters cannot exhaust a global payout-claim cap', async () => {
		const source = await deployEscalationGameTestQuestionLedger()
		for (let ownerIndex = 1; ownerIndex <= 65; ownerIndex++) {
			await depositOnOutcomeViaProofTestQuestionLedger(source.testQuestionLedgerAddress, addressString(0x0000000000040000000000000000000000000000n + BigInt(ownerIndex)), QuestionOutcome.Yes, reportBond)
		}
		assert.strictEqual(await readDepositCount(source.escalationGameAddress, QuestionOutcome.Yes), 65n)
	})

	test('an inherited commitment preserves child-local reporting capacity', async () => {
		const source = await deployEscalationGameTestQuestionLedger()
		for (let ownerIndex = 1; ownerIndex <= 65; ownerIndex++) {
			await depositOnOutcomeViaProofTestQuestionLedger(source.testQuestionLedgerAddress, addressString(0x0000000000050000000000000000000000000000n + BigInt(ownerIndex)), QuestionOutcome.Yes, reportBond)
		}

		const child = await deployEscalationGameWithProofPool()
		await startEscalationFromFork(child.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, -FRESH_FORK_RESPONSE_PERIOD)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, source.escalationGameAddress)
		await assert.rejects(depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 66n * reportBond), /Invalid deposit preview/)
		await resumeEscalationFromFork(child.escalationGameAddress)
		await depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, client.account.address, QuestionOutcome.No, 66n * reportBond)

		assert.strictEqual(await readDepositCount(child.escalationGameAddress, QuestionOutcome.No), 1n)
		assert.strictEqual(await getEscrowedRepByVault(client, child.escalationGameAddress, client.account.address), 66n * reportBond)
	})
})
