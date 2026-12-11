import { describe, expect, test } from 'bun:test'
import { zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction as auctionArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { addRepToMigrationBalance, forkUniverse, getUniverseData, getZoltarForkThreshold, splitMigrationRep } from '../../testSupport/simulator/utils/contracts/zoltar'
import { getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { BRANCH_GAS, createE2E, WEEK, YES } from '../auditE2EHarness'
import { prepareSecurityPoolCollateralRepairAuction, repairAuctionControls } from './securityPoolCollateralRepairAuctionFixture'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

// Zoltar lets the child of a fork fork again at any time. These tests drive the child's
// collateral repair auction through such an early fork: before the auction exists, before it
// opens and while it takes bids, for every way the sale can end, and on into the child's own fork.
describe('Statoblast: collateral repair auctions across a child forked before it activates', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)
	type Auction = Awaited<ReturnType<typeof prepareSecurityPoolCollateralRepairAuction>>

	/** The owner migrates a fork threshold of REP into `child` and forks it on the question its parent forked on. */
	const forkChild = async (child: bigint) => {
		const owner = fixture.owner()
		const source = fixture.base.genesisUniverse
		const threshold = await getZoltarForkThreshold(owner, child)
		await addRepToMigrationBalance(owner, source, threshold)
		await splitMigrationRep(owner, source, threshold, [YES])
		await forkUniverse(owner, child, fixture.base.questionId)
		return (await getUniverseData(owner, child)).forkTime
	}
	const coordinator = (context: Auction) => ({ abi: forkArtifact.abi, address: context.forks }) as const
	const fill = (context: Auction, bidId: bigint) => context.owner.readContract({ abi: auctionArtifact.abi, address: context.auction, functionName: 'previewBid', args: [bidId] })
	const supply = (context: Auction) => context.owner.readContract({ abi: tokenArtifact.abi, address: context.token, functionName: 'totalSupply' })
	const claim = (context: Auction, bidIds: bigint[]) => writeContractAndWait(context.other, () => context.other.writeContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'claimRepairAuctionBids', args: [bidIds], gas: BRANCH_GAS }))
	const branch = async (context: Auction, universe: bigint) => {
		const [, , chosenBacking, chosenCommitment, parentCash, , , repairAuction] = await context.owner.readContract({ ...coordinator(context), functionName: 'branches', args: [universe] })
		// A branch is ready once its universe clock is.
		const ready = await context.owner.readContract({ ...coordinator(context), functionName: 'isReady', args: [universe] })
		return { chosenBacking, chosenCommitment, parentCash, ready, repairAuction }
	}
	/** The child is active and frozen in its own fork, whose choice window runs eight weeks from activation. */
	const expectChildForkScheduled = async (context: Auction) => {
		const target = coordinator(context)
		expect(await context.owner.readContract({ ...target, functionName: 'isReady', args: [context.child] })).toBe(true)
		const activation = await e2e.activationTime(context.child)
		expect((await getUniverseData(context.owner, context.child)).forkTime).toBeLessThan(activation)
		expect(await context.owner.readContract({ ...target, functionName: 'getForkChoiceDeadline', args: [context.child] })).toBe(activation + 8n * WEEK)
		return activation
	}
	/** `choosers` follow the Yes grandchild, which then activates with exactly their backing. */
	const runChildFork = async (context: Auction, choosers: WriteClient[]) => {
		let expected = 0n
		for (const chooser of choosers) {
			const [principal] = await context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'ownerCollateral', args: [chooser.account.address] })
			expected += principal
			await e2e.choose(chooser, context.child, YES)
		}
		const grandchild = await e2e.activateBranch(context.child, YES)
		const state = await branch(context, grandchild)
		expect(state.ready).toBe(true)
		expect(state.chosenBacking).toBe(expected)
		expect(await e2e.rep(grandchild, await e2e.capital(grandchild))).toBe(expected)
		return grandchild
	}

	test.each([{ when: 'before its branch starts' as const }, { when: 'before its auction opens' as const }])('a child forked $when still opens, sells and activates its repair auction', async ({ when }) => {
		let forkedAt = 0n
		const context = await prepareSecurityPoolCollateralRepairAuction(fixture, 10n * unit, fixture.base.questionId, async child => {
			if (when === 'before its branch starts') forkedAt = await forkChild(child)
		})
		if (when === 'before its auction opens') forkedAt = await forkChild(context.child)
		expect(forkedAt).toBeGreaterThan(0n)
		const auction = { abi: auctionArtifact.abi, address: context.auction } as const
		expect(await context.owner.readContract({ ...auction, functionName: 'opened' })).toBe(false)
		// Price reports, opening and bidding all happen in a universe that has already forked.
		await context.report()
		await context.open()
		expect(await context.owner.readContract({ ...auction, functionName: 'opened' })).toBe(true)
		const bid = await context.bid(context.other, 2n)
		await context.closingQuote()
		await context.finalize()
		expect((await fill(context, bid.id)).filledLots).toBe(2n)
		await expectChildForkScheduled(context)
		// The winner claims its lots on the frozen ledger and follows the owner into the child's fork.
		await claim(context, [bid.id])
		await runChildFork(context, [context.owner, context.other])
	})

	test.each([{ ending: 'without a closing quote' as const }, { ending: 'without any bid' as const }, { ending: 'partly filled' as const }])('a sale that ends $ending after the child forked mid-auction still activates the child', async ({ ending }) => {
		const context = await prepareSecurityPoolCollateralRepairAuction(fixture)
		const auction = { abi: auctionArtifact.abi, address: context.auction } as const
		const inventory = await context.owner.readContract({ ...auction, functionName: 'inventoryAttoRep' })
		const lot = await context.owner.readContract({ ...auction, functionName: 'lotAttoEth' })
		expect(await context.owner.readContract({ ...auction, functionName: 'targetLots' })).toBe(5n)
		await context.report()
		await context.open()
		const walletBefore = await e2e.cash(context.other.account.address)
		const bid = ending === 'without any bid' ? undefined : await context.bid(context.other, 2n)
		await context.mock.setTime(context.deadline - 2n * DAY)
		await forkChild(context.child)
		if (ending !== 'without a closing quote') await context.closingQuote()
		const supplyBefore = await supply(context)
		await context.finalize()
		await expectChildForkScheduled(context)
		const filled = bid === undefined ? undefined : await fill(context, bid.id)
		const sold = ending === 'partly filled' ? (filled?.principalAttoRep ?? 0n) : 0n
		if (ending === 'partly filled') {
			expect(filled?.filledLots).toBe(2n)
			expect(sold).toBeGreaterThan(0n)
		} else if (filled !== undefined) expect(filled.filledLots).toBe(0n)
		// Whatever the sale did not sell is burned, and the child's book holds its assigned cash plus what was raised.
		expect(await supply(context)).toBe(supplyBefore - (inventory - sold))
		expect(await e2e.rep(context.child, context.auction)).toBe(0n)
		expect(await e2e.rep(context.child, context.forks)).toBe(0n)
		const [bookCash] = await e2e.bookTotals(context.child)
		expect(bookCash).toBe(5n * unit + (ending === 'partly filled' ? 2n * lot : 0n))
		if (bid !== undefined && ending === 'without a closing quote') {
			// An unfilled bid is refunded in full in the forked child.
			await writeContractAndWait(context.other, () => context.other.writeContract({ ...auction, functionName: 'refundBid', args: [bid.id, context.other.account.address] }))
			expect(await e2e.cash(context.other.account.address)).toBe(walletBefore)
		}
		if (bid !== undefined && ending === 'partly filled') await claim(context, [bid.id])
		await runChildFork(context, ending === 'partly filled' ? [context.owner, context.other] : [context.owner])
	})

	test('a winner in an early-forked child who neither claims nor chooses forfeits the lots when the choice window closes', async () => {
		// The claims sit on a second, still trading question, so the child carries live cash into its own fork.
		const context = await prepareSecurityPoolCollateralRepairAuction(fixture, 10n * unit, fixture.secondQuestionId)
		const target = coordinator(context)
		const lots = await context.owner.readContract({ abi: auctionArtifact.abi, address: context.auction, functionName: 'targetLots' })
		await context.report()
		await context.open()
		const bid = await context.bid(context.other, lots)
		await context.mock.setTime(context.deadline - 2n * DAY)
		await forkChild(context.child)
		await context.closingQuote()
		await context.finalize()
		const won = await fill(context, bid.id)
		expect(won.filledLots).toBe(lots)
		await expectChildForkScheduled(context)
		// Only the owner acts in the child's fork. The winner's unclaimed lots are still part of the frozen backing.
		const [ownerPrincipal] = await context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'ownerCollateral', args: [context.owner.account.address] })
		await e2e.choose(context.owner, context.child, YES)
		const [backing] = await context.owner.readContract({ ...target, functionName: 'forks', args: [context.child] })
		expect(backing).toBe(ownerPrincipal + won.principalAttoRep)
		const grandchild = await e2e.startBranch(context.child, YES)
		// The idle winner's REP did not follow anyone: this branch's shortfall is below one lot, so it is burned, not sold.
		const started = await branch(context, grandchild)
		expect(started.chosenBacking).toBe(ownerPrincipal)
		expect(started.repairAuction).toBe(zeroAddress)
		expect(await e2e.rep(grandchild, context.forks)).toBe(0n)
		expect(await e2e.rep(grandchild, await e2e.capital(grandchild))).toBe(ownerPrincipal)
		// After the window the winner can still claim the lots in the forked child, but can no longer move them.
		await claim(context, [bid.id])
		await expect(context.other.simulateContract({ ...target, functionName: 'choose', args: [context.child, BigInt(YES)], gas: BRANCH_GAS })).rejects.toThrow('Fork choice window closed')
		await e2e.finalizeBranch(context.child, YES)
		expect((await branch(context, grandchild)).ready).toBe(true)
	})

	test('two forks in a row run two repair auctions, the second only after the first one settled', async () => {
		// The claims sit on a second, still trading question, so both forks leave a live liability to repair.
		const context = await prepareSecurityPoolCollateralRepairAuction(fixture, 10n * unit, fixture.secondQuestionId, async child => {
			await forkChild(child)
		})
		const { owner, other, child } = context
		const target = coordinator(context)
		const grandchild = getChildUniverseId(child, YES)
		// REP for the owner's price reports in the grandchild.
		await addRepToMigrationBalance(owner, context.source, 1_000n * unit)
		await splitMigrationRep(owner, context.source, 1_000n * unit, [YES])
		// ---- first auction: the child's, in a universe that forked before the auction existed ----
		const firstAuction = { abi: auctionArtifact.abi, address: context.auction } as const
		const firstLots = await owner.readContract({ ...firstAuction, functionName: 'targetLots' })
		const firstLot = await owner.readContract({ ...firstAuction, functionName: 'lotAttoEth' })
		await context.report()
		await context.open()
		const first = await context.bid(other, firstLots)
		// Until the child activates, its own fork has no schedule and cannot be frozen, so no grandchild branch can start.
		expect(await owner.readContract({ ...target, functionName: 'getForkRecapitalizationDeadline', args: [child] })).toBe(0n)
		await expect(owner.simulateContract({ ...target, functionName: 'startBranch', args: [child, BigInt(YES)], gas: BRANCH_GAS })).rejects.toThrow('Prepare source branch first')
		await context.closingQuote()
		await context.finalize()
		const won = await fill(context, first.id)
		expect(won.filledLots).toBe(firstLots)
		const activation = await expectChildForkScheduled(context)
		expect(activation).toBeGreaterThanOrEqual(context.deadline)
		const childCash = (await e2e.bookTotals(child))[0]
		expect(childCash).toBe((await branch(context, child)).parentCash + firstLots * firstLot)
		// ---- the child's fork: only the first auction's winner chooses, so the owner's backing is left to sell ----
		await claim(context, [first.id])
		await e2e.choose(other, child, YES)
		await expect(owner.simulateContract({ ...target, functionName: 'startBranch', args: [child, BigInt(YES)], gas: BRANCH_GAS })).rejects.toThrow('Fork choices still open')
		expect((await branch(context, grandchild)).repairAuction).toBe(zeroAddress)
		const [frozenBacking] = await owner.readContract({ ...target, functionName: 'forks', args: [child] })
		// ---- second auction: the grandchild's, deployed when the child's choice window closes ----
		expect(await e2e.startBranch(child, YES)).toBe(grandchild)
		const secondDeadline = await owner.readContract({ ...target, functionName: 'getForkRecapitalizationDeadline', args: [child] })
		expect(secondDeadline).toBe(activation + 9n * WEEK)
		const second = await repairAuctionControls(fixture, { forks: context.forks, parent: child, outcome: YES, deadline: secondDeadline })
		expect(second.auction).not.toBe(context.auction)
		const secondAuction = { abi: auctionArtifact.abi, address: second.auction } as const
		expect(await owner.readContract({ ...secondAuction, functionName: 'closesAt' })).toBe(secondDeadline)
		expect(await owner.readContract({ ...secondAuction, functionName: 'inventoryAttoRep' })).toBe(frozenBacking - won.principalAttoRep)
		const started = await branch(context, grandchild)
		expect(started.chosenBacking).toBe(won.principalAttoRep)
		const lots = await owner.readContract({ ...secondAuction, functionName: 'targetLots' })
		const lot = await owner.readContract({ ...secondAuction, functionName: 'lotAttoEth' })
		expect(lots).toBeGreaterThan(1n)
		await second.report()
		await second.open()
		const bid = await second.bid(other, lots)
		await second.closingQuote()
		await second.finalize()
		const secondFill = await owner.readContract({ abi: auctionArtifact.abi, address: second.auction, functionName: 'previewBid', args: [bid.id] })
		expect(secondFill.filledLots).toBe(lots)
		const finished = await branch(context, grandchild)
		expect(finished.ready).toBe(true)
		// The second sale raised the grandchild's whole shortfall: its book is as funded as the child's was. Equal lots
		// round the shortfall up by less than one attoETH each, and that excess never enters the book.
		const grandchildCash = (await e2e.bookTotals(grandchild))[0]
		expect(grandchildCash).toBe(childCash)
		const excess = finished.parentCash + lots * lot - grandchildCash
		expect(excess).toBeGreaterThanOrEqual(0n)
		expect(excess).toBeLessThan(lots)
		expect(await e2e.rep(grandchild, second.auction)).toBe(0n)
		expect(await e2e.rep(grandchild, await e2e.capital(grandchild))).toBe(won.principalAttoRep + secondFill.principalAttoRep)
	})
})
