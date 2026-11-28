import { describe, expect, test } from 'bun:test'
import { getAddress, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion } from '../../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { approveToken, getChildUniverseId, sortStringArrayByKeccak } from '../../testSupport/simulator/utils/utilities'
import { statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact, statoblast_QuestionForker_QuestionForker as forkerArtifact, statoblast_QuestionLedger_QuestionLedger as ledgerArtifact, statoblast_SecurityPool_SecurityPool as securityPoolArtifact } from '../../types/contractArtifact'
import { useSecurityPoolFixture } from './securityPoolFixture'

describe('Statoblast: security pool canonical question registration', () => {
	const fixture = useSecurityPoolFixture()

	test.each([0n, 1n])('rejects registration at question end plus %s seconds', async offset => {
		const question = { ...fixture.base.questionData, title: `Ended registration ${offset}` }
		await createQuestion(fixture.owner(), question, fixture.base.outcomes)
		await fixture.base.mockWindow.setTime(question.endTime + offset)
		await expect(fixture.register(getQuestionId(question, fixture.base.outcomes))).rejects.toThrow()
	})

	test.each([
		{ labels: ['Apple', 'Banana', 'Cherry'], error: 'Question must have two outcomes' },
		{ labels: ['Apple', 'Banana'], error: 'First outcome must be Yes' },
		{ labels: ['Yes', 'Apple'], error: 'Second outcome must be No' },
	])('rejects noncanonical labels $labels', async ({ labels, error }) => {
		const outcomes = sortStringArrayByKeccak(labels)
		const question = { ...fixture.base.questionData, title: `Noncanonical ${labels.join('/')}` }
		await createQuestion(fixture.owner(), question, outcomes)
		await expect(fixture.register(getQuestionId(question, outcomes))).rejects.toThrow(error)
	})

	test('rejects scalar questions and nonexistent question IDs', async () => {
		const scalar = { ...fixture.base.questionData, title: 'Scalar registration', numTicks: 100n, displayValueMax: 100n, answerUnit: 'dollars' }
		await createQuestion(fixture.owner(), scalar, [])
		await expect(fixture.register(getQuestionId(scalar, []))).rejects.toThrow('Question must have two outcomes')
		await expect(fixture.register(999999999999n)).rejects.toThrow('Question does not exist')
	})

	test('lists registered ledgers by range and prepares a forked parent child feed', async () => {
		const owner = fixture.owner()
		const ledger = fixture.poolFor(fixture.base.questionId).questionLedger
		const factory = { abi: factoryArtifact.abi, address: await owner.readContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'securityPoolFactory' }) }
		const count = await owner.readContract({ ...factory, functionName: 'questionLedgerDeploymentCount' })
		expect(count).toBeGreaterThanOrEqual(2n)
		const deployments = await owner.readContract({ ...factory, functionName: 'questionLedgerDeploymentsRange', args: [0n, count] })
		expect(deployments.length).toBe(Number(count))
		expect(deployments.map(deployment => getAddress(deployment.questionLedger))).toContain(getAddress(ledger))
		expect(await owner.readContract({ ...factory, functionName: 'getQuestionLedgerHasInheritedForkOutcome', args: [ledger] })).toBe(false)
		await expect(owner.simulateContract({ ...factory, functionName: 'prepareSecurityPoolChildPriceFeed', args: [ledger, 1n] })).rejects.toThrow('Parent not forked')

		const source = fixture.base.genesisUniverse
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await approveToken(owner, getRepTokenAddress(source), getZoltarAddress())
		await forkUniverse(owner, source, fixture.base.questionId)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkerArtifact.abi, address: getInfraContractAddresses().questionForker, functionName: 'initiateQuestionLedgerFork', args: [ledger] }))
		const child = getChildUniverseId(source, 1)
		// Anyone may prepare the child REP and its shared feed from the canonical forked parent.
		const other = fixture.other()
		const { result: feed } = await other.simulateContract({ ...factory, functionName: 'prepareSecurityPoolChildPriceFeed', args: [ledger, 1n] })
		await writeContractAndWait(other, () => other.writeContract({ ...factory, functionName: 'prepareSecurityPoolChildPriceFeed', args: [ledger, 1n] }))
		expect(getAddress(feed)).not.toBe(zeroAddress)
		expect(getAddress(await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [child] }))).toBe(getAddress(feed))
		const { result: again } = await other.simulateContract({ ...factory, functionName: 'prepareSecurityPoolChildPriceFeed', args: [ledger, 1n] })
		expect(getAddress(again)).toBe(getAddress(feed))
	})
})
