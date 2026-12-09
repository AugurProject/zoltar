import { expect, test } from 'bun:test'
import { decodeFunctionData, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { securityPoolFactoryAbi, questionForkerAbi } from '@zoltar/bot-shared/contracts/abi'
import { forkDefinition } from '../../src/operations/statoblast/forks.ts'
import { assertWorkflowPrerequisiteLimit } from '../../src/operations/timing.ts'
import type { PlanningOptions } from '../../src/operations/types.ts'
import { address, snapshotFixture } from './fixture.ts'

const options: PlanningOptions = {
	allowHighRisk: true,
	allowIrreversibleOperations: true,
	immutableTopologyCapacity: { maxPools: 10, maxQuestions: 10, maxUniverses: 10, maximumAggregateItems: 100 },
	maximumBlockIntervalSeconds: 15,
	maxEthSpendAttoEth: (10n ** 18n).toString(),
	maxRepSpendAttoRep: (10n ** 18n).toString(),
	minimumEthReserveAttoEth: 0n.toString(),
	minimumRepReserveAttoRep: 0n.toString(),
	seed: 1,
}
function forkFixture() {
	const snapshot = snapshotFixture()
	const pool = snapshot.pools[0]
	const universe = snapshot.universes[0]
	const question = snapshot.questions[0]
	if (pool === undefined || universe === undefined || question === undefined) throw new Error('Missing fork fixture')
	pool.systemState = 1
	universe.forkTime = '1999999000'
	universe.forkQuestionId = question.id
	pool.childPoolPreparations['0'] = { securityPool: address(90), branchReady: true, sourcePool: pool.address, sourceGame: zeroAddress, childUniverseId: '88', childPool: zeroAddress, game: zeroAddress, historyReady: false }
	return { snapshot, pool }
}

test('shared child creation prepares its native namespace only after the shared branch is ready', () => {
	const { snapshot } = forkFixture()
	const plan = forkDefinition('create-child')
		.buildLifecyclePlans?.(snapshot, options)
		.find(plan => plan.metadata?.['outcome'] === '0')
	expect(plan?.steps.map(step => decodeFunctionData({ abi: [...securityPoolFactoryAbi, ...questionForkerAbi], data: step.data }).functionName)).toEqual(['materialize'])
	if (plan === undefined) throw new Error('Missing shared child creation plan')
	expect(assertWorkflowPrerequisiteLimit(plan)).toBe(0)
	expect(plan.steps[0]?.evidence).toMatchObject([{ functionName: 'getQuestionLedger', args: [snapshot.pools[0]?.questionId, '88'], relation: 'greater-than', expected: '0' }])
})

test('shared child work waits for branch activation and remains available after the standalone migration cutoff', () => {
	const { snapshot, pool } = forkFixture()
	const preparation = pool.childPoolPreparations['0']
	if (preparation === undefined) throw new Error('Missing preparation')
	snapshot.anchor.timestamp = (1999999000n + 70n * 86400n).toString()
	preparation.branchReady = false
	const plans = () =>
		forkDefinition('create-child')
			.buildLifecyclePlans?.(snapshot, options)
			.filter(plan => plan.metadata?.['outcome'] === '0')
	expect(plans()).toEqual([])
	preparation.branchReady = true
	expect(plans()).toHaveLength(1)
	expect(plans()?.[0]?.deadlineTimestamp).toBeUndefined()
})
