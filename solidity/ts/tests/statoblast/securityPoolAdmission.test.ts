import { describe, expect, test } from 'bun:test'
import { encodeDeployData, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { buildSecurityPoolAddQuestionRequest } from '@zoltar/statoblast-shared/statoblast/securityPool'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_questions_QuestionForker_QuestionForker as nativeForkArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as ledgerArtifact,
	statoblast_securityPool_admission_SecurityPoolFixedAdmissionPolicy_SecurityPoolFixedAdmissionPolicy as fixedArtifact,
	statoblast_securityPool_admission_SecurityPoolHorizonAdmissionPolicy_SecurityPoolHorizonAdmissionPolicy as horizonArtifact,
	test_statoblast_QuestionAdmissionPolicyHarness_QuestionAdmissionPolicyHarness as policyArtifact,
} from '../../types/contractArtifact'
import { deployContract } from '../../testSupport/deployContract'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { redeemCompleteSet } from '../../testSupport/simulator/utils/contracts/questionLedger'
import { balanceOfShares } from '../../testSupport/simulator/utils/contracts/statoblast'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { forkUniverse, getRepTokenAddress, getUniverseData, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { initiateQuestionLedgerFork } from '../../testSupport/simulator/utils/contracts/questionForker'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

describe('Statoblast: pluggable question admission', () => {
	const fixture = useSecurityPoolFixture()
	const deployFixed = (questions: bigint[], universe = fixture.base.genesisUniverse) => deployContract(fixture.owner(), encodeDeployData({ abi: fixedArtifact.abi, bytecode: `0x${fixedArtifact.evm.bytecode.object}`, args: [universe, questions] }))

	const deployHorizon = (horizon: bigint, registry = getInfraContractAddresses().zoltarQuestionData) => deployContract(fixture.owner(), encodeDeployData({ abi: horizonArtifact.abi, bytecode: `0x${horizonArtifact.evm.bytecode.object}`, args: [registry, horizon] }))

	test('horizon configuration rejects missing registries and zero or oversized windows', async () => {
		await expect(deployHorizon(0n)).rejects.toThrow('Invalid question horizon')
		await expect(deployHorizon(1n << 48n)).rejects.toThrow('Invalid question horizon')
		await expect(deployHorizon(DAY, zeroAddress)).rejects.toThrow('Question registry has no code')
		await expect(deployHorizon((1n << 48n) - 1n)).resolves.toBeDefined()
	})

	test('horizon applies only at first registration, includes its boundary, and keeps closed registered questions admitted', async () => {
		const owner = fixture.owner()
		const policy = await deployHorizon(DAY)
		const securityPool = await fixture.deploySecurityPool(policy)
		const question = fixture.base.questionId
		const origin = fixture.base.genesisUniverse
		const allowed = (id = question, universe = origin) => owner.readContract({ abi: horizonArtifact.abi, address: policy, functionName: 'isQuestionAllowed', args: [securityPool, universe, id] })
		const end = fixture.base.questionData.endTime
		await fixture.base.mockWindow.setTime(end - DAY - 100n)
		await expect(fixture.register(question, securityPool)).rejects.toThrow('Question rejected by admission policy')
		await fixture.base.mockWindow.setTime(end - DAY - 1n)
		expect(await allowed()).toBe(false)
		await fixture.base.mockWindow.setTime(end - DAY)
		expect(await allowed()).toBe(true)
		expect(await allowed(question, origin + 1n)).toBe(false)
		expect(await allowed(0n)).toBe(false)
		await fixture.register(question, securityPool)
		await fixture.base.mockWindow.setTime(end + 1n)
		expect(await allowed()).toBe(true)
		await fixture.register(question, securityPool)
		const otherPool = await fixture.deploySecurityPool(policy)
		expect(await owner.readContract({ abi: horizonArtifact.abi, address: policy, functionName: 'isQuestionAllowed', args: [otherPool, origin, question] })).toBe(false)
		await approveToken(owner, getRepTokenAddress(origin), getZoltarAddress())
		await forkUniverse(owner, origin, question)
		expect(await allowed()).toBe(true)
	})

	test('fixed admission has no implicit core time window', async () => {
		const policy = await deployFixed([fixture.secondQuestionId])
		const securityPool = await fixture.deploySecurityPool(policy)
		await fixture.register(fixture.secondQuestionId, securityPool)
		expect(await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'questionCount' })).toBe(1n)
	})

	test('the interface’s maximum list of 700 full-width question IDs fits the transaction gas cap (#1354)', async () => {
		const owner = fixture.owner()
		const questions = Array.from({ length: 700 }, (_, index) => (1n << 256n) - 700n + BigInt(index))
		const transactionGasLimit = 16_777_216n
		const data = encodeDeployData({ abi: fixedArtifact.abi, bytecode: `0x${fixedArtifact.evm.bytecode.object}`, args: [fixture.base.genesisUniverse, questions] })
		const hash = await writeContractAndWait(owner, () => owner.sendTransaction({ data, gas: transactionGasLimit }))
		const receipt = await owner.waitForTransactionReceipt({ hash })
		if (receipt.contractAddress === undefined) throw new Error('Missing fixed admission policy')
		expect(receipt.gasUsed).toBeLessThan(transactionGasLimit)
		expect(await owner.readContract({ abi: fixedArtifact.abi, address: receipt.contractAddress, functionName: 'questionCount' })).toBe(700n)
		for (let start = 0; start < questions.length; start += 64) {
			expect(await owner.readContract({ abi: fixedArtifact.abi, address: receipt.contractAddress, functionName: 'getQuestions', args: [BigInt(start), 64n] })).toEqual(questions.slice(start, start + 64))
		}
	})

	test('fixed membership supports zero and maximum-width question IDs', async () => {
		const questions = [0n, (1n << 256n) - 1n]
		const policy = await deployFixed(questions)
		for (const question of questions) expect(await fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'isQuestionAllowed', args: [fixture.securityPool, fixture.base.genesisUniverse, question] })).toBe(true)
		expect(await fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'getQuestions', args: [0n, 2n] })).toEqual(questions)
	})

	test('fixed membership permits lazy registration and rejects other questions or universes', async () => {
		const policy = await deployFixed([fixture.base.questionId])
		const securityPool = await fixture.deploySecurityPool(policy)
		const sender = fixture.other()
		const register = (questionId: bigint, namespace = securityPool) => writeContractAndWait(sender, () => sender.sendTransaction(buildSecurityPoolAddQuestionRequest({ caller: sender.account.address, securityPool: namespace, questionId })))
		await register(fixture.base.questionId)
		await register(fixture.base.questionId)
		expect(await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'questionCount' })).toBe(1n)
		expect(await fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'getQuestions', args: [0n, 64n] })).toEqual([fixture.base.questionId])
		await expect(register(fixture.secondQuestionId)).rejects.toThrow('Question rejected by admission policy')
		await expect(fixture.mint(unit, fixture.secondQuestionId, { namespace: securityPool })).rejects.toThrow('Question rejected by admission policy')
		const wrongUniverse = await deployFixed([fixture.base.questionId], fixture.base.genesisUniverse + 1n)
		await expect(register(fixture.base.questionId, await fixture.deploySecurityPool(wrongUniverse))).rejects.toThrow('Question rejected by admission policy')
	})

	test('fixed membership cannot hide alternate entries and rejects invalid lists or pages', async () => {
		const questions = [fixture.base.questionId, fixture.secondQuestionId].toSorted((a, b) => (a < b ? -1 : 1))
		const policy = await deployFixed(questions)
		for (const question of questions) expect(await fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'isQuestionAllowed', args: [fixture.securityPool, fixture.base.genesisUniverse, question] })).toBe(true)
		expect(await fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'isQuestionAllowed', args: [fixture.securityPool, fixture.base.genesisUniverse, 0n] })).toBe(false)
		await expect(deployFixed(questions.toReversed())).rejects.toThrow('Choose increasing unique questions')
		await expect(deployFixed([])).rejects.toThrow('Question list empty')
		await expect(deployFixed([fixture.base.questionId, fixture.base.questionId])).rejects.toThrow('Choose increasing unique questions')
		await expect(fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'getQuestions', args: [3n, 1n] })).rejects.toThrow('Invalid page')
		for (const { start, count } of [
			{ start: 0n, count: 0n },
			{ start: 2n, count: 1n },
		])
			expect(await fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'getQuestions', args: [start, count] })).toEqual([])
		await expect(fixture.owner().readContract({ abi: fixedArtifact.abi, address: policy, functionName: 'getQuestions', args: [0n, 65n] })).rejects.toThrow('Invalid page')
		await expect(fixture.deploySecurityPool(zeroAddress)).rejects.toThrow()
	})

	test('a revoked or reverting custom policy prevents purchases but cannot block redemption or principal exit', async () => {
		const policy = await deployContract(fixture.owner(), encodeDeployData({ abi: policyArtifact.abi, bytecode: `0x${policyArtifact.evm.bytecode.object}` }))
		const securityPool = await fixture.deploySecurityPool(policy)
		await fixture.register(fixture.base.questionId, securityPool)
		await fixture.deposit(1_000n * unit, fixture.owner(), securityPool)
		await fixture.refreshPrice(fixture.base.questionId, unit, securityPool)
		await fixture.authorize(100n * unit, fixture.owner(), securityPool)
		await fixture.mint(10n * unit, fixture.base.questionId, { namespace: securityPool })
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: policyArtifact.abi, address: policy, functionName: 'setState', args: [false, false] }))
		expect(await fixture.owner().readContract({ abi: ledgerArtifact.abi, address: fixture.poolFor(fixture.base.questionId, fixture.base.genesisUniverse, zeroAddress, securityPool).questionLedger, functionName: 'additionalMintCapacityAttoEth' })).toBe(0n)
		await expect(fixture.mint(unit, fixture.base.questionId, { namespace: securityPool })).rejects.toThrow('Question rejected by admission policy')
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: policyArtifact.abi, address: policy, functionName: 'setState', args: [false, true] }))
		await expect(fixture.mint(unit, fixture.base.questionId, { namespace: securityPool })).rejects.toThrow('Admission unavailable')
		const pool = fixture.poolFor(fixture.base.questionId, fixture.base.genesisUniverse, zeroAddress, securityPool)
		const shares = await balanceOfShares(fixture.owner(), pool.shareToken, fixture.base.genesisUniverse, fixture.other().account.address)
		await redeemCompleteSet(fixture.other(), pool.questionLedger, shares[0])
		const capital = await fixture.capitalFor(securityPool)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'setCommitment', args: [0n] }))
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'withdrawPrincipal', args: [1_000n * unit, fixture.owner().account.address] }))
	})

	test('revoking admission also blocks new purchases of an already prepared descendant question', async () => {
		const owner = fixture.owner()
		const universe = fixture.base.genesisUniverse
		const policy = await deployContract(owner, encodeDeployData({ abi: policyArtifact.abi, bytecode: `0x${policyArtifact.evm.bytecode.object}` }))
		const securityPool = await fixture.deploySecurityPool(policy)
		await fixture.register(fixture.secondQuestionId, securityPool)
		const parent = fixture.poolFor(fixture.secondQuestionId, universe, zeroAddress, securityPool).questionLedger
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await approveToken(owner, getRepTokenAddress(universe), getZoltarAddress())
		await forkUniverse(owner, universe, fixture.base.questionId)
		await initiateQuestionLedgerFork(owner, parent)
		const forkTime = (await getUniverseData(owner, universe)).forkTime
		await fixture.base.mockWindow.setTime(forkTime + 63n * DAY)
		const coordinator = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'forkController' })
		const child = getChildUniverseId(universe, QuestionOutcome.No)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkArtifact.abi, address: coordinator, functionName: 'startBranch', args: [universe, BigInt(QuestionOutcome.No)] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkArtifact.abi, address: coordinator, functionName: 'finalizeBranch', args: [child] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: nativeForkArtifact.abi, address: getInfraContractAddresses().questionForker, functionName: 'materialize', args: [parent, child, false] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: policyArtifact.abi, address: policy, functionName: 'setState', args: [false, false] }))
		const descendant = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'getQuestionLedger', args: [fixture.secondQuestionId, child] })
		expect(await owner.readContract({ abi: ledgerArtifact.abi, address: descendant, functionName: 'additionalMintCapacityAttoEth' })).toBe(0n)
		await expect(owner.writeContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'createCompleteSet', args: [child, fixture.secondQuestionId, unit, owner.account.address, 0n, 2n * unit - unit], value: 0n })).rejects.toThrow('Question rejected by admission policy')
	})
})
