import { describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPool_SecurityPool as securityPoolArtifact, statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact } from '../types/contractArtifact'
import { writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { approveToken } from '../testSupport/simulator/utils/utilities'
import { BRANCH_GAS, type CarryLeaf, createE2E, expectedWinningClaim, INVALID, median, NO, YES } from './auditE2EHarness'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

const K = 1_000n * unit

// REP burns lower a universe's fork threshold, but no burn, by anyone at any time, changes what an
// escalation-game winner receives: ordinary or continued, burned before or after the last deposit.
describe('escalation game: REP burns never change winning payouts', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	const forkThreshold = (universe: bigint) => fixture.owner().readContract({ ...e2e.zoltar(), functionName: 'getForkThresholdAttoRep', args: [universe] })
	const nonDecisionOf = (game: Address) => fixture.owner().readContract({ ...e2e.game(game), functionName: 'nonDecisionThresholdAttoRep' })

	const burnUntilBelow = async (universe: bigint, holders: readonly WriteClient[], nonDecision: bigint, keepFor?: WriteClient) => {
		for (const holder of holders) {
			if ((await forkThreshold(universe)) < nonDecision) break
			const balance = await e2e.rep(universe, holder.account.address)
			const keep = holder.account.address === keepFor?.account.address ? 10n * K : 0n
			if (balance <= keep) continue
			await approveToken(holder, getRepTokenAddress(universe), getZoltarAddress())
			await writeContractAndWait(holder, () => holder.writeContract({ ...e2e.zoltar(), functionName: 'burnRep', args: [universe, balance - keep], gas: BRANCH_GAS }))
		}
		const reduced = await forkThreshold(universe)
		expect(reduced).toBeLessThan(nonDecision)
		return reduced
	}

	const finalize = async (game: Address, outcome: number) => {
		const g = e2e.game(game)
		const end = await fixture.owner().readContract({ ...g, functionName: 'getEscalationGameEndDate' })
		// A fork outcome is final from its branch activation, so its deadline may already have passed.
		if ((await fixture.base.mockWindow.getTime()) <= end) await fixture.base.mockWindow.setTime(end + 1n)
		expect(await fixture.owner().readContract({ ...g, functionName: 'getFinalQuestionResolution' })).toBe(BigInt(outcome))
	}

	const firstLeaf = (leaves: readonly CarryLeaf[]) => {
		const [leaf] = leaves
		if (leaf === undefined) throw new Error('Missing winner leaf')
		return leaf
	}

	test('#1439: delayed materialization after a second fork preserves final winner entitlement', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		for (const [sender, outcome, amount] of [
			[r2, YES, 70n * K],
			[r3, NO, 50n * K],
			[r4, INVALID, 40n * K],
		] as const)
			await e2e.deposit(sender, source, outcome, amount)
		const game0 = await e2e.gameOf(source)
		const end0 = await owner.readContract({ ...e2e.game(game0), functionName: 'getEscalationGameEndDate' })
		const fork0 = await e2e.forkOn(r6, U0, await e2e.unrelatedQuestion('delayed settlement threshold origin fork'))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const everyone = [owner, fixture.other(), r2, r3, r4, r5, r6]
		for (const holder of everyone) {
			const balance = await e2e.rep(U0, holder.account.address)
			if (balance > 0n) await e2e.migrateWalletRep(holder, U0, balance, [YES])
		}
		await base.mockWindow.setTime(fork0 + 9n * 7n * 24n * 3600n + (end0 - fork0) + 1n)
		await e2e.forkOn(r6, A, await e2e.unrelatedQuestion('delayed settlement threshold second fork'))
		for (const holder of everyone) {
			const balance = await e2e.rep(A, holder.account.address)
			if (balance === 0n) continue
			await approveToken(holder, getRepTokenAddress(A), getZoltarAddress())
			await writeContractAndWait(holder, () => holder.writeContract({ ...e2e.zoltar(), functionName: 'addRepToMigrationBalance', args: [A, balance], gas: BRANCH_GAS }))
		}
		const child = await e2e.materialize(source, A)
		expect(await forkThreshold(A)).toBeLessThan(await nonDecisionOf(child.game))
		const inherited = await e2e.lineageLeaves([game0], YES)
		const first = firstLeaf(inherited)
		const expected = expectedWinningClaim(first.amount, first.cumulative, 50n * K, 70n * K).payout
		expect(await e2e.claimInherited(r5, child.pool, YES, inherited, [first])).toBe(expected)
	})

	test('a continued game pays its entitlement when REP is burned after its last deposit', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const plan: readonly (readonly [WriteClient, number, bigint])[] = [
			[r2, YES, 70n * K],
			[r3, NO, 50n * K],
			[r4, INVALID, 40n * K],
		]
		for (const [sender, outcome, amount] of plan) await e2e.deposit(sender, source, outcome, amount)
		const game0 = await e2e.gameOf(source)
		await e2e.forkOn(r6, U0, await e2e.unrelatedQuestion('settlement threshold: unrelated fork'))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const child = await e2e.materialize(source, A)
		const everyone = [fixture.owner(), fixture.other(), r2, r3, r4, r5, r6]
		for (const holder of everyone) {
			const balance = await e2e.rep(U0, holder.account.address)
			if (balance > 0n) await e2e.migrateWalletRep(holder, U0, balance, [YES])
		}
		expect(await e2e.deposit(r4, child.pool, INVALID, 50n * K)).toBe(50n * K)
		expect(await e2e.deposit(r5, child.pool, INVALID, 40n * K)).toBe(40n * K)
		expect(await e2e.deposit(r3, child.pool, NO, 15n * K)).toBe(15n * K)
		const balances = await e2e.balances(child.game)
		expect(balances).toEqual([130n * K, 70n * K, 65n * K])
		const binding = median(balances)
		await finalize(child.game, INVALID)
		const inherited = await e2e.lineageLeaves([game0], INVALID)
		const first = firstLeaf(inherited)
		const second = firstLeaf(await e2e.localLeaves(child.game, INVALID))

		// The game is final and nobody has claimed: holders burn child REP until the live threshold is below non-decision.
		await burnUntilBelow(A, everyone, await nonDecisionOf(child.game), r6)

		const firstEntitlement = expectedWinningClaim(first.amount, first.cumulative, binding, balances[INVALID]).payout
		expect(firstEntitlement).toBe(56n * K)
		expect(await e2e.claimInherited(r6, child.pool, INVALID, inherited, [first])).toBe(firstEntitlement)
		const secondEntitlement = expectedWinningClaim(second.amount, second.cumulative, binding, balances[INVALID]).payout
		expect(secondEntitlement).toBe(70n * K)
		expect(await e2e.claimLocal(r6, child.pool, INVALID, [second.localIndex], second.depositor)).toBe(secondEntitlement)
	})

	test('a continued game that resumed before a burn pays its entitlement after a later deposit', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.deposit(r2, source, YES, 70n * K)
		await e2e.deposit(r3, source, NO, 50n * K)
		const game0 = await e2e.gameOf(source)
		await e2e.forkOn(r6, U0, await e2e.unrelatedQuestion('resumed continuation then burn'))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const child = await e2e.materialize(source, A)
		const everyone = [owner, fixture.other(), r2, r3, r4, r5, r6]
		for (const holder of everyone) {
			const balance = await e2e.rep(U0, holder.account.address)
			if (balance > 0n) await e2e.migrateWalletRep(holder, U0, balance, [YES])
		}
		const nonDecision = await nonDecisionOf(child.game)
		expect(await forkThreshold(A)).toBeGreaterThanOrEqual(nonDecision)

		// A majority burn after the continuation resumed, then one more local deposit.
		await burnUntilBelow(A, [fixture.other(), r5, r6, owner, r3, r4], nonDecision, r4)
		expect(await e2e.deposit(r4, child.pool, YES, 10n * K)).toBe(10n * K)
		const balances = await e2e.balances(child.game)
		expect(balances).toEqual([0n, 80n * K, 50n * K])
		const binding = median(balances)
		await finalize(child.game, YES)

		const inherited = await e2e.lineageLeaves([game0], YES)
		const first = firstLeaf(inherited)
		const firstEntitlement = expectedWinningClaim(first.amount, first.cumulative, binding, balances[YES]).payout
		expect(firstEntitlement).toBeGreaterThan(first.amount)
		expect(await e2e.claimInherited(r5, child.pool, YES, inherited, [first])).toBe(firstEntitlement)
		const local = firstLeaf(await e2e.localLeaves(child.game, YES))
		const localEntitlement = expectedWinningClaim(local.amount, local.cumulative, binding, balances[YES]).payout
		expect(await e2e.claimLocal(r5, child.pool, YES, [local.localIndex], local.depositor)).toBe(localEntitlement)
	})

	test('an ordinary game pays its entitlement when REP is burned before its last deposit', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.deposit(r2, source, YES, 70n * K)
		await e2e.deposit(r3, source, NO, 50n * K)
		const game = await e2e.gameOf(source)
		const g = e2e.game(game)

		await burnUntilBelow(U0, [fixture.other(), r4, r5, r6, owner], await nonDecisionOf(game))
		// The last deposit goes directly to the game rather than through the question ledger.
		await approveToken(r3, getRepTokenAddress(U0), game)
		await writeContractAndWait(r3, () => r3.writeContract({ ...g, functionName: 'depositRepOnOutcome', args: [NO, 30n * K], gas: BRANCH_GAS }))
		const balances = await e2e.balances(game)
		expect(balances).toEqual([0n, 70n * K, 80n * K])
		await finalize(game, NO)

		const winners = await e2e.localLeaves(game, NO)
		expect(winners.length).toBe(2)
		const entitlement = winners.reduce((sum, leaf) => sum + expectedWinningClaim(leaf.amount, leaf.cumulative, median(balances), balances[NO]).payout, 0n)
		expect(entitlement).toBeGreaterThan(80n * K)
		expect(
			await e2e.claimLocal(
				r3,
				source,
				NO,
				winners.map(leaf => leaf.localIndex),
				r3.account.address,
			),
		).toBe(entitlement)
		// Every winner was paid in full, so settlement left no confiscated principal to sweep.
		expect(await e2e.gameBalance(game)).toBe(0n)
	})

	test('an ordinary game pays its entitlement when REP is burned after its last deposit', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.deposit(r2, source, YES, 70n * K)
		await e2e.deposit(r3, source, NO, 50n * K)
		const game = await e2e.gameOf(source)
		const balances = await e2e.balances(game)
		await finalize(game, YES)

		await burnUntilBelow(U0, [fixture.other(), r4, r5, r6, r3], await nonDecisionOf(game))
		await writeContractAndWait(owner, () => owner.writeContract({ ...e2e.game(game), functionName: 'settleOrdinaryGame', gas: BRANCH_GAS }))
		const winner = firstLeaf(await e2e.localLeaves(game, YES))
		const entitlement = expectedWinningClaim(winner.amount, winner.cumulative, median(balances), balances[YES]).payout
		expect(entitlement).toBeGreaterThan(winner.amount)
		expect(await e2e.claimLocal(r2, source, YES, [winner.localIndex], winner.depositor)).toBe(entitlement)
	})

	test('#1866: burning non-chooser backing at branch start does not cut the inherited winner', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		// Passive providers pledge a majority of supply with the minimum commitment and never choose a branch.
		for (const [provider, keep] of [
			[fixture.other(), 0n],
			[r2, 70n * K],
			[r3, 50n * K],
			[r4, 40n * K],
			[r5, 0n],
		] as const) {
			await fixture.deposit((await e2e.rep(U0, provider.account.address)) - keep, provider)
			await fixture.authorize(unit, provider)
		}
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.deposit(r2, source, YES, 70n * K)
		await e2e.deposit(r3, source, NO, 50n * K)
		await e2e.deposit(r4, source, INVALID, 40n * K)
		const game0 = await e2e.gameOf(source)
		const balances = await e2e.balances(game0)
		await e2e.forkOn(r6, U0, await e2e.unrelatedQuestion('non-chooser backing burn'))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const child = await e2e.materialize(source, A)
		// The coordinator burned the non-chooser backing in A through Zoltar.
		expect(await forkThreshold(A)).toBeLessThan(await nonDecisionOf(child.game))
		await finalize(child.game, YES)

		const inherited = await e2e.lineageLeaves([game0], YES)
		const winner = firstLeaf(inherited)
		const entitlement = expectedWinningClaim(winner.amount, winner.cumulative, median(balances), balances[YES]).payout
		expect(entitlement).toBe(100n * K)
		expect(await e2e.claimInherited(r6, child.pool, YES, inherited, [winner])).toBe(entitlement)
	})

	test("#1866: another pool's deferred branch start does not cut a running ordinary game", async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		// A second pool holds a majority of supply as frozen backing that nobody steers into A.
		const secondPool = await fixture.deploySecurityPool()
		await fixture.register(base.questionId, secondPool)
		await fixture.refreshPrice(base.questionId, unit, secondPool)
		for (const [provider, keep] of [
			[fixture.other(), 0n],
			[r3, 100n * K],
			[r4, 0n],
			[r5, 0n],
			[r6, 600n * K],
		] as const) {
			await fixture.deposit((await e2e.rep(U0, provider.account.address)) - keep, provider, secondPool)
			await fixture.authorize(unit, provider, secondPool)
		}
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.forkOn(r6, U0, await e2e.unrelatedQuestion('deferred second-pool branch start'))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const child = await e2e.materialize(source, A)
		for (const holder of [r2, r3]) await e2e.migrateWalletRep(holder, U0, await e2e.rep(U0, holder.account.address), [YES])
		expect(await e2e.deposit(r2, child.pool, YES, 100n * K)).toBe(100n * K)
		expect(await e2e.deposit(r3, child.pool, NO, 50n * K)).toBe(50n * K)
		const game = await e2e.gameOf(child.pool)
		const nonDecision = await nonDecisionOf(game)
		expect(await forkThreshold(A)).toBeGreaterThanOrEqual(nonDecision)

		// Anyone starts the second pool's branch into A long after A went live.
		const coordinator = { abi: coordinatorArtifact.abi, address: await owner.readContract({ abi: securityPoolArtifact.abi, address: secondPool, functionName: 'forkController' }) }
		await writeContractAndWait(r6, () => r6.writeContract({ ...coordinator, functionName: 'freeze', args: [U0], gas: BRANCH_GAS }))
		await writeContractAndWait(r6, () => r6.writeContract({ ...coordinator, functionName: 'prepareBranch', args: [U0, BigInt(YES)], gas: BRANCH_GAS }))
		await writeContractAndWait(r6, () => r6.writeContract({ ...coordinator, functionName: 'startBranch', args: [U0, BigInt(YES)], gas: BRANCH_GAS }))
		expect(await forkThreshold(A)).toBeLessThan(nonDecision)

		expect(await e2e.deposit(r2, child.pool, YES, 10n * K)).toBe(10n * K)
		const balances = await e2e.balances(game)
		expect(balances).toEqual([0n, 110n * K, 50n * K])
		await finalize(game, YES)
		const winners = await e2e.localLeaves(game, YES)
		const entitlement = winners.reduce((sum, leaf) => sum + expectedWinningClaim(leaf.amount, leaf.cumulative, median(balances), balances[YES]).payout, 0n)
		expect(entitlement).toBe(140n * K)
		expect(
			await e2e.claimLocal(
				r2,
				child.pool,
				YES,
				winners.map(leaf => leaf.localIndex),
				r2.account.address,
			),
		).toBe(entitlement)
	})

	test('an own-question fork after a majority burn pays every winner in full and sweeps the residual', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const N = await owner.readContract({ ...e2e.zoltar(), functionName: 'getNonDecisionThresholdAttoRep', args: [U0] })
		await e2e.deposit(r2, source, YES, N)
		await e2e.deposit(r3, source, NO, N / 2n)
		const game0 = await e2e.gameOf(source)
		await burnUntilBelow(U0, [fixture.other(), r4, r5, r6, owner], await nonDecisionOf(game0))
		await e2e.deposit(r3, source, NO, N - N / 2n)
		const balances = await e2e.balances(game0)
		expect(balances).toEqual([0n, N, N])
		await writeContractAndWait(r6, () => r6.writeContract({ ...e2e.forker(), functionName: 'forkZoltarWithOwnEscalationGame', args: [source], gas: BRANCH_GAS }))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const child = await e2e.materialize(source, A)
		expect(await owner.readContract({ ...e2e.game(child.game), functionName: 'winnerHaircutPaidByFork' })).toBe(true)
		await finalize(child.game, YES)

		const leaves = await e2e.lineageLeaves([game0], YES)
		const { paid } = await e2e.claimEveryWinner(r6, child.pool, YES, leaves, median(balances), balances[YES])
		const winner = firstLeaf(leaves)
		expect(paid).toBe(expectedWinningClaim(winner.amount, winner.cumulative, median(balances), balances[YES]).payout)
		// The fork charged a haircut at the lowered threshold; the sweep burns what remains of the escrow.
		expect(await e2e.gameBalance(child.game)).toBeGreaterThan(0n)
		const supplyBefore = await e2e.supply(A)
		const residual = await e2e.gameBalance(child.game)
		await e2e.sweep(r6, child.game)
		expect(await e2e.gameBalance(child.game)).toBe(0n)
		expect(supplyBefore - (await e2e.supply(A))).toBe(residual)
	})
})
