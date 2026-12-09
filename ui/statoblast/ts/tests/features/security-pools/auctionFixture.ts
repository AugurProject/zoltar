import { auctionAddress, capital, owner, unit } from './capitalFixture.js'
import { auctionCloneCode, modules } from './capitalClient.js'
import { priceFixture } from './priceFixture.js'
export { auctionAddress }
export async function auctionFixture() {
	const fixture = priceFixture()
	fixture.setWeth(100n * unit)
	fixture.setAllowances(100n * unit, 100n * unit)
	const fork = await fixture.fork()
	Object.assign(fixture.values, {
		repairAuctions: auctionAddress,
		oracleExposure: 20n * unit,
		getForkTime: 0n,
		forkAuthority: modules.fork,
		capital,
		closesAt: 3_000n,
		inventoryAttoRep: 100n * unit,
		shortfallAttoEth: 10n * unit,
		lotAttoEth: unit,
		targetLots: 10n,
		repGrid: 2n,
		openingConservativePrice: 2n * unit,
		minimumCollateralAttoRepPerLot: 4n * unit,
		opened: true,
		finalized: false,
		unclaimedRepairAuctionBids: 1n,
		maximumBidAttoRepPerLot: 100n * unit,
		maximumAdmissibleBidAttoRepPerLot: 100n * unit,
		depositedAttoEth: 2n * unit,
		securityMultiplierBps: 20_000n,
		conservativePrice: 2n * unit,
		liquidationPrice: unit,
		priceValidUntil: 4_000n,
		acceptedExposureLimitAttoEth: 20n * unit,
		acceptedRepExposureLimitAttoRep: 100n * unit,
		earlyRefundAttoEth: 0n,
		bidderBidCount: 1n,
		bidderBidId: 1n,
		bids: [owner, false, false, 2n, 60n * unit],
		previewBid: [owner, 1n, unit, 100n * unit, unit],
		clearing: [100n * unit, 1n, unit, 100n * unit, false],
		repairAuctionPositions: [[owner, 100n * unit, unit, 0n, false, 7n * unit]],
	})
	fixture.set(capital, 'universeId', 42n)
	fixture.set(auctionAddress, 'universeId', 42n)
	fixture.source.codes.set(capital, fixture.source.capitalCode(42n))
	fixture.source.codes.set(auctionAddress, auctionCloneCode({ universeId: 42n, closesAt: 3_000n, inventoryAttoRep: 100n * unit, shortfallAttoEth: 10n * unit }))
	return { ...fixture, fork }
}
