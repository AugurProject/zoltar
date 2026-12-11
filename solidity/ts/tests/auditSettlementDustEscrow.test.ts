import { describe, expect, test } from 'bun:test'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import {
	statoblast_escalation_EscalationGame_EscalationGame as gameArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
} from '../types/contractArtifact'
import { QuestionOutcome } from '../testSupport/simulator/types/types'
import { writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { approveToken } from '../testSupport/simulator/utils/utilities'
import { createQuestion } from '../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'
import { forkCoordinatorOf } from '../testSupport/securityPoolModules'

// #1827: finality carries its rounding dust into fee escrow. The public finality entry point must
// leave no uncollected escrow, because the fork authority's seal reverts on any it finds.
describe('#1827 finality dust escrow through the public security pool paths', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 1_000n })

	test('public finalizeQuestion collects its dust and a later fork still seals', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const securityPool = { abi: securityPoolArtifact.abi, address: fixture.securityPool }
		// A second live claim keeps the finality partial, so the reserved claim rounds and drops dust.
		await fixture.mint(10n * unit)
		await fixture.mint(3n * unit + 7n, fixture.secondQuestionId)
		// Report the base question once its calendar ends; the escalation game's end date is its finality deadline.
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		const pool = { abi: poolArtifact.abi, address: fixture.poolFor(fixture.base.questionId).questionLedger }
		await approveToken(fixture.other(), getRepTokenAddress(fixture.base.genesisUniverse), pool.address)
		await writeContractAndWait(fixture.other(), () => fixture.other().writeContract({ ...pool, functionName: 'depositWalletRepToEscalationGame', args: [QuestionOutcome.Yes, 100n * unit] }))
		const game = await owner.readContract({ ...pool, functionName: 'escalationGame' })
		await fixture.base.mockWindow.setTime((await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getEscalationGameEndDate' })) + 60n)
		await fixture.refreshPrice()

		const settlement = await owner.readContract({ ...securityPool, functionName: 'settlement' })
		const coordinator = await forkCoordinatorOf(owner, securityPool.address)
		const ledger = await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'ledger' })
		const bookId = await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'bookIds', args: [fixture.base.genesisUniverse] })
		const book = { abi: bookArtifact.abi, address: ledger }
		await writeContractAndWait(fixture.other(), () => fixture.other().writeContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'finalizeQuestion', args: [fixture.base.genesisUniverse, fixture.base.questionId] }))
		const [, frozenBookId] = await owner.readContract({ ...book, functionName: 'question', args: [bookId, fixture.base.questionId] })
		expect(frozenBookId).not.toBe(0n)
		const [, , feeCash] = await owner.readContract({ ...book, functionName: 'totals', args: [bookId] })
		expect(feeCash).toBe(0n)
		expect(await owner.readContract({ ...book, functionName: 'isCashFunded', args: [bookId] })).toBe(true)

		// Fork the universe; the coordinator freezes capital and then seals settlement in one transaction.
		await fixture.base.mockWindow.advanceTime(60n)
		const question = { ...fixture.base.questionData, title: 'Dust escrow fork', endTime: (await owner.getBlock()).timestamp - 1n }
		await createQuestion(owner, question, fixture.base.outcomes)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), getZoltarAddress())
		await forkUniverse(owner, fixture.base.genesisUniverse, getQuestionId(question, fixture.base.outcomes))
		// Sealing reverts with 'Uncollected settlement fees' if any dust escrow remained.
		await writeContractAndWait(owner, () => owner.writeContract({ ...coordinator, functionName: 'freeze', args: [fixture.base.genesisUniverse] }))
		expect(await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'frozen' })).toBe(true)
		const [, , sealedFeeCash, , isSealed] = await owner.readContract({ ...book, functionName: 'totals', args: [bookId] })
		expect(isSealed).toBe(true)
		expect(sealedFeeCash).toBe(0n)
	})
})
