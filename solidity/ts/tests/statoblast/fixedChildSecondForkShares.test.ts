import { describe, expect, test } from 'bun:test'
import { statoblast_QuestionLedger_QuestionLedger as poolArtifact } from '../../types/contractArtifact'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { approveToken } from '../../testSupport/simulator/utils/utilities'
import { BRANCH_GAS, createE2E, NO, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const HOUR = DAY / 24n
const minted = 10n * unit
const FORK_MIGRATION = 2n

// #1809: a fixed-outcome child C whose branch was activated late can fork again
// before the inherited outcome is final there. Its holders must then carry their
// shares into the grandchild instead of being locked out of both universes.
describe('Statoblast: fork-question shares through a second fork of a fixed-outcome child', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	type Scenario = {
		reports: boolean
		/** Seconds after the origin's recapitalization deadline that C is activated. */
		activationDelay: bigint
		/** Second fork time relative to C's fixed deadline; undefined forks at C's earliest fork time. */
		forkOffset?: bigint
		/** Materialize Q in C and migrate into it before C forks (the normal path). */
		migrateBeforeFork: boolean
		/** Leave Q's continuation in C half installed when C forks. */
		halfInstalled?: boolean
		/** Whether C's second fork lands at or before Q's fixed deadline in C. */
		interrupts: boolean
	}

	const run = async ({ reports, activationDelay, forkOffset, migrateBeforeFork, halfInstalled = false, interrupts }: Scenario) => {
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
		const recapitalization = await owner.readContract({ ...e2e.zoltar(), functionName: 'getForkRecapitalizationDeadline', args: [U0] })
		await e2e.startBranch(U0, YES)
		await base.mockWindow.setTime(recapitalization + activationDelay)
		const C = await e2e.finalizeBranch(U0, YES)
		const fixedEnd = (await e2e.activationTime(C)) + 3n * DAY
		await e2e.migrateWalletRep(reporter, U0, 700_000n * unit, [YES])
		if (halfInstalled) {
			for (let step = 0; step < 2; step++) await writeContractAndWait(owner, () => owner.writeContract({ ...e2e.forker(), functionName: 'materializeSecurityPoolQuestion', args: [source, C], gas: BRANCH_GAS }))
			expect(await owner.readContract({ abi: poolArtifact.abi, address: await e2e.poolOf(base.questionId, C), functionName: 'systemState' })).toBe(FORK_MIGRATION)
			await e2e.migrateShares(trader, U0, YES, [YES])
		} else if (migrateBeforeFork) {
			const fixed = await e2e.materialize(source, C)
			await e2e.migrateShares(trader, U0, YES, [YES])
			// A question an ancestor fork fixed can be carried by a later fork, never fork the universe itself.
			if (reports) await expect(reporter.simulateContract({ ...e2e.forker(), functionName: 'forkZoltarWithOwnEscalationGame', args: [fixed.pool] })).rejects.toThrow('Forked')
		}
		const earliest = await owner.readContract({ ...e2e.zoltar(), functionName: 'getEarliestForkTime', args: [C] })
		const target = forkOffset === undefined ? earliest + 60n : fixedEnd + forkOffset
		if (target < earliest) throw new Error('Scenario forks C before its earliest fork time')
		const unrelated = await e2e.unrelatedQuestion('Second fork of a fixed-outcome child')
		await approveToken(reporter, getRepTokenAddress(C), getZoltarAddress())
		// The warp mines a block at its timestamp, so the fork that follows lands one second later, at `target`.
		await base.mockWindow.setTime(target - 1n)
		await forkUniverse(reporter, C, unrelated)
		const fork1 = await e2e.forkTime(C)
		expect(fork1).toBe(target)
		expect(fork1 <= fixedEnd).toBe(interrupts)
		await e2e.choose(owner, C, YES)
		const G = await e2e.activateBranch(C, YES)
		if (!migrateBeforeFork && !halfInstalled) await e2e.migrateShares(trader, U0, YES, [YES])
		return { owner, trader, U0, C, G, fixedEnd, fork1 }
	}

	/** Pays the trader's 10 ETH in exactly one universe, long after every deadline, and empties that book's Q liability. */
	const expectFullPayout = async ({ trader, C, G, fixedEnd, fork1 }: Awaited<ReturnType<typeof run>>) => {
		const { base } = fixture
		const interrupted = fork1 <= fixedEnd
		const C_Q = await e2e.poolOf(base.questionId, C)
		if (interrupted) {
			// The question was not final in C, so its holders continue into G.
			await expect(trader.simulateContract({ abi: poolArtifact.abi, address: C_Q, functionName: 'redeemShares', args: [] })).rejects.toThrow()
			await e2e.migrateShares(trader, C, YES, [YES])
			// Migration installs at most one continuation carry outcome; anyone finishes the rest.
			await e2e.materialize(C_Q, G)
		}
		await base.mockWindow.setTime((await base.mockWindow.getTime()) + 400n * DAY)
		const payoutUniverse = interrupted ? G : C
		const pool = await e2e.poolOf(base.questionId, payoutUniverse)
		const paid = await e2e.redeemShares(trader, pool)
		expect(paid.cash).toBe(minted)
		expect(await e2e.shareBalance(trader.account.address, payoutUniverse, YES)).toBe(0n)
		const [claim] = await e2e.bookQuestion(payoutUniverse, base.questionId)
		expect(claim.outcomeSupplyAttoShares).toBe(0n)
	}

	test('#1809 reproduction: shares migrated into a late child are not locked by its second fork', async () => {
		await expectFullPayout(await run({ reports: false, activationDelay: 97n * HOUR, migrateBeforeFork: true, interrupts: true }))
	})

	test.each([
		{ reports: false, activationDelay: 0n, interrupts: false },
		{ reports: false, activationDelay: 96n * HOUR, interrupts: false },
		{ reports: true, activationDelay: 97n * HOUR, interrupts: true },
	])('pays through the right universe when C is activated $activationDelay s after the recap deadline (reports: $reports, interrupts: $interrupts)', async ({ reports, activationDelay, interrupts }) => {
		await expectFullPayout(await run({ reports, activationDelay, migrateBeforeFork: true, interrupts }))
	})

	test.each([
		{ reports: false, forkOffset: -1n },
		{ reports: false, forkOffset: 0n },
		{ reports: false, forkOffset: 1n },
		{ reports: true, forkOffset: -1n },
		{ reports: true, forkOffset: 0n },
		{ reports: true, forkOffset: 1n },
	])('a second fork $forkOffset s from the fixed deadline leaves exactly one exit (reports: $reports)', async ({ reports, forkOffset }) => {
		await expectFullPayout(await run({ reports, activationDelay: 5n * DAY, forkOffset, migrateBeforeFork: true, interrupts: forkOffset <= 0n }))
	})

	test.each([{ reports: false }, { reports: true }])('shares first migrated after the second fork still pay in the grandchild (reports: $reports)', async ({ reports }) => {
		await expectFullPayout(await run({ reports, activationDelay: 97n * HOUR, migrateBeforeFork: false, interrupts: true }))
	})

	test('a continuation left half installed when C forks still carries its shares into the grandchild', async () => {
		await expectFullPayout(await run({ reports: true, activationDelay: 97n * HOUR, migrateBeforeFork: false, halfInstalled: true, interrupts: true }))
	})
})
