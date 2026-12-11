import { expect, test } from 'bun:test'
import { getAddress, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { createMockReadClient } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { loadSecurityPoolAccount } from '@zoltar/ui-statoblast-shared/protocol/securityPool.js'
import { loadSecurityPoolBranchAuction } from '@zoltar/ui-statoblast-shared/protocol/securityPoolRepairAuction.js'
import { auctionCloneCode, capitalClient, fixtureInfrastructure, modules } from './capitalClient.js'
import { capital, capitalSnapshot, index, owner, securityPool, token, unit } from './capitalFixture.js'

const auction = getAddress('0x0000000000000000000000000000000000000091')
function fixture() {
	const source = capitalClient(capitalSnapshot({ universeId: 42n }))
	source.codes.set(auction, auctionCloneCode({ universeId: 42n, closesAt: 900n, inventoryAttoRep: 10n * unit, shortfallAttoEth: 2n * unit }))
	const values: Record<string, unknown> = {
		lens: capital,
		repairAuctions: auction,
		branches: [0n, 1n, 0n, 0n, 0n, true, true, auction, 0n],
		unclaimedRepairAuctionBids: 1n,
		capital,
		universeId: 42n,
		priceFeed: zeroAddress,
		opened: true,
		finalized: true,
		closesAt: 900n,
		inventoryAttoRep: 10n * unit,
		shortfallAttoEth: 2n * unit,
		lotAttoEth: unit,
		targetLots: 2n,
		repGrid: 1n,
		openingConservativePrice: unit,
		minimumCollateralAttoRepPerLot: 2n * unit,
		maximumBidAttoRepPerLot: 10n * unit,
		maximumAdmissibleBidAttoRepPerLot: 10n * unit,
		depositedAttoEth: unit,
		bidderBidCount: 0n,
		bids: [owner, false, false, 1n, 3n * unit],
		previewBid: { bidder: owner, filledLots: 1n, usedAttoEth: unit, principalAttoRep: 10n * unit, refundAttoEth: 0n },
		repairAuctionPositions: [{ bidder: owner, principal: 10n * unit, commitment: unit, liquidationStarted: 0n, claimed: false, earnedAttoEth: 7n }],
		clearing: [10n * unit, 1n, unit, 10n * unit, false],
	}
	const scoped = new Map<string, unknown>()
	const reads: { functionName: string; address: Address; blockNumber?: bigint | undefined }[] = []
	const client = source.client.extend(() =>
		createMockReadClient(async request => {
			reads.push(request)
			const key = `${request.address}:${request.functionName}`
			if (scoped.has(key)) return scoped.get(key)
			if (request.functionName in values) return values[request.functionName]
			return source.client.readContract(request)
		}),
	)
	return { source, values, reads, client, set: (address: Address, name: string, value: unknown) => scoped.set(`${address}:${name}`, value) }
}

test('branch auction loading authenticates the auction clone and custody modules before offering bids', async () => {
	const source = fixture()
	expect((await loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).auction).toMatchObject({ address: auction, finalized: true, unclaimedBidCount: 1n, bids: [] })
	expect(source.reads.some(read => read.functionName === 'vaultImplementation' || read.functionName === 'bidIdForVault')).toBe(false)
	source.values['bidderBidCount'] = 1n
	source.values['bidderBidId'] = 3n
	const loaded = await loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)
	expect(loaded.auction?.bids.map(bid => [bid.id, bid.bidder, bid.fill?.filledLots, bid.claimed])).toEqual([[3n, owner, 1n, false]])
	expect(loaded.claimableBidIds).toEqual([3n])
	expect(new Set(source.reads.map(read => read.blockNumber))).toEqual(new Set([10n]))
	source.source.codes.set(auction, '0x6000')
	await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow('Could not verify the code or linked addresses for the security pool auction.')
	// A clone that binds other sale terms is not this branch's auction.
	source.source.codes.set(auction, auctionCloneCode({ universeId: 42n, closesAt: 901n, inventoryAttoRep: 10n * unit, shortfallAttoEth: 2n * unit }))
	await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow('Could not verify the code or linked addresses for the security pool auction.')
})

test('branch auction loading rejects an unregistered pool before reading its auction state', async () => {
	const source = fixture()
	const factory = fixtureInfrastructure().securityPoolFactory
	source.set(factory, 'isSecurityPool', false)
	await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow('Could not verify how this security pool was created.')
	expect(source.reads).toEqual([expect.objectContaining({ address: factory, functionName: 'isSecurityPool', args: [securityPool], blockNumber: 10n })])
})

test('branch auction loading rejects bids of another bidder', async () => {
	const source = fixture()
	source.values['bidderBidCount'] = 1n
	source.values['bidderBidId'] = 3n
	source.values['bids'] = [token, false, false, 1n, 3n * unit]
	await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow('another wallet')
	source.values['bids'] = [owner, false, false, 1n, 3n * unit]
	source.values['repairAuctionPositions'] = [{ bidder: token, principal: 10n * unit, commitment: unit, liquidationStarted: 0n, claimed: false, earnedAttoEth: 7n }]
	await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow('identity')
})

test('branch auction loading rejects another fork route, ledger, custody authority or compiled runtime', async () => {
	for (const [address, getter, value] of [
		[auction, 'capital', token],
		[capital, 'forkAuthority', token],
		[capital, 'lifecycleDelegate', token],
		[capital, 'repairAuctionDelegate', token],
		[capital, 'commitmentIndex', token],
		[capital, 'feeStreams', token],
		[capital, 'settlement', token],
		[securityPool, 'repairAuctionImplementation', token],
	] as const) {
		const source = fixture()
		source.set(address, getter, value)
		await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow()
	}
	for (const address of [auction, capital, modules.fork, index, modules.fees, modules.engine]) {
		const source = fixture()
		source.source.codes.set(address, '0x6000')
		await expect(loadSecurityPoolBranchAuction(source.client, securityPool, owner, 42n)).rejects.toThrow(/^(?:Could not verify the .* code\.|Could not verify the code or linked addresses for the .*\.)$/)
	}
})

test('a bidder account is funded and approved by the bidder itself for the capital ledger', async () => {
	const source = fixture()
	source.source.setSnapshot(capitalSnapshot({ universeId: 42n }))
	const snapshot = await loadSecurityPoolAccount(source.client, securityPool, owner, 42n)
	expect(snapshot.owner).toBe(owner)
	expect(snapshot).not.toHaveProperty('auctionVault')
	expect(source.source.reads.filter(read => read.name === 'balanceOf').at(-1)?.args).toEqual([owner])
	expect(source.source.reads.filter(read => read.name === 'allowance').at(-1)?.args).toEqual([owner, capital])
})
