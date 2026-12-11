import { describe, expect, test } from 'bun:test'
import { zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact, statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact } from '../../types/contractArtifact'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { BRANCH_GAS, createE2E, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

// Collateral recovery in a forked universe needs the question's ledger there, not an operational one:
// `prepare` deploys it forked, never activating it or deploying an escalation continuation.
describe('QuestionForker.prepare', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	test('deploys a forked universe question ledger without activating it, and refuses a live universe', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const U0 = base.genesisUniverse
		const forkThreshold = await owner.readContract({ ...e2e.zoltar(), functionName: 'getForkThresholdAttoRep', args: [U0] })
		await e2e.forkOn(e2e.account(6), U0, await e2e.unrelatedQuestion('forked question prepare: parent fork'))
		await e2e.choose(owner, U0, YES)
		await e2e.finalizeBranch(U0, YES)
		const A = getChildUniverseId(U0, YES)
		const source = fixture.poolFor(base.questionId).questionLedger
		const forker = e2e.forker()
		const factory = { abi: factoryArtifact.abi, address: getInfraContractAddresses().securityPoolFactory }
		const registered = () => owner.readContract({ ...factory, functionName: 'getQuestionLedger', args: [fixture.securityPool, base.questionId, A] })

		// A is live: a question there activates through `materialize`, never stays merely prepared.
		await expect(owner.simulateContract({ ...forker, functionName: 'prepare', args: [source, A] })).rejects.toThrow('Only a forked universe prepares without activation')

		const migrator = e2e.account(5)
		await e2e.migrateWalletRep(migrator, U0, forkThreshold, [YES])
		await e2e.forkOn(migrator, A, await e2e.unrelatedQuestion('forked question prepare: child fork'))
		expect(await registered()).toBe(zeroAddress)

		await writeContractAndWait(owner, () => owner.writeContract({ ...forker, functionName: 'prepare', args: [source, A], gas: BRANCH_GAS }))
		const child = await registered()
		expect(child).not.toBe(zeroAddress)
		const ledger = { abi: poolArtifact.abi, address: child }
		// Forked and inactive: no continuation game, not operational, and a repeat is a no-op.
		expect(await owner.readContract({ ...ledger, functionName: 'systemState' })).toBe(1n)
		expect(await owner.readContract({ ...ledger, functionName: 'escalationGame' })).toBe(zeroAddress)
		await writeContractAndWait(owner, () => owner.writeContract({ ...forker, functionName: 'prepare', args: [source, A], gas: BRANCH_GAS }))
		expect(await registered()).toBe(child)
		expect(await owner.readContract({ ...ledger, functionName: 'systemState' })).toBe(1n)
	})
})
