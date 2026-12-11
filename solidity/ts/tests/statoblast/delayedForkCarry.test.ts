import { describe, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { formatStorageSlot, getAddressMappingStorageSlot } from '../../testSupport/storage'
import {
	statoblast_escalation_EscalationGame_EscalationGame,
	statoblast_questions_QuestionLedger_QuestionLedger,
	statoblast_questions_QuestionForker_QuestionForker,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	Zoltar_Zoltar,
} from '../../types/contractArtifact'
import assert from '../../testSupport/simulator/utils/assert'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { DAY, TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { getEscalationGameOutcomeState, toGameNativeTime } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { getRepToken, getQuestionLedgersEscalationGame, getSystemState } from '../../testSupport/simulator/utils/contracts/questionLedger'
import { addRepToMigrationBalance, splitMigrationRep, forkUniverse, getZoltarAddress, getZoltarForkThreshold } from '../../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion } from '../../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { approveToken, getChildUniverseId, getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { SystemState } from '../../testSupport/simulator/types/statoblastTypes'
import { assertEveryDepositPathRejects } from './forkedDepositGuards'
import { useSecurityPoolFixture } from './securityPoolFixture'

const ATTO_REP_PER_REP = 10n ** 18n

describe('Statoblast: delayed repeated-fork carry', () => {
	const securityPool = useSecurityPoolFixture()
	const fixture = securityPool.base
	const native = () => securityPool.poolFor(fixture.questionId)
	const depositToEscalationGame = async (sender: WriteClient, pool: Address, outcome: QuestionOutcome, amount: bigint) => {
		await approveToken(sender, await getRepToken(sender, pool), pool)
		return writeContractAndWait(sender, () => sender.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [outcome, amount] }))
	}
	const activateChild = async (source: Address, universe: bigint) => {
		const { client, mockWindow } = fixture
		const controller = await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool.securityPool, functionName: 'forkController' })
		const forkTime = await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getForkTime', args: [universe] })
		await mockWindow.setTime(forkTime + 63n * DAY)
		await writeContractAndWait(client, () => client.writeContract({ abi: coordinatorArtifact.abi, address: controller, functionName: 'startBranch', args: [universe, 1n] }))
		const child = getChildUniverseId(universe, QuestionOutcome.Yes)
		await writeContractAndWait(client, () => client.writeContract({ abi: coordinatorArtifact.abi, address: controller, functionName: 'finalizeBranch', args: [child] }))
		const target = { abi: statoblast_questions_QuestionForker_QuestionForker.abi, address: getInfraContractAddresses().questionForker }
		await writeContractAndWait(client, () => client.writeContract({ ...target, functionName: 'materialize', args: [source, child, false] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target, functionName: 'materialize', args: [source, child, true] }))
		return securityPool.poolFor(fixture.questionId, child, source)
	}

	async function resumePool(pool: Address) {
		const { client } = fixture
		// Activation makes the child operational and resumes its continuation game together.
		assert.equal(await getSystemState(client, pool), SystemState.Operational)
	}

	async function setupInheritedDispute() {
		const { client, mockWindow, questionData, outcomes, genesisUniverse } = fixture
		const questionLedgerAddresses = native()
		const noDepositor = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		await mockWindow.setTime(questionData.endTime + 10000n)
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, 100n * ATTO_REP_PER_REP)
		await depositToEscalationGame(noDepositor, questionLedgerAddresses.questionLedger, QuestionOutcome.No, 80n * ATTO_REP_PER_REP)
		const parentGame = await getQuestionLedgersEscalationGame(client, questionLedgerAddresses.questionLedger)
		// The NO deposit stays in the parent game; every later continuation reads it there.
		const claim = { originGame: parentGame, depositIndex: 0n }
		const firstQuestion = { ...questionData, title: 'delayed carry first unrelated fork' }
		await createQuestion(noDepositor, firstQuestion, outcomes)
		await approveToken(noDepositor, await getRepToken(client, questionLedgerAddresses.questionLedger), getZoltarAddress())
		await forkUniverse(noDepositor, genesisUniverse, getQuestionId(firstQuestion, outcomes))
		const universe = getChildUniverseId(genesisUniverse, QuestionOutcome.Yes)
		const pool = await activateChild(questionLedgerAddresses.questionLedger, genesisUniverse)
		await resumePool(pool.questionLedger)
		const game = await getQuestionLedgersEscalationGame(client, pool.questionLedger)
		assert.equal((await getEscalationGameOutcomeState(client, game, QuestionOutcome.Yes)).inheritedUnresolvedTotalAttoRep, 100n * ATTO_REP_PER_REP)
		assert.equal((await getEscalationGameOutcomeState(client, game, QuestionOutcome.No)).inheritedUnresolvedTotalAttoRep, 80n * ATTO_REP_PER_REP)
		const deadline = await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: game, functionName: 'getEscalationGameEndDate' })
		const secondQuestion = { ...questionData, title: 'delayed carry second unrelated fork' }
		await createQuestion(noDepositor, secondQuestion, outcomes)
		const repToken = await getRepToken(client, pool.questionLedger)
		const forkThreshold = await getZoltarForkThreshold(client, universe)
		// Only fund the unrelated fork initiator; carry principal and backing come from real migrations.
		const balanceSlot = formatStorageSlot(getAddressMappingStorageSlot(noDepositor.account.address, 0n))
		await mockWindow.addStateOverrides({ [repToken]: { stateDiff: { [balanceSlot]: forkThreshold * 2n } } })
		await approveToken(noDepositor, repToken, getZoltarAddress())
		return { noDepositor, pool, game, parentGame, universe, deadline, claim, secondQuestionId: getQuestionId(secondQuestion, outcomes) }
	}

	test('a resumed continuation rejects every deposit path once its own universe forks', async () => {
		const { client } = fixture
		const { noDepositor, pool, game, universe, secondQuestionId } = await setupInheritedDispute()
		// Live and open before its universe forks.
		await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: game, functionName: 'previewDepositOnOutcome', args: [QuestionOutcome.No, 10n * ATTO_REP_PER_REP] })
		await forkUniverse(noDepositor, universe, secondQuestionId)
		await assertEveryDepositPathRejects(noDepositor, pool.questionLedger, game, 'Forked')
	})

	for (const { offset, name } of [
		{ offset: -DAY, name: 'a pre-deadline fork preserves the original NO claim through delayed migration and a winner reversal' },
		{ offset: 0n, name: 'a fork exactly at the deadline preserves every outcome through delayed migration' },
		{ offset: -1n, name: 'a fork one second before the deadline preserves child recovery without restarting reporting' },
		{ offset: DAY, name: 'a fork after genuine settlement retires losing inherited principal' },
	]) {
		test(name, async () => {
			const { client, mockWindow } = fixture
			const { noDepositor, pool, game, parentGame, universe, deadline, claim, secondQuestionId } = await setupInheritedDispute()
			const carryTotals = () => client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: game, functionName: 'getCarryTotalsAttoRep' })
			const beforeFork = await carryTotals()
			// The fixture includes each transaction at latest block time + 1.
			const forkAt = deadline + offset
			await mockWindow.setTime(forkAt - 1n)
			const finalizedBeforeFork = offset === DAY
			assert.equal(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: game, functionName: 'getFinalQuestionResolution' }), BigInt(finalizedBeforeFork ? QuestionOutcome.Yes : QuestionOutcome.None))
			await forkUniverse(noDepositor, universe, secondQuestionId)
			assert.equal(await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getForkTime', args: [universe] }), forkAt)
			await mockWindow.setTime(forkAt + DAY)
			const delayedTotals = await carryTotals()
			const delayedFinality = await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: game, functionName: 'getFinalQuestionResolution' })
			const poolOutcome = await client.readContract({ abi: statoblast_questions_QuestionForker_QuestionForker.abi, address: getInfraContractAddresses().questionForker, functionName: 'getQuestionOutcome', args: [pool.questionLedger] })
			assert.equal(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: parentGame, functionName: 'getDepositCount', args: [QuestionOutcome.No] }), 1n, 'the claimed deposit stays in the parent game')

			if (finalizedBeforeFork) {
				assert.equal(delayedFinality, BigInt(QuestionOutcome.Yes), 'a dispute finalized before the fork stays settled')
				assert.equal(poolOutcome, BigInt(QuestionOutcome.Yes))
				assert.equal(delayedTotals[QuestionOutcome.No], 0n, 'genuinely losing inherited principal must retire')
				assert.equal(delayedTotals[QuestionOutcome.Yes], 100n * ATTO_REP_PER_REP)
				await assert.rejects(noDepositor.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: pool.questionLedger, functionName: 'withdrawForkedEscalationDeposits', args: [QuestionOutcome.No, [claim]] }), /Not winning outcome/)
				const winningClaim = { originGame: parentGame, depositIndex: 0n }
				const token = await getRepToken(client, pool.questionLedger)
				const balanceBefore = await getERC20Balance(client, token, client.account.address)
				await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: pool.questionLedger, functionName: 'withdrawForkedEscalationDeposits', args: [QuestionOutcome.Yes, [winningClaim]] }))
				assert.ok((await getERC20Balance(client, token, client.account.address)) > balanceBefore, 'genuinely finalized winning claims remain payable after the fork')
				assert.equal((await carryTotals())[QuestionOutcome.Yes], 0n)
				return
			}

			const nextPool = await activateChild(pool.questionLedger, universe)
			const nextGame = await getQuestionLedgersEscalationGame(client, nextPool.questionLedger)
			const nextRep = await getRepToken(client, nextPool.questionLedger)
			const reporter = await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool.securityPool, functionName: 'reporters' })
			const migratedBacking = await client.readContract({ abi: reporterArtifact.abi, address: reporter, functionName: 'balanceOfGame', args: [nextGame] })
			const inheritedNo = await getEscalationGameOutcomeState(client, nextGame, QuestionOutcome.No)
			assert.equal(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: nextGame, functionName: 'sourceGame' }), game, 'the next continuation must carry from the interrupted game')
			await resumePool(nextPool.questionLedger)
			// The branch's inherited time reads as the second before its activation, where the continuation resumes.
			const controller = await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool.securityPool, functionName: 'forkController' })
			const [inheritedTime] = await client.readContract({ abi: coordinatorArtifact.abi, address: controller, functionName: 'clocks', args: [getChildUniverseId(universe, QuestionOutcome.Yes)] })
			const resumedAt = await toGameNativeTime(client, nextGame, BigInt(inheritedTime))
			const responseEnd = await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: nextGame, functionName: 'getEscalationGameEndDate' })
			assert.equal(responseEnd, resumedAt + deadline - forkAt, 'the continuation preserves only its remaining curve time')
			const alreadyFinal = (await mockWindow.getTime()) > responseEnd
			assert.equal(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: nextGame, functionName: 'getFinalQuestionResolution' }), BigInt(alreadyFinal ? QuestionOutcome.Yes : QuestionOutcome.None))

			const assertPreservedCarry = () => {
				assert.equal(delayedFinality, BigInt(QuestionOutcome.None))
				assert.equal(poolOutcome, BigInt(QuestionOutcome.None))
				assert.deepStrictEqual(delayedTotals, beforeFork, 'every unresolved outcome must survive delayed carry export')
				assert.equal(inheritedNo.inheritedUnresolvedTotalAttoRep, alreadyFinal ? 0n : 80n * ATTO_REP_PER_REP, 'only genuine child finality may retire losing inherited principal')
				assert.equal(inheritedNo.balanceAttoRep, 80n * ATTO_REP_PER_REP, 'final stake balances remain available for payout calculations')
				assert.equal(migratedBacking, 180n * ATTO_REP_PER_REP, 'both inherited outcomes must remain backed')
			}
			if (offset >= -1n) {
				assert.equal(alreadyFinal, true)
				await assert.rejects(noDepositor.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: nextPool.questionLedger, functionName: 'withdrawForkedEscalationDeposits', args: [QuestionOutcome.No, [claim]] }), /Not winning outcome/)
				assertPreservedCarry()
				return
			}

			// Fund a new 30 REP deposit without touching game backing or the inherited 80 REP claim.
			await addRepToMigrationBalance(noDepositor, universe, 60n * ATTO_REP_PER_REP)
			await splitMigrationRep(noDepositor, universe, 60n * ATTO_REP_PER_REP, [QuestionOutcome.Yes])
			await approveToken(noDepositor, nextRep, nextPool.questionLedger)
			await depositToEscalationGame(noDepositor, nextPool.questionLedger, QuestionOutcome.No, 30n * ATTO_REP_PER_REP)
			assert.equal((await getEscalationGameOutcomeState(client, nextGame, QuestionOutcome.No)).balanceAttoRep, 110n * ATTO_REP_PER_REP)
			const finalDeadline = await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: nextGame, functionName: 'getEscalationGameEndDate' })
			await mockWindow.setTime(finalDeadline + 1n)
			assert.equal(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: nextGame, functionName: 'getFinalQuestionResolution' }), BigInt(QuestionOutcome.No))
			const nextCarryTotals = () => client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: nextGame, functionName: 'getCarryTotalsAttoRep' })
			assert.equal((await nextCarryTotals())[QuestionOutcome.Yes], 0n, 'the new genuine finality must retire the losing YES principal')
			const walletBefore = await getERC20Balance(client, nextRep, noDepositor.account.address)
			await writeContractAndWait(noDepositor, () => noDepositor.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: nextPool.questionLedger, functionName: 'withdrawForkedEscalationDeposits', args: [QuestionOutcome.No, [claim]] }))
			assert.ok((await getERC20Balance(client, nextRep, noDepositor.account.address)) - walletBefore > 80n * ATTO_REP_PER_REP, 'the original carried NO claim must pay principal plus its winning reward')
			await assert.rejects(noDepositor.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: nextPool.questionLedger, functionName: 'withdrawForkedEscalationDeposits', args: [QuestionOutcome.No, [claim]] }), /Deposit settled/)
			assert.equal((await nextCarryTotals())[QuestionOutcome.No], 30n * ATTO_REP_PER_REP, 'settling inherited principal must leave the new deposit intact')
			// Keep these checks after settlement so the pre-fix implementation reproduces Carried REP low.
			assertPreservedCarry()
		})
	}
})
