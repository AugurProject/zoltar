import { describe, expect, test } from 'bun:test'
import { zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact } from '../types/contractArtifact'
import { writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { BRANCH_GAS, createE2E, expectedWinningClaim, INVALID, median, NO, NONE, OUTCOMES, YES, type CarryLeaf } from './auditE2EHarness'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

const K = 1_000n * unit

// Audit pass 4, target 1: carried claims three fork generations deep, with nine and six carried
// deposits read from three ancestor games, misdirected claims, replays, and exact REP conservation
// in both great-grandchildren.
describe('audit4: carried claims three generations deep', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)
	type Plan = readonly (readonly [WriteClient, number, bigint])[]

	test('nine carried leaves from three ancestor games settle exactly once and conserve REP', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		const [r2, r3, r4, r5, r6] = [e2e.account(2), e2e.account(3), e2e.account(4), e2e.account(5), e2e.account(6)]
		const reporters = [r2, r3, r4, r5]
		await fixture.prepare()
		await fixture.mint(10n * unit)
		const ledger = await e2e.reporterLedger()
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const run = async (pool: Address, plan: Plan) => {
			let total = 0n
			for (const [sender, outcome, amount] of plan) {
				expect(await e2e.deposit(sender, pool, outcome, amount)).toBe(amount)
				total += amount
			}
			return total
		}
		/** Moves the whole wallet into the chosen branches of a forked universe. */
		const migrateAll = async (sender: WriteClient, universe: bigint, outcomes: number[]) => {
			const balance = await e2e.rep(universe, sender.account.address)
			if (balance > 0n) await e2e.migrateWalletRep(sender, universe, balance, outcomes)
		}
		const final = (game: Address) => owner.readContract({ ...e2e.game(game), functionName: 'getFinalQuestionResolution' })
		const endOf = (game: Address) => owner.readContract({ ...e2e.game(game), functionName: 'getEscalationGameEndDate' })
		/** Fork `universe` on an unrelated question right away, while `game` is still undecided. */
		const forkEarly = async (sender: WriteClient, universe: bigint, game: Address, title: string) => {
			expect(await base.mockWindow.getTime()).toBeLessThan(await endOf(game))
			await e2e.forkOn(sender, universe, await e2e.unrelatedQuestion(title))
			expect(await final(game)).toBe(NONE)
		}

		// ---- generation 0: nine local deposits ----
		let backing = await run(source, [
			[r2, YES, 30n * K],
			[r3, NO, 25n * K],
			[r3, YES, 40n * K],
			[r5, NO, 25n * K],
			[r4, INVALID, 5n * K],
			[r4, YES, 10n * K],
			[r6, NO, 12n * K],
			[r5, INVALID, 6n * K],
			[r2, YES, 15n * K],
		])
		const game0 = await e2e.gameOf(source)
		// The 11k minimum balance already left reporter custody as ordinary surplus.
		backing -= 11n * K
		expect(await e2e.gameBalance(game0)).toBe(backing)
		await e2e.forkOn(r6, U0, await e2e.unrelatedQuestion('audit4 deep carry: fork zero'))
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		const childA = await e2e.materialize(source, A)
		for (const reporter of [...reporters, r6]) await migrateAll(reporter, U0, [YES])

		// ---- generation 1 ----
		backing += await run(childA.pool, [
			[r5, NO, 40n * K],
			[r6, NO, 13n * K],
			[r2, YES, 30n * K],
			[r4, YES, 20n * K],
			[r3, YES, 11n * K],
			[r4, INVALID, 7n * K],
		])
		expect(await e2e.gameBalance(childA.game)).toBe(backing)
		await forkEarly(r2, A, childA.game, 'audit4 deep carry: fork one')
		await e2e.choose(owner, A, YES)
		const AA = await e2e.activateBranch(A, YES)
		const childAA = await e2e.materialize(childA.pool, AA)
		for (const reporter of [...reporters, r6]) await migrateAll(reporter, A, [YES])

		// ---- generation 2 ----
		backing += await run(childAA.pool, [
			[r2, YES, 14n * K],
			[r5, NO, 21n * K],
			[r3, YES, 16n * K],
		])
		expect(await e2e.balances(childAA.game)).toEqual([18n * K, 186n * K, 136n * K])
		expect(await e2e.gameBalance(childAA.game)).toBe(backing)
		await forkEarly(r3, AA, childAA.game, 'audit4 deep carry: fork two')
		await e2e.choose(owner, AA, YES)
		const AAA = await e2e.activateBranch(AA, YES)
		const AAB = await e2e.activateBranch(AA, NO)
		const childAAA = await e2e.materialize(childAA.pool, AAA)
		const childAAB = await e2e.materialize(childAA.pool, AAB)
		for (const child of [childAAA, childAAB]) {
			expect(await e2e.gameBalance(child.game)).toBe(backing)
			expect(await e2e.balances(child.game)).toEqual([18n * K, 186n * K, 136n * K])
		}
		expect(await e2e.rep(AAA, ledger)).toBe(backing)
		expect(await e2e.rep(AAB, ledger)).toBe(backing)

		// ---- generation 3: one more Yes report in AAA, a flip to No in AAB ----
		await e2e.migrateWalletRep(r4, AA, 17n * K, [YES])
		await e2e.migrateWalletRep(r5, AA, 60n * K, [NO])
		const backingAAA = backing + (await run(childAAA.pool, [[r4, YES, 17n * K]]))
		const backingAAB = backing + (await run(childAAB.pool, [[r5, NO, 60n * K]]))
		const endAAA = await endOf(childAAA.game)
		const endAAB = await endOf(childAAB.game)
		await base.mockWindow.setTime((endAAA > endAAB ? endAAA : endAAB) + 1n)
		expect(await final(childAAA.game)).toBe(BigInt(YES))
		expect(await final(childAAB.game)).toBe(BigInt(NO))

		const lineage = [game0, childA.game, childAA.game]
		const snapshot = { [INVALID]: await e2e.lineageLeaves(lineage, INVALID), [YES]: await e2e.lineageLeaves(lineage, YES), [NO]: await e2e.lineageLeaves(lineage, NO) }
		expect(snapshot[YES].map(leaf => leaf.game)).toEqual([game0, game0, game0, game0, childA.game, childA.game, childA.game, childAA.game, childAA.game])
		expect(snapshot[NO].length).toBe(6)
		expect(snapshot[INVALID].length).toBe(3)
		// The installed carry is the lineage's nine Yes deposits; AAA's own report is local.
		const stateYes = await owner.readContract({ ...e2e.game(childAAA.game), functionName: 'getOutcomeState', args: [YES] })
		expect(stateYes.inheritedUnresolvedTotalAttoRep).toBe(snapshot[YES].reduce((sum, leaf) => sum + leaf.amount, 0n))
		expect(stateYes.depositCount).toBe(1n)
		expect(await owner.readContract({ ...e2e.game(childAAA.game), functionName: 'sourceGame' })).toBe(childAA.game)

		// ---- misdirected claims in AAA ----
		const yes = snapshot[YES]
		const leafAt = (leaves: readonly CarryLeaf[], index: number) => {
			const leaf = leaves[index]
			if (leaf === undefined) throw new Error(`Missing leaf ${index}`)
			return leaf
		}
		type Claim = ReturnType<typeof e2e.claimFor>
		const simulate = (pool: Address, outcome: number, claims: readonly Claim[]) => owner.simulateContract({ abi: poolArtifact.abi, address: pool, functionName: 'withdrawForkedEscalationDeposits', args: [outcome, [...claims]], gas: BRANCH_GAS })
		const origin = e2e.claimFor(leafAt(yes, 0))
		const middle = e2e.claimFor(leafAt(yes, 5))
		const latest = e2e.claimFor(leafAt(yes, 8))
		expect([origin.originGame, middle.originGame, latest.originGame]).toEqual([game0, childA.game, childAA.game])
		for (const claim of [origin, middle, latest]) await simulate(childAAA.pool, YES, [claim])
		const misdirected: readonly (readonly [string, Claim, string])[] = [
			['index past the origin game list', { originGame: game0, depositIndex: 4n }, 'Bad deposit index'],
			['index past the latest ancestor list', { originGame: childAA.game, depositIndex: 2n }, 'Bad deposit index'],
			['own local deposit', { originGame: childAAA.game, depositIndex: 0n }, 'Not a carried game'],
			['sibling branch game', { originGame: childAAB.game, depositIndex: 0n }, 'Not a carried game'],
			['question ledger instead of a game', { originGame: source, depositIndex: 0n }, 'Not a carried game'],
			['zero address', { originGame: zeroAddress, depositIndex: 0n }, 'Not a carried game'],
		]
		for (const [label, claim, reason] of misdirected) await expect(simulate(childAAA.pool, YES, [claim]), label).rejects.toThrow(reason)
		// The same deposit twice in one transaction: the second claim meets the consumed id.
		await expect(simulate(childAAA.pool, YES, [origin, origin])).rejects.toThrow('Deposit settled')
		// Losing outcomes never pay, here or in the sibling.
		for (const outcome of OUTCOMES) {
			if (outcome !== YES) await expect(simulate(childAAA.pool, outcome, [e2e.claimFor(leafAt(snapshot[outcome], 0))])).rejects.toThrow('Not winning outcome')
			if (outcome !== NO) await expect(simulate(childAAB.pool, outcome, [e2e.claimFor(leafAt(snapshot[outcome], 0))])).rejects.toThrow('Not winning outcome')
		}
		// Nothing is payable in any interrupted ancestor.
		for (const pool of [source, childA.pool, childAA.pool]) {
			await expect(owner.simulateContract({ abi: poolArtifact.abi, address: pool, functionName: 'withdrawFromEscalationGame', args: [YES, [0n]] })).rejects.toThrow()
			await expect(simulate(pool, YES, [origin])).rejects.toThrow()
		}

		// ---- settle AAA: nine carried claims, one local claim, exact conservation ----
		const gas: bigint[] = []
		const settle = async (child: { pool: Address; game: Address; universe: bigint }, outcome: (typeof OUTCOMES)[number], startingBacking: bigint) => {
			const balances = await e2e.balances(child.game)
			const binding = median(balances)
			const winning = balances[outcome]
			if (winning === undefined) throw new Error('Missing balance')
			const supplyBefore = await e2e.supply(child.universe)
			let paid = 0n
			let burn = 0n
			const leaves = snapshot[outcome]
			if (leaves === undefined) throw new Error('Missing leaves')
			// Newest first, one transaction per claim; consumed ids reject every replay.
			for (const leaf of [...leaves].reverse()) {
				const expected = expectedWinningClaim(leaf.amount, leaf.cumulative, binding, winning)
				const before = await e2e.rep(child.universe, leaf.depositor)
				const claim = e2e.claimFor(leaf)
				const hash = await writeContractAndWait(r6, () => r6.writeContract({ abi: poolArtifact.abi, address: child.pool, functionName: 'withdrawForkedEscalationDeposits', args: [outcome, [claim]], gas: BRANCH_GAS }))
				gas.push((await r6.getTransactionReceipt({ hash })).gasUsed)
				expect(await owner.readContract({ ...e2e.game(child.game), functionName: 'isConsumed', args: [leaf.depositId] })).toBe(true)
				expect((await e2e.rep(child.universe, leaf.depositor)) - before).toBe(expected.payout)
				paid += expected.payout
				burn += expected.burn
				expect(await e2e.gameBalance(child.game)).toBe(startingBacking - paid - burn)
				// Replaying the same claim meets the consumed id.
				await expect(simulate(child.pool, outcome, [claim])).rejects.toThrow('Deposit settled')
			}
			for (const leaf of await e2e.localLeaves(child.game, outcome)) {
				const expected = expectedWinningClaim(leaf.amount, leaf.cumulative, binding, winning)
				expect(await e2e.claimLocal(r6, child.pool, outcome, [leaf.localIndex], leaf.depositor)).toBe(expected.payout)
				paid += expected.payout
				burn += expected.burn
			}
			// Losing local principal settles for nothing before the terminal sweep.
			for (const losing of OUTCOMES) {
				if (losing === outcome) continue
				for (const leaf of await e2e.localLeaves(child.game, losing)) expect(await e2e.claimLocal(r6, child.pool, losing, [leaf.localIndex], leaf.depositor)).toBe(0n)
			}
			const residual = await e2e.gameBalance(child.game)
			expect(residual).toBe(startingBacking - paid - burn)
			expect(supplyBefore - (await e2e.supply(child.universe))).toBe(burn)
			// Winners receive principal plus at most three fifths of binding capital; two fifths burn.
			expect(paid).toBeLessThanOrEqual(winning + (binding * 3n) / 5n)
			expect(winning + (binding * 3n) / 5n - paid).toBeLessThanOrEqual(BigInt(leaves.length) + 1n)
			expect(burn).toBeLessThanOrEqual((binding * 2n) / 5n)
			// The residual is exactly the losing-minimum growth since the origin (18k - 11k) plus rounding dust.
			expect(residual - 7n * K).toBeLessThanOrEqual(2n * (BigInt(leaves.length) + 1n))
			expect(residual).toBeGreaterThanOrEqual(7n * K)
			await e2e.sweep(r6, child.game)
			expect(await e2e.gameBalance(child.game)).toBe(0n)
			expect(await e2e.rep(child.universe, ledger)).toBe(0n)
			expect(await e2e.rep(child.universe, child.pool)).toBe(0n)
			expect(supplyBefore - (await e2e.supply(child.universe))).toBe(burn + residual)
			expect(await owner.readContract({ ...e2e.game(child.game), functionName: 'getDisputeBackingAttoRep' })).toBe(0n)
			return { paid, burn, residual }
		}
		const settledAAA = await settle(childAAA, YES, backingAAA)
		// Consumption is recorded per continuation: AAA's claim of a generation-zero deposit leaves the sibling untouched.
		expect(await owner.readContract({ ...e2e.game(childAAB.game), functionName: 'isConsumed', args: [leafAt(yes, 0).depositId] })).toBe(false)
		expect(await owner.readContract({ ...e2e.game(childAAA.game), functionName: 'isConsumed', args: [leafAt(yes, 0).depositId] })).toBe(true)
		const settledAAB = await settle(childAAB, NO, backingAAB)
		expect(settledAAA.paid + settledAAA.burn + settledAAA.residual).toBe(backingAAA)
		expect(settledAAB.paid + settledAAB.burn + settledAAB.residual).toBe(backingAAB)
		// A carried claim walks at most two source pointers here and reads one ancestor deposit.
		const highest = gas.reduce((max, used) => (used > max ? used : max), 0n)
		console.log(`audit4 three-generation carried claim gas: ${gas.join(', ')}`)
		expect(highest).toBeLessThan(800_000n)
		// No ancestor universe retains reporter REP.
		for (const universe of [U0, A, AA]) expect(await e2e.rep(universe, ledger)).toBe(0n)
	})
})
