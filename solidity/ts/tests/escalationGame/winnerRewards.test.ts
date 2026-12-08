import assert from '../../testSupport/simulator/utils/assert'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import type { AnvilWindowEthereum } from '../../testSupport/simulator/AnvilWindowEthereum'
import { createWriteClient, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { BURN_ADDRESS, TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { addressString } from '../../testSupport/simulator/utils/bigint'
import { getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { depositIdOf, getActivationTime, getBalances, getQuestionResolution, readBindingCapital } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { ESCALATION_TIME_LENGTH } from './carryHelpers'
import { useEscalationGameFixture } from './fixture'

describe('Escalation Game: tie-breaking and winner rewards', () => {
	const fixture = useEscalationGameFixture()
	const { reportBond, deployEscalationGameTestQuestionLedger, depositOnOutcomeViaTestQuestionLedger, claimWinningDepositAndReadClaimLog } = fixture
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient

	beforeEach(() => {
		mockWindow = fixture.mockWindow
		client = fixture.client
	})

	/** Moves the chain clock one second past the escalation period of `escalationGame`. */
	const endEscalation = async (escalationGame: Address) => {
		await mockWindow.setTime((await getActivationTime(client, escalationGame)) + ESCALATION_TIME_LENGTH + 1n)
	}

	test('depositOnOutcome prevents tie by refunding 1 attoREP', async () => {
		const { escalationGameAddress: escalationGame, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		const depositAmount = 100n * reportBond
		// Deposit on Yes to establish a leader
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, depositAmount)
		// Deposit same amount on Invalid; would tie, but fix reduces by 1 attoREP
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Invalid, depositAmount)
		const balances = await getBalances(client, escalationGame)
		assert.strictEqual(balances.yes, depositAmount, 'Yes balance as leader')
		assert.strictEqual(balances.invalid, depositAmount - 1n, 'Invalid balance reduced by 1 attoREP')
		assert.strictEqual(balances.no, 0n, 'No balance remains zero')
		// Advance time past game end
		await endEscalation(escalationGame)
		const resolution = await getQuestionResolution(client, escalationGame)
		assert.strictEqual(resolution, QuestionOutcome.Yes, 'Winner should be Yes')
	})

	test('deposit on leading outcome does not trigger tie-breaking adjustment', async () => {
		const { escalationGameAddress: escalationGame, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		const amount1 = 100n * reportBond
		const amount2 = 50n * reportBond
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, amount1)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, amount2)
		const balances = await getBalances(client, escalationGame)
		assert.strictEqual(balances.yes, amount1 + amount2, 'Yes balance increased without adjustment')
		assert.strictEqual(balances.invalid, 0n, 'Invalid balance zero')
		assert.strictEqual(balances.no, 0n, 'No balance zero')
		await endEscalation(escalationGame)
		const resolution = await getQuestionResolution(client, escalationGame)
		assert.strictEqual(resolution, QuestionOutcome.Yes, 'Resolution should be Yes')
	})

	test('claimLocalDeposit pays the pro-rata reward for a deposit fully below binding capital', async () => {
		const { escalationGameAddress, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		const winningDepositorAddress = client.account.address
		const losingDepositorAddress = createWriteClient(mockWindow, TEST_ADDRESSES[1]).account.address
		const firstWinningDeposit = 5n * 10n ** 18n
		const secondWinningDeposit = 5n * 10n ** 18n
		const thirdWinningDeposit = 5n * 10n ** 18n
		const excessWinningDeposit = 2n * 10n ** 18n
		const losingDeposit = 10n * 10n ** 18n

		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, winningDepositorAddress, QuestionOutcome.Yes, firstWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, winningDepositorAddress, QuestionOutcome.Yes, secondWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, winningDepositorAddress, QuestionOutcome.Yes, thirdWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, winningDepositorAddress, QuestionOutcome.Yes, excessWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, losingDepositorAddress, QuestionOutcome.No, losingDeposit)

		await endEscalation(escalationGameAddress)

		assert.strictEqual(await getQuestionResolution(client, escalationGameAddress), QuestionOutcome.Yes, 'Resolution should be Yes')
		const burnBalanceBeforeClaim = await getERC20Balance(client, getRepTokenAddress(0n), addressString(BURN_ADDRESS))
		const claimLog = await claimWinningDepositAndReadClaimLog(testQuestionLedgerAddress, 0n, QuestionOutcome.Yes)
		assert.strictEqual(await readBindingCapital(client, escalationGameAddress), losingDeposit, 'Binding capital should be the losing-side 10 REP depth')
		assert.strictEqual(claimLog.args.depositor, winningDepositorAddress, 'claim event should identify the winning depositor')
		assert.strictEqual(claimLog.args.outcome, BigInt(QuestionOutcome.Yes), 'claim event should identify the winning outcome')
		assert.strictEqual(claimLog.args.depositId, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, 0n), 'claim event should identify the deposit by game, outcome and index')
		assert.strictEqual(claimLog.args.originalDepositAmountAttoRep, firstWinningDeposit, 'claim event should include the original winning principal')
		assert.strictEqual(claimLog.args.amountToWithdrawAttoRep, 7n * 10n ** 18n, 'The first 5 REP winning deposit should receive its 2 REP pro-rata reward share')
		assert.ok(claimLog.args.burnAmountAttoRep > 0n, 'a winning escalation claim should charge a positive deterrence haircut')
		assert.strictEqual((await getERC20Balance(client, getRepTokenAddress(0n), addressString(BURN_ADDRESS))) - burnBalanceBeforeClaim, claimLog.args.burnAmountAttoRep, 'a non-forking escalation game should burn the winner haircut outside fork migration')
		assert.strictEqual(claimLog.args.transferredRep, true, 'direct winning claims should transfer REP to the depositor')
	})

	test('claimLocalDeposit treats the region between binding capital and the reward cap as the first-come safety boundary', async () => {
		const { escalationGameAddress, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		const firstWinningDepositorAddress = client.account.address
		const secondWinningDepositorAddress = createWriteClient(mockWindow, TEST_ADDRESSES[1]).account.address
		const losingDepositorAddress = createWriteClient(mockWindow, TEST_ADDRESSES[2]).account.address
		const firstWinningDeposit = 20n * 10n ** 18n
		const secondWinningDeposit = 14n * 10n ** 18n
		const losingDeposit = 20n * 10n ** 18n

		// Reward eligibility is intentionally append-order dependent on the winning side.
		// The first 20 REP deposit fills the binding-capital region, so the later 14 REP deposit
		// only overlaps the final 10 REP safety-boundary slice and earns a reward on that slice alone.
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, firstWinningDepositorAddress, QuestionOutcome.Yes, firstWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, secondWinningDepositorAddress, QuestionOutcome.Yes, secondWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, losingDepositorAddress, QuestionOutcome.No, losingDeposit)

		await endEscalation(escalationGameAddress)

		assert.strictEqual(await getQuestionResolution(client, escalationGameAddress), QuestionOutcome.Yes, 'Resolution should be Yes')
		const claimLog = await claimWinningDepositAndReadClaimLog(testQuestionLedgerAddress, 1n, QuestionOutcome.Yes)
		assert.strictEqual(await readBindingCapital(client, escalationGameAddress), losingDeposit, 'Binding capital should be the losing-side 20 REP depth')
		assert.strictEqual(claimLog.args.depositor, secondWinningDepositorAddress, 'claim event should identify the crossing depositor')
		assert.strictEqual(claimLog.args.outcome, BigInt(QuestionOutcome.Yes), 'claim event should identify the winning outcome')
		assert.strictEqual(claimLog.args.depositId, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, 1n), 'claim event should identify the crossing deposit')
		assert.strictEqual(claimLog.args.originalDepositAmountAttoRep, secondWinningDeposit, 'claim event should include the crossing principal')
		assert.strictEqual(claimLog.args.amountToWithdrawAttoRep, 18n * 10n ** 18n, 'The 14 REP crossing deposit should earn reward on its 10 REP safety-boundary slice and principal on its 4 REP excess slice')
		assert.strictEqual(claimLog.args.transferredRep, true, 'direct winning claims should transfer REP to the depositor')
	})

	test('claimLocalDeposit shares the full reward pool across actual winning principal when winning depth stays below the reward cap', async () => {
		const { escalationGameAddress, testQuestionLedgerAddress } = await deployEscalationGameTestQuestionLedger()
		const firstWinningDepositorAddress = client.account.address
		const secondWinningDepositorAddress = createWriteClient(mockWindow, TEST_ADDRESSES[1]).account.address
		const losingDepositorAddress = createWriteClient(mockWindow, TEST_ADDRESSES[2]).account.address
		const firstWinningDeposit = 14n * 10n ** 18n
		const secondWinningDeposit = 10n * 10n ** 18n
		const losingDeposit = 20n * 10n ** 18n

		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, firstWinningDepositorAddress, QuestionOutcome.Yes, firstWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, secondWinningDepositorAddress, QuestionOutcome.Yes, secondWinningDeposit)
		await depositOnOutcomeViaTestQuestionLedger(testQuestionLedgerAddress, losingDepositorAddress, QuestionOutcome.No, losingDeposit)

		await endEscalation(escalationGameAddress)

		assert.strictEqual(await getQuestionResolution(client, escalationGameAddress), QuestionOutcome.Yes, 'Resolution should be Yes')
		const firstClaimLog = await claimWinningDepositAndReadClaimLog(testQuestionLedgerAddress, 0n, QuestionOutcome.Yes)
		const secondClaimLog = await claimWinningDepositAndReadClaimLog(testQuestionLedgerAddress, 1n, QuestionOutcome.Yes)
		assert.strictEqual(await readBindingCapital(client, escalationGameAddress), losingDeposit, 'Binding capital should be the losing-side 20 REP depth')
		assert.strictEqual(firstClaimLog.args.depositor, firstWinningDepositorAddress, 'first claim event should identify its depositor')
		assert.strictEqual(firstClaimLog.args.depositId, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, 0n), 'first claim event should identify the first deposit')
		assert.strictEqual(firstClaimLog.args.originalDepositAmountAttoRep, firstWinningDeposit, 'first claim event should include original principal')
		assert.strictEqual(firstClaimLog.args.amountToWithdrawAttoRep, 21n * 10n ** 18n, 'The first 14 REP winning deposit should receive its 7 REP pro-rata reward share')
		assert.strictEqual(firstClaimLog.args.transferredRep, true, 'first direct claim should transfer REP')
		assert.strictEqual(secondClaimLog.args.depositor, secondWinningDepositorAddress, 'second claim event should identify its depositor')
		assert.strictEqual(secondClaimLog.args.depositId, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, 1n), 'second claim event should identify the second deposit')
		assert.strictEqual(secondClaimLog.args.originalDepositAmountAttoRep, secondWinningDeposit, 'second claim event should include original principal')
		assert.strictEqual(secondClaimLog.args.amountToWithdrawAttoRep, 15n * 10n ** 18n, 'The second 10 REP winning deposit should receive its 5 REP pro-rata reward share')
		assert.strictEqual(secondClaimLog.args.transferredRep, true, 'second direct claim should transfer REP')
	})
})
