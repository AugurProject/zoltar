import { describe, expect, test } from 'bun:test'
import { statoblast_QuestionLedger_QuestionLedger as poolArtifact, statoblast_EscalationGame_EscalationGame as gameArtifact } from '../types/contractArtifact'
import { writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { approveToken } from '../testSupport/simulator/utils/utilities'
import { getRepTokenAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { createE2E, NO, YES } from './auditE2EHarness'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

/** A reply that a front-run leaves trailing still lands: it raises the median, so the game runs longer. */
describe('escalation deposit trailing support', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)
	for (const throughPool of [true, false]) {
		for (const frontRun of [true, false]) {
			test(`#1328 ${throughPool ? 'pool' : 'game'} reply ${frontRun ? 'left trailing by a front-run still raises the median and the curve deadline' : 'that flips the leader raises the median and the curve deadline'}`, async () => {
				const honest = e2e.account(2)
				const attacker = e2e.account(3)
				const pool = fixture.poolFor(fixture.base.questionId).questionLedger
				await fixture.prepare()
				await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
				await e2e.deposit(honest, pool, YES, 1_000n * unit)
				await e2e.deposit(attacker, pool, NO, 900n * unit)
				const gameAddress = await e2e.gameOf(pool)
				const game = e2e.game(gameAddress)
				const read = <const Name extends 'getEscalationGameEndDate' | 'getOutcomeBalancesAttoRep'>(functionName: Name) => fixture.owner().readContract({ ...game, functionName })
				await fixture.base.mockWindow.setTime((await read('getEscalationGameEndDate')) - 2n)
				// The flip raises the median to Yes's stake, which moves the curve deadline later.
				await e2e.deposit(attacker, pool, NO, 200n * unit)
				const end = await read('getEscalationGameEndDate')
				await approveToken(honest, getRepTokenAddress(fixture.base.genesisUniverse), throughPool ? pool : gameAddress)
				await fixture.base.mockWindow.setTime(end - 61n)
				const balances = await read('getOutcomeBalancesAttoRep')
				const target = balances[NO] + 10n * unit
				const amount = target - balances[YES]
				if (frontRun) await e2e.deposit(attacker, pool, NO, target + 1n - balances[NO])
				const reply = throughPool
					? () => writeContractAndWait(honest, () => honest.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [YES, amount] }))
					: () => writeContractAndWait(honest, () => honest.writeContract({ abi: gameArtifact.abi, address: gameAddress, functionName: 'depositRepOnOutcome', args: [YES, amount] }))
				await reply()
				const after = await read('getOutcomeBalancesAttoRep')
				expect(after[YES]).toBe(target)
				// A front-run keeps No ahead, but Yes's stake is still the new median.
				expect(after[NO] > after[YES]).toBe(frontRun)
				// The deadline is the later curve crossing of the raised median, not a fresh period.
				expect(await read('getEscalationGameEndDate')).toBeGreaterThan(end)
			})
		}
	}
})
