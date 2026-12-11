import { describe, expect, test } from 'bun:test'
import { prepareSecurityPoolCollateralRepairAuction } from './securityPoolCollateralRepairAuctionFixture'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction as auctionArtifact, statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact } from '../../types/contractArtifact'

describe('Statoblast: repair-auction bid positions before finalization', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })

	test('an open auction reports only an early-refunded bid, with its bidder and no winning lots', async () => {
		const context = await prepareSecurityPoolCollateralRepairAuction(fixture)
		await context.report()
		await context.open()
		const loser = await context.bid(context.other, 2n, 100n * unit)
		const winner = await context.bid(context.owner, 5n, 10n * unit)
		const bidPosition = (bidId: bigint) => context.owner.readContract({ abi: auctionArtifact.abi, address: context.auction, functionName: 'bidPosition', args: [bidId] })
		// A bid that may still win, and an excluded bid not yet refunded, have no position before closing.
		await expect(bidPosition(winner.id)).rejects.toThrow('Auction has not been finalized')
		await expect(bidPosition(loser.id)).rejects.toThrow('Auction has not been finalized')
		await writeContractAndWait(context.other, () => context.other.writeContract({ abi: auctionArtifact.abi, address: context.auction, functionName: 'refundBid', args: [loser.id, context.other.account.address] }))
		expect(await context.owner.readContract({ abi: auctionArtifact.abi, address: context.auction, functionName: 'finalized' })).toBeFalse()
		// Once refunded, the excluded bid is permanently outside every winning prefix.
		expect(await bidPosition(loser.id)).toEqual({ bidder: context.other.account.address, filledLots: 0n, claimed: false })
		const [position] = await context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'repairAuctionPositions', args: [[loser.id]] })
		expect(position).toMatchObject({ bidder: context.other.account.address, principal: 0n, commitment: 0n, claimed: false })
		await expect(context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'repairAuctionPositions', args: [[loser.id, winner.id]] })).rejects.toThrow('Auction has not been finalized')
	})
})
