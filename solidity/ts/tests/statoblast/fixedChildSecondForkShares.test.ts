import { describe, expect, test } from 'bun:test'
import { statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact } from '../../types/contractArtifact'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { BRANCH_GAS, createE2E, NO, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const HOUR = DAY / 24n
const minted = 10n * unit
const OPERATIONAL = 0n

// #1809: the fork question is final in the fixed-outcome child C from its branch activation,
// so a second fork of C, before or after that activation, never locks its holders out:
// they redeem in C, and reporters who backed C's outcome are paid there.
describe('Statoblast: fork-question shares through a second fork of a fixed-outcome child', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	type Scenario = {
		reports: boolean
		/** Seconds after the origin's recapitalization deadline that C is activated. */
		activationDelay: bigint
		/** Second fork time relative to C's activation; undefined forks one week after the origin's recapitalization deadline. */
		forkOffset?: bigint
		/** Materialize Q in C and migrate into it before C forks (the normal path). */
		migrateBeforeFork: boolean
		/** Leave Q's child ledger in C prepared but not materialized when C forks. */
		unmaterialized?: boolean
	}

	const run = async ({ reports, activationDelay, forkOffset, migrateBeforeFork, unmaterialized = false }: Scenario) => {
		const owner = fixture.owner()
		const trader = fixture.other()
		const reporter = e2e.account(6)
		const { base } = fixture
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		await fixture.prepare()
		await fixture.mint(minted)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		if (reports) {
			await e2e.deposit(owner, source, YES, 150n * unit)
			await e2e.deposit(reporter, source, NO, 100n * unit)
		}
		await e2e.forkOn(reporter, U0, base.questionId)
		await e2e.choose(owner, U0, YES)
		const recapitalization = await owner.readContract({ ...(await e2e.coordinator()), functionName: 'getForkRecapitalizationDeadline', args: [U0] })
		await e2e.startBranch(U0, YES)
		await base.mockWindow.setTime(recapitalization + activationDelay)
		const C = await e2e.finalizeBranch(U0, YES)
		const activation = await e2e.activationTime(C)
		await e2e.migrateWalletRep(reporter, U0, 700_000n * unit, [YES])
		if (unmaterialized) {
			await writeContractAndWait(owner, () => owner.writeContract({ ...e2e.forker(), functionName: 'materialize', args: [source, C, false], gas: BRANCH_GAS }))
			// Preparation in the live universe C activates the question at once, so none is left unmaterialized when C forks.
			expect(await owner.readContract({ abi: poolArtifact.abi, address: await e2e.poolOf(base.questionId, C), functionName: 'systemState' })).toBe(OPERATIONAL)
			await e2e.migrateShares(trader, U0, YES, [YES])
		} else if (migrateBeforeFork) {
			const fixed = await e2e.materialize(source, C)
			await e2e.migrateShares(trader, U0, YES, [YES])
			// A question an ancestor fork fixed can be carried by a later fork, never fork the universe itself.
			if (reports) await expect(reporter.simulateContract({ ...e2e.forker(), functionName: 'forkZoltarWithOwnEscalationGame', args: [fixed.pool] })).rejects.toThrow('Forked')
		}
		const target = forkOffset === undefined ? recapitalization + 7n * DAY + 60n : activation + forkOffset
		const unrelated = await e2e.unrelatedQuestion('Second fork of a fixed-outcome child')
		await approveToken(reporter, getRepTokenAddress(C), getZoltarAddress())
		// The warp mines a block at its timestamp, so the fork that follows lands one second later, at `target`.
		await base.mockWindow.setTime(target - 1n)
		await forkUniverse(reporter, C, unrelated)
		const fork1 = await e2e.forkTime(C)
		expect(fork1).toBe(target)
		await e2e.choose(owner, C, YES)
		const G = await e2e.activateBranch(C, YES)
		if (!migrateBeforeFork && !unmaterialized) await e2e.migrateShares(trader, U0, YES, [YES])
		return { trader, C, G, reports, materialized: migrateBeforeFork && !unmaterialized }
	}

	/** C pays the trader's 10 ETH long after every deadline and empties its Q liability; the grandchild owes nothing on Q. */
	const expectFullPayout = async ({ trader, C, G, reports, materialized }: { trader: WriteClient; C: bigint; G: bigint; reports: boolean; materialized: boolean }) => {
		const { base } = fixture
		const source = fixture.poolFor(base.questionId).questionLedger
		if (!materialized) await e2e.materialize(source, C)
		const C_Q = await e2e.poolOf(base.questionId, C)
		// The question was final in C at activation, so its shares never move on to G.
		await expect(e2e.migrateShares(trader, C, YES, [YES])).rejects.toThrow()
		await base.mockWindow.setTime((await base.mockWindow.getTime()) + 400n * DAY)
		const paid = await e2e.redeemShares(trader, C_Q)
		expect(paid.cash).toBe(minted)
		expect(await e2e.shareBalance(trader.account.address, C, YES)).toBe(0n)
		const [claim] = await e2e.bookQuestion(C, base.questionId)
		expect(claim.outcomeSupplyAttoShares).toBe(0n)
		expect(await e2e.shareBalance(trader.account.address, G, YES)).toBe(0n)
		if (!reports) return
		// The Yes reporter's carried deposit is paid in C as well.
		const leaves = await e2e.lineageLeaves([await e2e.gameOf(source)], YES)
		const owner = fixture.owner()
		const mine = leaves.filter(leaf => leaf.depositor === owner.account.address)
		expect(await e2e.claimInherited(owner, C_Q, YES, mine)).toBeGreaterThan(0n)
	}

	test('#1809 reproduction: shares migrated into a late child pay there after its second fork', async () => {
		await expectFullPayout(await run({ reports: false, activationDelay: 97n * HOUR, migrateBeforeFork: true }))
	})

	test.each([
		{ reports: false, activationDelay: 0n },
		{ reports: false, activationDelay: 96n * HOUR },
		{ reports: true, activationDelay: 97n * HOUR },
	])('pays in C when C is activated $activationDelay s after the recap deadline (reports: $reports)', async ({ reports, activationDelay }) => {
		await expectFullPayout(await run({ reports, activationDelay, migrateBeforeFork: true }))
	})

	test.each([
		{ reports: false, forkOffset: 60n },
		{ reports: false, forkOffset: 3n * DAY },
		{ reports: true, forkOffset: 60n },
		{ reports: true, forkOffset: 3n * DAY },
	])('a second fork $forkOffset s after activation still pays in C (reports: $reports)', async ({ reports, forkOffset }) => {
		await expectFullPayout(await run({ reports, activationDelay: 5n * DAY, forkOffset, migrateBeforeFork: true }))
	})

	test.each([{ reports: false }, { reports: true }])('shares first migrated after the second fork still pay in C (reports: $reports)', async ({ reports }) => {
		await expectFullPayout(await run({ reports, activationDelay: 97n * HOUR, migrateBeforeFork: false }))
	})

	test.each([
		{ during: 'choice', reports: false },
		{ during: 'choice', reports: true },
		{ during: 'recapitalization', reports: false },
		{ during: 'recapitalization', reports: true },
	])('C forked during the origin $during phase, before its branch activates, pays fork-question claims in C (reports: $reports)', async ({ during, reports }) => {
		const owner = fixture.owner()
		const trader = fixture.other()
		const reporter = e2e.account(6)
		const { base } = fixture
		const U0 = base.genesisUniverse
		await fixture.prepare()
		await fixture.mint(minted)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		if (reports) {
			const source = fixture.poolFor(base.questionId).questionLedger
			await e2e.deposit(owner, source, YES, 150n * unit)
			await e2e.deposit(reporter, source, NO, 100n * unit)
		}
		const fork0 = await e2e.forkOn(reporter, U0, base.questionId)
		await e2e.choose(owner, U0, YES)
		const C = getChildUniverseId(U0, YES)
		await e2e.migrateWalletRep(reporter, U0, 700_000n * unit, [YES])
		if (during === 'recapitalization') await e2e.startBranch(U0, YES)
		else await base.mockWindow.setTime(fork0 + DAY)
		await e2e.forkOn(reporter, C, await e2e.unrelatedQuestion(`Fork of C during the origin ${during} phase`))
		await e2e.finalizeBranch(U0, YES)
		// C never runs, yet nothing waits on its descendants: the grandchild is neither chosen nor activated.
		await e2e.migrateShares(trader, U0, YES, [YES])
		await expectFullPayout({ trader, C, G: getChildUniverseId(C, YES), reports, materialized: false })
	})

	test('a child prepared before C forks is already active and still pays its shares in C', async () => {
		await expectFullPayout(await run({ reports: true, activationDelay: 97n * HOUR, migrateBeforeFork: false, unmaterialized: true }))
	})
})
