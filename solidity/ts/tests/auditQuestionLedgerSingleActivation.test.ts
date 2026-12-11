import { describe, expect, test } from 'bun:test'
import { statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact, statoblast_questions_QuestionForker_QuestionForker as forkerArtifact } from '../types/contractArtifact'
import { createWriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../testSupport/simulator/utils/contracts/deployStatoblast'
import { createE2E } from './auditE2EHarness'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// The forker activates only a prepared child ledger, once. A ledger that has been operational, such as an origin
// ledger or a child the forker already activated, must never be made operational again, in particular after its
// universe forked: activating it would reopen trading and reporting in a universe whose claims are sealed.
describe('audit: a question ledger is activated at most once and never reopened after a fork', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	test('the forker cannot reactivate an origin ledger, live or forked', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const forkerAddress = getInfraContractAddresses().questionForker
		const origin = fixture.poolFor(fixture.secondQuestionId).questionLedger
		await fixture.prepare()
		await fixture.mint(10n * unit, fixture.secondQuestionId)
		const ledger = { abi: poolArtifact.abi, address: origin }
		await base.mockWindow.impersonateAccount(forkerAddress)
		await base.mockWindow.setBalance(forkerAddress, unit)
		const asForker = createWriteClient(base.mockWindow, BigInt(forkerAddress))

		// An operational origin ledger was never prepared, so it cannot be activated.
		await expect(asForker.simulateContract({ ...ledger, functionName: 'activate' })).rejects.toThrow('Ledger already activated')

		// The universe forks on an unrelated question and the open question's ledger enters fork mode.
		await e2e.forkOn(owner, U0, await e2e.unrelatedQuestion('Single activation fork'))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkerArtifact.abi, address: forkerAddress, functionName: 'initiateQuestionLedgerFork', args: [origin] }))
		expect(await owner.readContract({ ...ledger, functionName: 'systemState' })).toBe(1n)
		await expect(asForker.simulateContract({ ...ledger, functionName: 'activate' })).rejects.toThrow('Ledger already activated')
		// Naming the forked origin ledger's own universe leaves it forked.
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkerArtifact.abi, address: forkerAddress, functionName: 'materialize', args: [origin, U0, false], gas: 16_777_216n }))
		expect(await owner.readContract({ ...ledger, functionName: 'systemState' })).toBe(1n)
	})
})
