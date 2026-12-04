import { describe, expect, test } from 'bun:test'
import { encodeFunctionData, maxUint256 } from '@zoltar/core-shared/evm/ethereum'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { createE2E, NO, NONE, WEEK, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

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
			encodeFunctionData({ abi: zoltar.abi, functionName: 'splitMigrationRep', args: [A, forkThreshold, [BigInt(YES)]] }),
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
		expect(await e2e.claimInherited(owner, child.pool, YES, leaves, leaves)).toBe(150n * unit)
		await e2e.migrateShares(trader, U0, YES, [YES])
		expect((await e2e.redeemShares(trader, child.pool)).cash).toBe(10n * unit)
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
})
