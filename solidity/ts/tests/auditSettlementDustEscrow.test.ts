import { describe, expect, test } from 'bun:test'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import {
	statoblast_EscalationGame_EscalationGame as gameArtifact,
	statoblast_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
} from '../types/contractArtifact'
import { QuestionOutcome } from '../testSupport/simulator/types/types'
import { createWriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { approveToken } from '../testSupport/simulator/utils/utilities'
import { createQuestion } from '../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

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
		const ledger = await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'ledger' })
		const bookId = await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'bookIds', args: [fixture.base.genesisUniverse] })
		const book = { abi: bookArtifact.abi, address: ledger }
		await writeContractAndWait(fixture.other(), () => fixture.other().writeContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'finalizeQuestion', args: [fixture.base.genesisUniverse, fixture.base.questionId] }))
		const [, frozenBookId] = await owner.readContract({ ...book, functionName: 'question', args: [bookId, fixture.base.questionId] })
		expect(frozenBookId).not.toBe(0n)
		const [, , feeCash] = await owner.readContract({ ...book, functionName: 'totals', args: [bookId] })
		expect(feeCash).toBe(0n)
		expect(await owner.readContract({ ...book, functionName: 'isCashFunded', args: [bookId] })).toBe(true)

		// Fork the universe and reproduce the coordinator's freeze-then-seal ordering.
		await fixture.base.mockWindow.advanceTime(60n)
		const question = { ...fixture.base.questionData, title: 'Dust escrow fork', endTime: (await owner.getBlock()).timestamp - 1n }
		await createQuestion(owner, question, fixture.base.outcomes)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), getZoltarAddress())
		await forkUniverse(owner, fixture.base.genesisUniverse, getQuestionId(question, fixture.base.outcomes))
		const coordinator = await owner.readContract({ ...securityPool, functionName: 'forkController' })
		await fixture.base.mockWindow.impersonateAccount(coordinator)
		await fixture.base.mockWindow.setBalance(coordinator, unit)
		const authority = createWriteClient(fixture.base.mockWindow, BigInt(coordinator))
		await writeContractAndWait(authority, () => authority.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'freeze' }))
		const time = await owner.readContract({ ...securityPool, functionName: 'forkSecurityPoolTime', args: [fixture.base.genesisUniverse] })
		// Sealing reverts with 'Uncollected settlement fees' if any dust escrow remained.
		const { result } = await authority.simulateContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'sealUniverse', args: [fixture.base.genesisUniverse, time] })
		expect(result).toHaveLength(3)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkArtifact.abi, address: coordinator, functionName: 'freeze', args: [fixture.base.genesisUniverse] }))
		const [, , , , isSealed] = await owner.readContract({ ...book, functionName: 'totals', args: [bookId] })
		expect(isSealed).toBe(true)
	})
})
