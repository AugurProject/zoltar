import { describe, expect, test } from 'bun:test'
import { statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact } from '../types/contractArtifact'
import { writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { approveToken } from '../testSupport/simulator/utils/utilities'
import { getRepTokenAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { createE2E, NO, YES } from './auditE2EHarness'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// The game, the reporter ledger and settlement hold one finality deadline: the game schedules its own deadline
// verbatim. A deposit is accepted only while the curve has not passed the median, so even a deposit in the last
// open second never schedules an elapsed deadline the reporter ledger would have to move.
describe('audit: escalation deposits schedule the game deadline verbatim', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	test('a deposit in the last open second keeps game, reporter and settlement deadlines equal', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const q = base.questionId
		const source = fixture.poolFor(q).questionLedger
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.deposit(e2e.account(2), source, YES, 20n * unit)
		await e2e.deposit(e2e.account(3), source, NO, 10n * unit)
		const game = e2e.game(await e2e.gameOf(source))
		const deadlines = async () => {
			const [reporter] = await e2e.ledgerQuestion(U0, q)
			const [settlement] = await e2e.bookQuestion(U0, q)
			return { game: await owner.readContract({ ...game, functionName: 'finalAfter' }), reporter: BigInt(reporter.finalAfter), settlement: BigInt(settlement.finalAfter) }
		}
		const before = await deadlines()
		expect(before.reporter).toBe(before.game)
		expect(before.settlement).toBe(before.game)
		const late = e2e.account(4)
		await approveToken(late, getRepTokenAddress(U0), source)
		// The origin universe's security pool time is native time. Setting the time mines a block, so the deposit's
		// block lands one second later: on the deadline itself.
		await base.mockWindow.setTime(before.game - 1n)
		expect(await owner.readContract({ ...game, functionName: 'getQuestionResolution' })).toBe(3n)
		await writeContractAndWait(late, () => late.writeContract({ abi: poolArtifact.abi, address: source, functionName: 'depositWalletRepToEscalationGame', args: [NO, 5n * unit] }))
		expect((await owner.getBlock()).timestamp).toBe(before.game)
		const after = await deadlines()
		expect(after.game).toBeGreaterThanOrEqual(before.game)
		expect(after.reporter).toBe(after.game)
		expect(after.settlement).toBe(after.game)
	})
})
