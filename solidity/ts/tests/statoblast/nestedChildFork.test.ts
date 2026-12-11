import { describe, expect, test } from 'bun:test'
import { decodeEventLog, encodeFunctionData, getAddress, maxUint256, type Address } from '@zoltar/core-shared/evm/ethereum'
import {
	ReputationToken_ReputationToken as tokenArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { BRANCH_GAS, createE2E, NO, NONE, WEEK, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'
import { forkCoordinatorOf } from '../../testSupport/securityPoolModules'

// Zoltar lets a child universe fork as soon as it exists. Statoblast must still
// carry a security pool through a child fork that lands inside any of the parent
// fork's Statoblast phases: owner choice, recapitalization, or after activation.
// In every case the pool owner gets a usable choice window in the child's fork
// once the child branch is active, and their backing follows that choice.
describe('nested child fork during the parent fork phases', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	/** Forks the genesis universe, records the owner's Yes choice, and returns the Yes child id. */
	const forkGenesisWithYesChoice = async () => {
		const { base } = fixture
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const U0 = base.genesisUniverse
		const forkThreshold = await e2e.owner().readContract({ ...e2e.zoltar(), functionName: 'getForkThresholdAttoRep', args: [U0] })
		const fork0 = await e2e.forkOn(e2e.account(6), U0, await e2e.unrelatedQuestion('nested child fork: parent fork'))
		await e2e.choose(e2e.owner(), U0, YES)
		return { U0, fork0, A: getChildUniverseId(U0, YES), forkThreshold }
	}

	/** A REP holder migrates into child A and forks it on an unrelated question. */
	const forkChild = async (U0: bigint, A: bigint, forkThreshold: bigint, title: string) => {
		const forker = e2e.account(5)
		await e2e.migrateWalletRep(forker, U0, forkThreshold, [YES])
		return e2e.forkOn(forker, A, await e2e.unrelatedQuestion(title))
	}

	/** Activates A if needed, lets the owner choose No in A's fork a day later, and activates that grandchild. */
	const runChildFork = async (U0: bigint, A: bigint) => {
		await e2e.finalizeBranch(U0, YES)
		await e2e.mock().setTime((await e2e.mock().getTime()) + DAY)
		await e2e.choose(e2e.owner(), A, NO)
		const grandchild = await e2e.activateBranch(A, NO)
		const target = await e2e.coordinator()
		expect(await e2e.owner().readContract({ ...target, functionName: 'isReady', args: [grandchild] })).toBe(true)
		const [, , chosenBacking] = await e2e.owner().readContract({ ...target, functionName: 'branches', args: [grandchild] })
		expect(chosenBacking).toBeGreaterThan(0n)
	}

	test('a child and its own child forked in the same block before activation still activate', async () => {
		const { U0, A, forkThreshold } = await forkGenesisWithYesChoice()
		const forker = e2e.account(5)
		await e2e.migrateWalletRep(forker, U0, 2n * forkThreshold, [YES])
		const questionA = await e2e.unrelatedQuestion('nested child fork: same-block parent fork')
		const questionC = await e2e.unrelatedQuestion('nested child fork: same-block child fork')
		const C = getChildUniverseId(A, YES)
		const zoltar = e2e.zoltar()
		const calls = [
			encodeFunctionData({ abi: zoltar.abi, functionName: 'forkUniverse', args: [A, questionA, maxUint256] }),
			encodeFunctionData({ abi: zoltar.abi, functionName: 'addRepToMigrationBalance', args: [A, forkThreshold] }),
			encodeFunctionData({ abi: zoltar.abi, functionName: 'splitMigrationRep', args: [A, forkThreshold, [BigInt(YES)], 0n] }),
			encodeFunctionData({ abi: zoltar.abi, functionName: 'forkUniverse', args: [C, questionC, maxUint256] }),
		]
		// A universe and its child can fork natively at the same timestamp: mine every call in one block.
		const raw = e2e.mock().requestRaw
		await raw({ method: 'evm_setAutomine', params: [false] })
		try {
			for (const data of calls) await raw({ method: 'eth_sendTransaction', params: [{ from: forker.account.address, to: zoltar.address, data, gas: '0x1000000' }] })
			await raw({ method: 'evm_mine', params: [] })
		} finally {
			await raw({ method: 'evm_setAutomine', params: [true] })
		}
		const forkA = await e2e.forkTime(A)
		expect(forkA).toBeGreaterThan(0n)
		expect(await e2e.forkTime(C)).toBe(forkA)
		// A activates, the owner chooses C in A's fork, and C's branch must still activate.
		await e2e.finalizeBranch(U0, YES)
		await e2e.choose(e2e.owner(), A, YES)
		await e2e.activateBranch(A, YES)
		const target = await e2e.coordinator()
		expect(await e2e.owner().readContract({ ...target, functionName: 'isReady', args: [C] })).toBe(true)
		const [, , chosenBacking] = await e2e.owner().readContract({ ...target, functionName: 'branches', args: [C] })
		expect(chosenBacking).toBeGreaterThan(0n)
	})

	test('a game whose deadline is the parent fork second resolves consistently in a child forked before activation', async () => {
		const { base } = fixture
		const owner = e2e.owner()
		const reporter = e2e.account(6)
		const trader = fixture.other()
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		await e2e.deposit(owner, source, YES, 150n * unit)
		const game0 = await e2e.gameOf(source)
		const end = await owner.readContract({ ...e2e.game(game0), functionName: 'getEscalationGameEndDate' })
		// The parent forks on an unrelated question in exactly the game's last second, which interrupts it there.
		const unrelated = await e2e.unrelatedQuestion('nested child fork: parent fork at a game deadline')
		await approveToken(reporter, getRepTokenAddress(U0), getZoltarAddress())
		await base.mockWindow.setTime(end - 1n)
		await forkUniverse(reporter, U0, unrelated)
		const fork0 = await e2e.forkTime(U0)
		expect(fork0).toBe(end)
		expect(await owner.readContract({ ...e2e.game(game0), functionName: 'getFinalQuestionResolution' })).toBe(NONE)
		await e2e.choose(owner, U0, YES)
		const C = getChildUniverseId(U0, YES)
		await e2e.migrateWalletRep(reporter, U0, 700_000n * unit, [YES])
		await base.mockWindow.setTime(fork0 + DAY)
		await e2e.forkOn(reporter, C, await e2e.unrelatedQuestion('nested child fork: child fork before activation'))
		await e2e.finalizeBranch(U0, YES)
		// The game, the reporter ledger and the settlement book agree that the question is final in C.
		const child = await e2e.materialize(source, C)
		expect(await owner.readContract({ ...e2e.game(child.game), functionName: 'getFinalQuestionResolution' })).toBe(BigInt(YES))
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [child.pool] })).toBe(BigInt(YES))
		const leaves = await e2e.lineageLeaves([game0], YES)
		expect(await e2e.claimInherited(owner, child.pool, YES, leaves)).toBe(150n * unit)
		await e2e.migrateShares(trader, U0, YES, [YES])
		expect((await e2e.redeemShares(trader, child.pool)).cash).toBe(10n * unit)
	})

	test('a question ledger deployed into a child that has already forked starts forked after its deployment log', async () => {
		const { U0, fork0, A, forkThreshold } = await forkGenesisWithYesChoice()
		await e2e.mock().setTime(fork0 + DAY)
		await forkChild(U0, A, forkThreshold, 'nested child fork: ledger deployed after the child forked')
		await e2e.activateBranch(U0, YES)
		const owner = e2e.owner()
		const source = fixture.poolFor(fixture.base.questionId).questionLedger
		const hash = await writeContractAndWait(owner, () => owner.writeContract({ ...e2e.forker(), functionName: 'materialize', args: [source, A, false], gas: BRANCH_GAS }))
		const factory = getAddress(getInfraContractAddresses().securityPoolFactory)
		const child = getAddress(await owner.readContract({ abi: factoryArtifact.abi, address: factory, functionName: 'getQuestionLedger', args: [fixture.securityPool, fixture.base.questionId, A] }))
		// Indexers that start from the factory's deployment log must still see the child enter fork mode.
		const events: { name: string; child: Address; state?: bigint }[] = []
		for (const log of (await owner.getTransactionReceipt({ hash })).logs) {
			const emitter = getAddress(log.address)
			if (emitter === factory) {
				const decoded = decodeEventLog({ abi: factoryArtifact.abi, data: log.data, topics: log.topics })
				if (decoded.eventName === 'DeployQuestionLedger') events.push({ name: 'DeployQuestionLedger', child: getAddress(decoded.args.questionLedger) })
			} else if (emitter === child) {
				const decoded = decodeEventLog({ abi: poolArtifact.abi, data: log.data, topics: log.topics })
				if (decoded.eventName === 'SystemStateSet') events.push({ name: 'SystemStateSet', child: emitter, state: BigInt(decoded.args.systemState) })
			}
		}
		expect(events).toEqual([
			{ name: 'DeployQuestionLedger', child },
			{ name: 'SystemStateSet', child, state: 1n },
		])
		expect(await owner.readContract({ abi: poolArtifact.abi, address: child, functionName: 'systemState' })).toBe(1n)
	})

	test('child forks one day into the parent choice window', async () => {
		const { U0, fork0, A, forkThreshold } = await forkGenesisWithYesChoice()
		await e2e.mock().setTime(fork0 + DAY)
		await forkChild(U0, A, forkThreshold, 'nested child fork: day one')
		// Until A's own branch activates, its fork has no schedule and owners cannot choose yet.
		const coordinator = await e2e.coordinator()
		const deadlines = async () => Promise.all([e2e.owner().readContract({ ...coordinator, functionName: 'getForkChoiceDeadline', args: [A] }), e2e.owner().readContract({ ...coordinator, functionName: 'getForkRecapitalizationDeadline', args: [A] })])
		expect(await deadlines()).toEqual([0n, 0n])
		await expect(e2e.owner().simulateContract({ ...coordinator, functionName: 'choose', args: [A, BigInt(NO)] })).rejects.toThrow('Prepare source branch first')
		await e2e.startBranch(U0, YES)
		expect(await deadlines()).toEqual([0n, 0n])
		await e2e.finalizeBranch(U0, YES)
		const activation = await e2e.activationTime(A)
		expect(await deadlines()).toEqual([activation + 8n * WEEK, activation + 9n * WEEK])
		await runChildFork(U0, A)
	})

	test('child forks one week into the parent choice window', async () => {
		const { U0, fork0, A, forkThreshold } = await forkGenesisWithYesChoice()
		await e2e.mock().setTime(fork0 + WEEK)
		await forkChild(U0, A, forkThreshold, 'nested child fork: week one')
		await e2e.startBranch(U0, YES)
		await runChildFork(U0, A)
	})

	test('child forks during the parent recapitalization window', async () => {
		const { U0, fork0, A, forkThreshold } = await forkGenesisWithYesChoice()
		await e2e.startBranch(U0, YES)
		await e2e.mock().setTime(fork0 + 8n * WEEK + 3n * DAY)
		await forkChild(U0, A, forkThreshold, 'nested child fork: during recapitalization')
		await runChildFork(U0, A)
	})

	test('child forks right after the parent branch activates', async () => {
		const { U0, A, forkThreshold } = await forkGenesisWithYesChoice()
		await e2e.activateBranch(U0, YES)
		await forkChild(U0, A, forkThreshold, 'nested child fork: after activation')
		await runChildFork(U0, A)
	})

	test('three generations forked in a row each wait for their own branch, and the owner backing reaches the last one', async () => {
		const { U0, fork0, A, forkThreshold } = await forkGenesisWithYesChoice()
		const owner = e2e.owner()
		const forker = e2e.account(5)
		const target = await e2e.coordinator()
		const deadlines = (universe: bigint) => Promise.all([owner.readContract({ ...target, functionName: 'getForkChoiceDeadline', args: [universe] }), owner.readContract({ ...target, functionName: 'getForkRecapitalizationDeadline', args: [universe] })])
		const chosenBacking = async (universe: bigint) => (await owner.readContract({ ...target, functionName: 'branches', args: [universe] }))[2]
		// A and its child C both fork natively on the first day of the origin's choice window.
		await e2e.mock().setTime(fork0 + DAY)
		await e2e.migrateWalletRep(forker, U0, 2n * forkThreshold, [YES])
		await e2e.forkOn(forker, A, await e2e.unrelatedQuestion('nested child fork: second generation'))
		const C = getChildUniverseId(A, NO)
		await e2e.migrateWalletRep(forker, A, forkThreshold, [NO])
		await e2e.forkOn(forker, C, await e2e.unrelatedQuestion('nested child fork: third generation'))
		expect(await deadlines(A)).toEqual([0n, 0n])
		expect(await deadlines(C)).toEqual([0n, 0n])
		// A's fork phases start when A activates; C's remain unscheduled until C itself activates.
		await e2e.finalizeBranch(U0, YES)
		const activationA = await e2e.activationTime(A)
		expect(activationA).toBeGreaterThanOrEqual(fork0 + 9n * WEEK)
		expect(await deadlines(A)).toEqual([activationA + 8n * WEEK, activationA + 9n * WEEK])
		expect(await deadlines(C)).toEqual([0n, 0n])
		await expect(owner.simulateContract({ ...target, functionName: 'freeze', args: [C] })).rejects.toThrow('Prepare source branch first')
		await e2e.choose(owner, A, NO)
		expect(await e2e.activateBranch(A, NO)).toBe(C)
		const activationC = await e2e.activationTime(C)
		expect(activationC).toBeGreaterThanOrEqual(activationA + 9n * WEEK)
		expect(await deadlines(C)).toEqual([activationC + 8n * WEEK, activationC + 9n * WEEK])
		await e2e.choose(owner, C, YES)
		const D = await e2e.activateBranch(C, YES)
		expect(await e2e.activationTime(D)).toBeGreaterThanOrEqual(activationC + 9n * WEEK)
		expect(await owner.readContract({ ...target, functionName: 'isReady', args: [D] })).toBe(true)
		// The single owner chose at every level, so the same backing reaches the third generation.
		const backing = await chosenBacking(A)
		expect(backing).toBeGreaterThan(0n)
		expect(await chosenBacking(C)).toBe(backing)
		expect(await chosenBacking(D)).toBe(backing)
		expect(await e2e.rep(D, await e2e.capital(D))).toBe(backing)
		// Each generation that forked before activating counts its activation as one second of security pool time.
		const anchor = async (universe: bigint) => (await owner.readContract({ ...target, functionName: 'clocks', args: [universe] }))[0]
		expect([await anchor(A), await anchor(C), await anchor(D)]).toEqual([fork0, fork0 + 1n, fork0 + 2n])
		expect(await owner.readContract({ ...target, functionName: 'securityPoolTime', args: [D] })).toBe(fork0 + 3n)
	})

	test.each([{ first: 'fork' as const }, { first: 'activation' as const }])('a child whose native fork and branch activation share a block ($first first) still runs its own fork', async ({ first }) => {
		const { U0, fork0, A, forkThreshold } = await forkGenesisWithYesChoice()
		const owner = e2e.owner()
		const forker = e2e.account(5)
		const target = await e2e.coordinator()
		const zoltar = e2e.zoltar()
		await e2e.migrateWalletRep(forker, U0, forkThreshold, [YES])
		const question = await e2e.unrelatedQuestion('nested child fork: fork in the activation block')
		await e2e.startBranch(U0, YES)
		const recapitalization = await owner.readContract({ ...target, functionName: 'getForkRecapitalizationDeadline', args: [U0] })
		await e2e.mock().setTime(recapitalization)
		const fork = { to: zoltar.address, data: encodeFunctionData({ abi: zoltar.abi, functionName: 'forkUniverse', args: [A, question, maxUint256] }) }
		const activate = { to: target.address, data: encodeFunctionData({ abi: target.abi, functionName: 'finalizeBranch', args: [A] }) }
		const raw = e2e.mock().requestRaw
		await raw({ method: 'evm_setAutomine', params: [false] })
		try {
			// One sender, so the nonces fix the order inside the block.
			for (const call of first === 'fork' ? [fork, activate] : [activate, fork]) await raw({ method: 'eth_sendTransaction', params: [{ from: forker.account.address, ...call, gas: '0x1000000' }] })
			await raw({ method: 'evm_mine', params: [] })
		} finally {
			await raw({ method: 'evm_setAutomine', params: [true] })
		}
		expect(await owner.readContract({ ...target, functionName: 'isReady', args: [A] })).toBe(true)
		const activation = await e2e.activationTime(A)
		expect(await e2e.forkTime(A)).toBe(activation)
		// The order inside the block shows in A's fee clock: an already forked child starts it at its native fork,
		// an unforked one a second before activation.
		const settlement = { abi: settlementArtifact.abi, address: await e2e.settlement() }
		expect(await owner.readContract({ ...settlement, functionName: 'feeTimestamp', args: [A] })).toBe(first === 'fork' ? activation : activation - 1n)
		// Either order leaves A frozen in its first second of security pool time, with a full choice window from activation.
		expect(await owner.readContract({ ...target, functionName: 'securityPoolTime', args: [A] })).toBe(fork0 + 1n)
		expect(await owner.readContract({ ...target, functionName: 'getForkChoiceDeadline', args: [A] })).toBe(activation + 8n * WEEK)
		await e2e.mock().setTime(activation + DAY)
		await e2e.choose(owner, A, NO)
		const grandchild = await e2e.activateBranch(A, NO)
		expect(await owner.readContract({ ...target, functionName: 'isReady', args: [grandchild] })).toBe(true)
		const [, , chosenBacking] = await owner.readContract({ ...target, functionName: 'branches', args: [grandchild] })
		expect(chosenBacking).toBeGreaterThan(0n)
		// The grandchild's fee clock starts one second before its own activation, whichever way A's block was ordered.
		expect(await owner.readContract({ ...settlement, functionName: 'feeTimestamp', args: [grandchild] })).toBe((await e2e.activationTime(grandchild)) - 1n)
	})

	test('owners who split across branches in both generations keep their backing and the cash stays conserved', async () => {
		const { base } = fixture
		const owner = e2e.owner()
		const second = fixture.other()
		const third = e2e.account(4)
		const U0 = base.genesisUniverse
		await fixture.prepare()
		const join = async (provider: WriteClient) => {
			await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: getRepTokenAddress(U0), functionName: 'transfer', args: [provider.account.address, 1_000n * unit] }))
			await fixture.deposit(1_000n * unit, provider)
			await fixture.authorize(200n * unit, provider)
		}
		await join(second)
		await join(third)
		await fixture.mint(12n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const forkThreshold = await owner.readContract({ ...e2e.zoltar(), functionName: 'getForkThresholdAttoRep', args: [U0] })
		const fork0 = await e2e.forkOn(e2e.account(6), U0, await e2e.unrelatedQuestion('nested child fork: split parent fork'))
		// First generation: two owners follow Yes, one follows No.
		await e2e.choose(owner, U0, YES)
		await e2e.choose(second, U0, YES)
		await e2e.choose(third, U0, NO)
		const A = getChildUniverseId(U0, YES)
		const B = getChildUniverseId(U0, NO)
		await e2e.mock().setTime(fork0 + DAY)
		await forkChild(U0, A, forkThreshold, 'nested child fork: split child fork')
		const target = await e2e.coordinator()
		const branch = async (universe: bigint) => {
			const [, , chosenBacking, chosenCommitment, parentCash] = await owner.readContract({ ...target, functionName: 'branches', args: [universe] })
			return { chosenBacking, chosenCommitment, parentCash }
		}
		const frozen = async (universe: bigint) => {
			const [backing, commitment, cash] = await owner.readContract({ ...target, functionName: 'forks', args: [universe] })
			return { backing, commitment, cash }
		}
		await e2e.activateBranch(U0, YES)
		await e2e.activateBranch(U0, NO)
		const origin = await frozen(U0)
		const [yes, no] = [await branch(A), await branch(B)]
		expect(origin.backing).toBe(3_000n * unit)
		expect([yes.chosenBacking, no.chosenBacking]).toEqual([2_000n * unit, 1_000n * unit])
		expect([yes.chosenCommitment, no.chosenCommitment]).toEqual([400n * unit, 200n * unit])
		// Every owner chose, so the sealed cash is assigned completely, up to one attoETH of rounding per branch.
		expect(origin.cash - yes.parentCash - no.parentCash).toBeLessThanOrEqual(1n)
		expect(yes.parentCash).toBeGreaterThan(no.parentCash)
		// The unforked sibling runs normally and has no fork schedule of its own.
		expect(await owner.readContract({ ...target, functionName: 'isReady', args: [B] })).toBe(true)
		expect(await owner.readContract({ ...target, functionName: 'getForkChoiceDeadline', args: [B] })).toBe(0n)
		// Second generation, inside the child that forked before it activated: its two owners part ways.
		await e2e.choose(owner, A, YES)
		await e2e.choose(second, A, NO)
		await expect(third.simulateContract({ ...target, functionName: 'choose', args: [A, BigInt(YES)], gas: BRANCH_GAS })).rejects.toThrow('No pledged fork principal')
		const AY = await e2e.activateBranch(A, YES)
		const AN = await e2e.activateBranch(A, NO)
		const child = await frozen(A)
		const [childYes, childNo] = [await branch(AY), await branch(AN)]
		expect(child.backing).toBe(yes.chosenBacking)
		expect(child.cash).toBe(yes.parentCash)
		expect([childYes.chosenBacking, childNo.chosenBacking]).toEqual([1_000n * unit, 1_000n * unit])
		expect(child.cash - childYes.parentCash - childNo.parentCash).toBeLessThanOrEqual(1n)
		expect(childYes.parentCash).toBe(childNo.parentCash)
		for (const universe of [AY, AN]) {
			expect(await owner.readContract({ ...target, functionName: 'isReady', args: [universe] })).toBe(true)
			expect(await e2e.rep(universe, await e2e.capital(universe))).toBe(1_000n * unit)
		}
	})

	test('a child forked again on the question its parent forked on keeps the first outcome fixed and pays its shares', async () => {
		const { base } = fixture
		const owner = e2e.owner()
		const trader = fixture.other()
		const reporter = e2e.account(6)
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const fork0 = await e2e.forkOn(reporter, U0, base.questionId)
		await e2e.choose(owner, U0, YES)
		const A = getChildUniverseId(U0, YES)
		// Zoltar accepts any ended question, including the one that already forked the parent.
		await e2e.migrateWalletRep(reporter, U0, 700_000n * unit, [YES])
		await e2e.mock().setTime(fork0 + DAY)
		await e2e.forkOn(reporter, A, base.questionId)
		await e2e.finalizeBranch(U0, YES)
		await e2e.mock().setTime((await e2e.mock().getTime()) + DAY)
		await e2e.choose(owner, A, NO)
		const grandchild = await e2e.activateBranch(A, NO)
		// The second fork chose No, yet the question stays fixed at the parent fork's Yes in A and in its grandchild.
		const securityPool = e2e.securityPool()
		for (const universe of [A, grandchild]) {
			const [isFixed, outcome] = await owner.readContract({ ...(await forkCoordinatorOf(owner, securityPool.address)), functionName: 'inheritedFixedOutcome', args: [universe, base.questionId] })
			expect(isFixed).toBe(true)
			expect(outcome).toBe(BigInt(YES))
		}
		const fixed = await e2e.materialize(source, A)
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [fixed.pool] })).toBe(BigInt(YES))
		await e2e.migrateShares(trader, U0, YES, [YES])
		// The question was final in A, so its shares cannot move on to the grandchild; they redeem in A.
		await expect(e2e.migrateShares(trader, A, YES, [NO])).rejects.toThrow('ShareToken question finalized before fork')
		expect((await e2e.redeemShares(trader, fixed.pool)).cash).toBe(10n * unit)
	})
})
