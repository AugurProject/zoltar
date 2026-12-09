import { capitalFixture } from '../support/security-pool-fixtures.ts'
import { describe, expect, test } from 'bun:test'
import { genesisReputationTokenAbi, openOracleAbi, questionLedgerAbi, securityPoolCapitalLedgerAbi, zoltarAbi } from '@zoltar/bot-shared/contracts/abi'
import { reevaluateOperationContinuation } from '../../src/operations/catalog.ts'
import { eligibleOperationPlans } from '../support/operation-plans.ts'
import type { EcosystemSnapshot, OperationPlan } from '../../src/operations/types.ts'
import { decodeFunctionData } from '@zoltar/bot-shared/ethereum'
import { address, hash, pendingPoolReportFixture, planningOptionsFixture, snapshotFixture } from './fixture.ts'

const options = planningOptionsFixture({ maximumGasCostAttoEth: (10n ** 14n).toString(), seed: 2 })

function requiredPlan(snapshot: EcosystemSnapshot, definitionId: string, planningOptions = options) {
	const plan = eligibleOperationPlans(snapshot, planningOptions).find(candidate => candidate.definitionId === definitionId)
	if (plan === undefined) throw new Error(`Missing ${definitionId} plan`)
	return plan
}

function action(plan: OperationPlan) {
	const step = plan.steps.at(-1)
	if (step === undefined) throw new Error(`Missing ${plan.definitionId} action`)
	return step
}

function approvalSteps(plan: OperationPlan) {
	return plan.steps.filter(step => step.id.startsWith('approve-'))
}

function confirmApproval(snapshot: EcosystemSnapshot, step: OperationPlan['steps'][number]) {
	const call = decodeFunctionData({ abi: genesisReputationTokenAbi, data: step.data })
	if (call.functionName !== 'approve') throw new Error(`Expected ${step.id} to be an ERC-20 approval`)
	const [spender, required] = call.args
	const inventory = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === step.to.toLowerCase())
	if (inventory === undefined) throw new Error(`Missing inventory for ${step.id}`)
	inventory.allowances[spender] = required.toString()
	const escalationPool = snapshot.pools.find(pool => pool.address.toLowerCase() === spender.toLowerCase())
	if (escalationPool !== undefined) {
		for (const quote of escalationPool.escalationDepositQuotes) quote.mutationExpectedSuccess = true
	}
	return step.id
}

function confirmAllApprovals(snapshot: EcosystemSnapshot, plan: OperationPlan) {
	return approvalSteps(plan).map(step => confirmApproval(snapshot, step))
}

function continuation(snapshot: EcosystemSnapshot, plan: OperationPlan, confirmedStepIds: readonly string[], planningOptions = options, continuationDisposition?: 'cleanup-only') {
	return reevaluateOperationContinuation(snapshot, plan, planningOptions, {
		confirmedStepIds,
		...(continuationDisposition === undefined ? {} : { continuationDisposition }),
	}).plan
}

function expectOnlyExactRevokes(plan: OperationPlan | undefined, expected: Array<{ spender: `0x${string}`; token: `0x${string}` }>) {
	if (plan === undefined) throw new Error('Expected a revoke-only cleanup plan')
	expect(plan.continuationDisposition).toBe('cleanup-only')
	expect(plan.maximumCleanupTransactionCount).toBeUndefined()
	expect(plan.steps).toHaveLength(expected.length)
	for (const [index, step] of plan.steps.entries()) {
		const expectedRevoke = expected[index]
		if (expectedRevoke === undefined) throw new Error('Missing expected revoke')
		const call = decodeFunctionData({ abi: genesisReputationTokenAbi, data: step.data })
		expect(call.functionName).toBe('approve')
		expect(call.args).toEqual([expectedRevoke.spender, 0n])
		expect(step.to).toBe(expectedRevoke.token)
	}
}

function disputeSnapshot() {
	const snapshot = snapshotFixture()
	const pool = snapshot.pools[0]
	if (pool === undefined) throw new Error('Dispute fixture is missing its pool')
	pool.pendingReportId = '42'
	snapshot.reports.push(pendingPoolReportFixture(snapshot, pool, { disputeAfterTimestamp: '1999999560', disputeBeforeTimestamp: '2000003500' }))
	return snapshot
}

describe('non-Trading exact approval continuations', () => {
	test('keeps persisted principal exact after inbound inventory for every approval workflow', () => {
		const cases: Array<{
			abi: typeof openOracleAbi | typeof zoltarAbi | typeof securityPoolCapitalLedgerAbi | typeof questionLedgerAbi
			definitionId: string
			prepare(snapshot: EcosystemSnapshot): void
		}> = [
			{ abi: openOracleAbi, definitionId: 'open-oracle.deposit', prepare: () => undefined },
			{ abi: openOracleAbi, definitionId: 'open-oracle.report', prepare: () => undefined },
			{
				abi: zoltarAbi,
				definitionId: 'zoltar.universe.fork',
				prepare(snapshot) {
					const universe = snapshot.universes[0]
					if (universe === undefined) throw new Error('Missing fork universe')
					universe.forkThresholdAttoRep = '1000'
				},
			},
			{
				abi: zoltarAbi,
				definitionId: 'zoltar.migration.add',
				prepare(snapshot) {
					const universe = snapshot.universes[0]
					if (universe === undefined) throw new Error('Missing migration universe')
					universe.forkTime = '1'
				},
			},
			{ abi: zoltarAbi, definitionId: 'zoltar.rep.burn', prepare: () => undefined },
			{
				abi: securityPoolCapitalLedgerAbi,
				definitionId: 'statoblast.capital.deposit',
				prepare: snapshot => {
					snapshot.securityPoolCapital = [capitalFixture(snapshot)]
				},
			},
			{ abi: questionLedgerAbi, definitionId: 'statoblast.escalation.deposit-wallet-rep', prepare: () => undefined },
		]

		for (const candidate of cases) {
			const snapshot = snapshotFixture()
			candidate.prepare(snapshot)
			const original = requiredPlan(snapshot, candidate.definitionId)
			const originalAction = decodeFunctionData({ abi: candidate.abi, data: action(original).data })
			const originalApprovals = approvalSteps(original)
			expect(original.maximumCleanupTransactionCount, candidate.definitionId).toBe(originalApprovals.length)
			const confirmedStepIds = confirmAllApprovals(snapshot, original)
			expect(confirmedStepIds.length, candidate.definitionId).toBeGreaterThan(0)
			for (const token of snapshot.wallet.tokens) token.balance = (BigInt(token.balance) + 10n ** 24n).toString()
			const rebuilt = continuation(snapshot, original, confirmedStepIds)
			if (rebuilt === undefined) throw new Error(`Missing ${candidate.definitionId} continuation`)
			expect(decodeFunctionData({ abi: candidate.abi, data: action(rebuilt).data }).args, candidate.definitionId).toEqual(originalAction.args)
			expect(action(rebuilt).walletAssetDebits, candidate.definitionId).toEqual(action(original).walletAssetDebits)
			expect(rebuilt.maximumCleanupTransactionCount, candidate.definitionId).toBe(confirmedStepIds.length)
			expect(
				rebuilt.steps.every(step => !confirmedStepIds.includes(step.id)),
				candidate.definitionId,
			).toBeTrue()
			const expectedRevokes = originalApprovals.map(step => {
				const call = decodeFunctionData({ abi: genesisReputationTokenAbi, data: step.data })
				if (call.functionName !== 'approve') throw new Error(`Expected ${step.id} approval`)
				return { spender: call.args[0], token: step.to }
			})
			expectOnlyExactRevokes(continuation(snapshot, original, confirmedStepIds, { ...options, maxEthSpendAttoEth: 0n.toString(), maxRepSpendAttoRep: 0n.toString() }), expectedRevokes)
			expectOnlyExactRevokes(continuation(snapshot, original, confirmedStepIds, options, 'cleanup-only'), expectedRevokes)
		}
	})

	test('falls back to exact revoke-only cleanup when balances or policy caps shrink', () => {
		const snapshot = snapshotFixture()
		const original = requiredPlan(snapshot, 'open-oracle.deposit')
		const approval = approvalSteps(original)[0]
		if (approval === undefined) throw new Error('Missing OpenOracle deposit approval')
		const confirmed = confirmApproval(snapshot, approval)
		const token = snapshot.wallet.tokens.find(candidate => candidate.address.toLowerCase() === approval.to.toLowerCase())
		if (token === undefined) throw new Error('Missing deposited token')
		token.balance = '0'
		expectOnlyExactRevokes(continuation(snapshot, original, [confirmed]), [{ spender: snapshot.deployments.openOracle, token: approval.to }])

		const zoltarSnapshot = snapshotFixture()
		const burn = requiredPlan(zoltarSnapshot, 'zoltar.rep.burn')
		const burnApproval = approvalSteps(burn)[0]
		if (burnApproval === undefined) throw new Error('Missing REP burn approval')
		const burnConfirmed = confirmApproval(zoltarSnapshot, burnApproval)
		expectOnlyExactRevokes(continuation(zoltarSnapshot, burn, [burnConfirmed], { ...options, maxRepSpendAttoRep: 0n.toString() }), [{ spender: zoltarSnapshot.deployments.zoltar, token: burnApproval.to }])

		const poolSnapshot = snapshotFixture()
		const capital = capitalFixture(poolSnapshot)
		poolSnapshot.securityPoolCapital = [capital]
		const deposit = requiredPlan(poolSnapshot, 'statoblast.capital.deposit')
		const poolApproval = approvalSteps(deposit)[0]
		if (poolApproval === undefined) throw new Error('Missing vault approval')
		const poolConfirmed = confirmApproval(poolSnapshot, poolApproval)
		capital.frozen = true
		expectOnlyExactRevokes(continuation(poolSnapshot, deposit, [poolConfirmed]), [{ spender: capital.capitalLedger, token: poolApproval.to }])

		const depositSnapshot = snapshotFixture()
		const escalation = requiredPlan(depositSnapshot, 'statoblast.escalation.deposit-wallet-rep')
		const depositApproval = approvalSteps(escalation)[0]
		if (depositApproval === undefined) throw new Error('Missing escalation deposit approval')
		const depositConfirmed = confirmApproval(depositSnapshot, depositApproval)
		depositSnapshot.pools[0]?.escalationDepositQuotes.forEach(quote => {
			quote.mutationExpectedSuccess = false
		})
		expectOnlyExactRevokes(continuation(depositSnapshot, escalation, [depositConfirmed]), [{ spender: depositSnapshot.pools[0]?.address ?? address(0), token: depositApproval.to }])
	})

	test('does not reuse a confirmed approval step identity after its allowance is externally spent', () => {
		const snapshot = snapshotFixture()
		const original = requiredPlan(snapshot, 'open-oracle.deposit')
		const approval = approvalSteps(original)[0]
		if (approval === undefined) throw new Error('Missing OpenOracle deposit approval')
		const confirmed = confirmApproval(snapshot, approval)
		const inventory = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === approval.to.toLowerCase())
		if (inventory === undefined) throw new Error('Missing approved token')
		inventory.allowances[snapshot.deployments.openOracle] = '0'
		const cleanup = continuation(snapshot, original, [confirmed])
		expectOnlyExactRevokes(cleanup, [{ spender: snapshot.deployments.openOracle, token: approval.to }])
		expect(cleanup?.steps[0]?.id).not.toBe(approval.id)
	})

	test('keeps a dispute quote exact after inbound wallet inventory', () => {
		const snapshot = disputeSnapshot()
		const original = requiredPlan(snapshot, 'open-oracle.dispute')
		const originalCall = decodeFunctionData({ abi: openOracleAbi, data: action(original).data })
		const confirmed = confirmAllApprovals(snapshot, original)
		for (const token of snapshot.wallet.tokens) token.balance = (BigInt(token.balance) + 10n ** 24n).toString()
		const rebuilt = continuation(snapshot, original, confirmed)
		if (rebuilt === undefined) throw new Error('Missing exact dispute continuation')
		expect(decodeFunctionData({ abi: openOracleAbi, data: action(rebuilt).data }).args).toEqual(originalCall.args)
		expect(action(rebuilt).walletAssetDebits).toEqual(action(original).walletAssetDebits)
		expect(rebuilt.maximumCleanupTransactionCount).toBe(confirmed.length)
	})

	test('revokes the persisted spender when a canonical target changes', () => {
		const snapshot = snapshotFixture()
		const originalOpenOracle = snapshot.deployments.openOracle
		const original = requiredPlan(snapshot, 'open-oracle.deposit')
		const approval = approvalSteps(original)[0]
		if (approval === undefined) throw new Error('Missing OpenOracle approval')
		const confirmed = confirmApproval(snapshot, approval)
		snapshot.deployments.openOracle = address(90)
		expectOnlyExactRevokes(continuation(snapshot, original, [confirmed]), [{ spender: originalOpenOracle, token: approval.to }])

		const zoltarSnapshot = snapshotFixture()
		const originalZoltar = zoltarSnapshot.deployments.zoltar
		const burn = requiredPlan(zoltarSnapshot, 'zoltar.rep.burn')
		const burnApproval = approvalSteps(burn)[0]
		if (burnApproval === undefined) throw new Error('Missing Zoltar approval')
		const burnConfirmed = confirmApproval(zoltarSnapshot, burnApproval)
		zoltarSnapshot.deployments.zoltar = address(91)
		expectOnlyExactRevokes(continuation(zoltarSnapshot, burn, [burnConfirmed]), [{ spender: originalZoltar, token: burnApproval.to }])

		const depositSnapshot = snapshotFixture()
		const depositPool = depositSnapshot.pools[0]
		if (depositPool === undefined) throw new Error('Missing escalation deposit pool')
		const escalation = requiredPlan(depositSnapshot, 'statoblast.escalation.deposit-wallet-rep')
		const depositApproval = approvalSteps(escalation)[0]
		if (depositApproval === undefined) throw new Error('Missing escalation deposit approval')
		const depositConfirmed = confirmApproval(depositSnapshot, depositApproval)
		depositPool.escalationGame = address(92)
		expectOnlyExactRevokes(continuation(depositSnapshot, escalation, [depositConfirmed]), [{ spender: depositPool.address, token: depositApproval.to }])
	})

	test('revokes the escalation deposit approval when the persisted action is tampered', () => {
		const snapshot = snapshotFixture()
		const escalation = requiredPlan(snapshot, 'statoblast.escalation.deposit-wallet-rep')
		const approval = approvalSteps(escalation)[0]
		if (approval === undefined) throw new Error('Missing escalation deposit approval')
		const confirmed = confirmApproval(snapshot, approval)
		const action = escalation.steps.find(step => step.id === 'deposit-wallet-rep')
		if (action === undefined) throw new Error('Missing escalation deposit action')
		action.data = '0x1234'
		expectOnlyExactRevokes(continuation(snapshot, escalation, [confirmed]), [{ spender: snapshot.pools[0]?.address ?? address(0), token: approval.to }])
	})

	test('revokes the escalation deposit approval when an intervening deposit fills the threshold', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Missing escalation deposit pool')
		const escalation = requiredPlan(snapshot, 'statoblast.escalation.deposit-wallet-rep')
		const approval = approvalSteps(escalation)[0]
		if (approval === undefined) throw new Error('Missing escalation deposit approval')
		const confirmed = confirmApproval(snapshot, approval)
		const outcome = escalation.metadata['outcome']
		if (typeof outcome !== 'number') throw new Error('Missing escalation deposit outcome')
		pool.escalationOutcomeBalancesAttoRep[outcome] = pool.escalationNonDecisionThresholdAttoRep
		pool.escalationDepositQuotes[outcome] = {
			acceptedAmountAttoRep: 0n.toString(),
			maximumDepositAttoRep: 0n.toString(),
			mutationExpectedSuccess: false,
			resultingCumulativeAmountAttoRep: 0n.toString(),
		}
		expectOnlyExactRevokes(continuation(snapshot, escalation, [confirmed]), [{ spender: pool.address, token: approval.to }])
	})

	test('cleans up only confirmed workflow-created approvals after terminal invalidation', () => {
		const snapshot = disputeSnapshot()
		const dispute = requiredPlan(snapshot, 'open-oracle.dispute')
		const approvals = approvalSteps(dispute)
		if (approvals.length < 2 || approvals[0] === undefined) throw new Error('Expected two dispute approvals')
		const confirmed = confirmApproval(snapshot, approvals[0])
		const report = snapshot.reports[0]
		if (report === undefined) throw new Error('Missing disputed report')
		report.stateHash = hash(99)
		expectOnlyExactRevokes(continuation(snapshot, dispute, [confirmed]), [{ spender: snapshot.deployments.openOracle, token: approvals[0].to }])
		expectOnlyExactRevokes(continuation(snapshot, dispute, [confirmed], options, 'cleanup-only'), [{ spender: snapshot.deployments.openOracle, token: approvals[0].to }])

		const forkSnapshot = snapshotFixture()
		const universe = forkSnapshot.universes[0]
		if (universe === undefined) throw new Error('Missing fork universe')
		universe.forkThresholdAttoRep = '1000'
		const fork = requiredPlan(forkSnapshot, 'zoltar.universe.fork')
		const forkApproval = approvalSteps(fork)[0]
		if (forkApproval === undefined) throw new Error('Missing fork approval')
		const forkConfirmed = confirmApproval(forkSnapshot, forkApproval)
		universe.forkTime = '1'
		expectOnlyExactRevokes(continuation(forkSnapshot, fork, [forkConfirmed], options, 'cleanup-only'), [{ spender: forkSnapshot.deployments.zoltar, token: forkApproval.to }])
	})
})
