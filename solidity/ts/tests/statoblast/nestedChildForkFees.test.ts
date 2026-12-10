import { describe, expect, test } from 'bun:test'
import {
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { manipulatePriceOracle } from '../../testSupport/simulator/utils/contracts/statoblastTestUtils'
import { getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { createE2E, NO, WEEK, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

// The other nested fork tests run without fees. Here the holding fee is live, so the fee clock,
// the paused fork phases and the cash each book carries are checked across two forks in a row.
describe('nested child fork with holding fees', () => {
	const fixture = useSecurityPoolFixture()
	const e2e = createE2E(fixture)

	test('no fee accrues through a child forked before it activated, and fees resume on native time in the grandchild', async () => {
		const { base } = fixture
		const owner = e2e.owner()
		const forker = e2e.account(5)
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		await fixture.prepare()
		await fixture.mint(10n * unit)
		// The question keeps trading, so its holding fee stream is live when an unrelated question forks the origin.
		await base.mockWindow.advanceTime(DAY)
		const forkThreshold = await owner.readContract({ ...e2e.zoltar(), functionName: 'getForkThresholdAttoRep', args: [U0] })
		const fork0 = await e2e.forkOn(e2e.account(6), U0, await e2e.unrelatedQuestion('nested fee fork: parent fork'))
		await e2e.choose(owner, U0, YES)
		const A = getChildUniverseId(U0, YES)
		const target = await e2e.coordinator()
		const settlement = { abi: settlementArtifact.abi, address: await e2e.settlement() }
		const feeTimestamp = (universe: bigint) => owner.readContract({ ...settlement, functionName: 'feeTimestamp', args: [universe] })
		const bookCash = async (universe: bigint) => (await e2e.bookTotals(universe))[0]
		const [, , sealedCash] = await owner.readContract({ ...target, functionName: 'forks', args: [U0] })
		// One day of holding fees left the book before the fork sealed it.
		expect(sealedCash).toBeLessThan(10n * unit)
		expect(sealedCash).toBeGreaterThan(10n * unit - unit / 100n)
		expect(await bookCash(U0)).toBe(sealedCash)
		const custody = await e2e.cash(settlement.address)
		// REP for the owner's price report in the grandchild.
		await e2e.migrateWalletRep(owner, U0, 2_000n * unit, [YES])
		await e2e.mock().setTime(fork0 + DAY)
		await e2e.migrateWalletRep(forker, U0, forkThreshold, [YES])
		const forkA = await e2e.forkOn(forker, A, await e2e.unrelatedQuestion('nested fee fork: child fork'))
		// ---- the child activates already forked: it inherits the sealed cash and never charges a fee ----
		await e2e.finalizeBranch(U0, YES)
		const activationA = await e2e.activationTime(A)
		expect(await bookCash(A)).toBe(sealedCash)
		expect(await feeTimestamp(A)).toBe(forkA)
		await e2e.mock().setTime(activationA + 30n * DAY)
		await e2e.choose(owner, A, NO)
		const [, , childCash] = await owner.readContract({ ...target, functionName: 'forks', args: [A] })
		expect(childCash).toBe(sealedCash)
		// Sealing advances the child's one second of security pool time, and its fee clock with it.
		expect(await feeTimestamp(A)).toBe(forkA + 1n)
		// ---- the grandchild starts its fee clock one second before activation, with all of the sealed cash ----
		await e2e.migrateWalletRep(owner, A, 1_000n * unit, [NO])
		const G = await e2e.activateBranch(A, NO)
		const activationG = await e2e.activationTime(G)
		expect(activationG).toBeGreaterThanOrEqual(activationA + 9n * WEEK)
		expect(await feeTimestamp(G)).toBe(activationG - 1n)
		expect(await bookCash(G)).toBe(sealedCash)
		const { pool } = await e2e.materialize(source, G)
		const ledger = { abi: poolArtifact.abi, address: pool }
		const refresh = () => writeContractAndWait(owner, () => owner.writeContract({ ...ledger, functionName: 'refreshSecurityPoolFees' }))
		const now = async () => (await owner.getBlock()).timestamp
		await refresh()
		// Once the book catches up, its fee clock is native time again: the paused weeks were skipped, not charged.
		expect(await feeTimestamp(G)).toBe(await now())
		expect(await bookCash(G)).toBe(sealedCash)
		await base.mockWindow.advanceTime(DAY)
		await refresh()
		// Without an accepted price in the grandchild the fee stays paused.
		expect(await bookCash(G)).toBe(sealedCash)
		await manipulatePriceOracle(owner, base.mockWindow, await owner.readContract({ ...ledger, functionName: 'priceFeed' }), unit, 100n * unit)
		await refresh()
		const live = await bookCash(G)
		await base.mockWindow.advanceTime(DAY)
		await refresh()
		const charged = live - (await bookCash(G))
		// One more day charges about one day of fees: 10% a year on ten ETH is well under 0.01 ETH a day.
		expect(charged).toBeGreaterThan(0n)
		expect(charged).toBeLessThan(unit / 100n)
		expect(sealedCash - (await bookCash(G))).toBeLessThan(unit / 100n)
		expect(await feeTimestamp(G)).toBe(await now())
		expect(await owner.readContract({ abi: capitalArtifact.abi, address: await e2e.capital(G), functionName: 'demandAttoEth' })).toBe(await bookCash(G))
		// No collateral entered or left settlement custody across the two forks: fees wait there until an owner withdraws them.
		expect(await e2e.cash(settlement.address)).toBe(custody)
	})
})
