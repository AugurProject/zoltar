import { securityPoolCapitalLensAbi, securityPoolRuntimeIdentities, securityPoolCapitalLedgerAbi as capitalAbi, securityPoolCommitmentIndexAbi as indexAbi, securityPoolRepairAuctionAbi as auctionAbi } from '@zoltar/bot-shared/contracts/abi'
import { getAddress, parseAbiItem, zeroAddress, type Address } from '@zoltar/bot-shared/ethereum'
import { verifyRuntimeIdentity } from '@zoltar/bot-shared/monitoring/runtime-identity'
import { boundCloneImplementation, repairAuctionCloneBindings, type SecurityPoolCapitalSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { record } from '@zoltar/bot-shared/infrastructure/json-validation'
import type { ReadClient } from './read-client.ts'
import type { SecurityPoolPosition } from './security-pool-monitor.ts'

/** A winning bid whose lots have not been claimed into its bidder's account. A takeover first claims this one bid into the bidder's position. */
export type SecurityPoolAuctionTarget = { auction: Address; bidId: bigint; bidder: Address }
export type SecurityPoolTarget = bigint | SecurityPoolAuctionTarget
export const securityPoolTarget = (position: SecurityPoolPosition): SecurityPoolTarget => position.auctionTarget ?? position.id
export function sameSecurityPoolTarget(first: SecurityPoolTarget, second: SecurityPoolTarget) {
	return typeof first === 'bigint' || typeof second === 'bigint' ? first === second : first.auction === second.auction && first.bidId === second.bidId && first.bidder === second.bidder
}
function uint(value: unknown): bigint {
	if (typeof value === 'number' && Number.isSafeInteger(value) && value >= 0) return BigInt(value)
	if (typeof value !== 'bigint' || value < 0n || value >= 2n ** 256n) throw new Error('Invalid auction position integer response')
	return value
}
function address(value: unknown): Address {
	if (typeof value !== 'string') throw new Error('Invalid auction position address response')
	return getAddress(value)
}
const links = [
	parseAbiItem('function forkController() view returns (address)'),
	parseAbiItem('function repairAuctions(uint248 universeId) view returns (address)'),
	parseAbiItem('function collateralToken() view returns (address)'),
	parseAbiItem('function minimumCommitmentAttoEth() view returns (uint256)'),
	parseAbiItem('function statoblastSecurityMultiplierBps() view returns (uint256)'),
] as const

/** Follow only remaining winners at the same confirmed block; no losing-history scan. */
export async function securityPoolAuctionPage(client: ReadClient, auction: Address, blockNumber: bigint, afterBidId: bigint, count: bigint, maximum: number) {
	if (!Number.isSafeInteger(maximum) || maximum < 1 || maximum > 256) throw new Error('Invalid auction page size')
	let cursor = afterBidId > count ? 0n : afterBidId
	const ids: bigint[] = []
	for (let index = 0; index < maximum; index++) {
		const next = await client.readContract({ address: auction, abi: auctionAbi, functionName: 'nextUnclaimedWinningBid', args: [cursor], blockNumber })
		if (next === 0n) return { ids, auctionAfterBidId: 0n }
		if (next > count || next === cursor || ids.includes(next)) throw new Error('Invalid auction winner cursor')
		ids.push(next)
		cursor = next
	}
	return { ids, auctionAfterBidId: cursor }
}

export async function authenticateSecurityPoolAuction(client: ReadClient, snapshot: SecurityPoolCapitalSnapshot, auction: Address) {
	const blockNumber = snapshot.blockNumber
	const [fork, collateralToken, minimumCommitmentAttoEth, securityMultiplierBps, securityPool, capital, universe, authority, closesAt, inventoryAttoRep, shortfallAttoEth, count, finalized] = await Promise.all([
		client.readContract({ address: snapshot.securityPool, abi: links, functionName: 'forkController', blockNumber }),
		client.readContract({ address: snapshot.securityPool, abi: links, functionName: 'collateralToken', blockNumber }),
		client.readContract({ address: snapshot.securityPool, abi: links, functionName: 'minimumCommitmentAttoEth', blockNumber }),
		client.readContract({ address: snapshot.securityPool, abi: links, functionName: 'statoblastSecurityMultiplierBps', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'securityPool', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'capital', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'universeId', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'forkAuthority', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'closesAt', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'inventoryAttoRep', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'shortfallAttoEth', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'bidCount', blockNumber }),
		client.readContract({ address: auction, abi: auctionAbi, functionName: 'finalized', blockNumber }),
	])
	if (typeof fork !== 'string' || typeof collateralToken !== 'string' || typeof minimumCommitmentAttoEth !== 'bigint' || typeof securityMultiplierBps !== 'bigint') throw new Error('Security pool auction configuration is invalid')
	// The auction is a clone of the shared implementation that binds its fork coordinator, pool, branch, sale terms,
	// capital ledger and the pool's lot economics.
	const bindings = repairAuctionCloneBindings({
		forkAuthority: getAddress(authority),
		securityPool: getAddress(securityPool),
		universeId: universe,
		closesAt,
		inventoryAttoRep,
		shortfallAttoEth,
		capitalLedger: snapshot.capitalLedger,
		collateralToken: getAddress(collateralToken),
		minimumCommitmentAttoEth,
		securityMultiplierBps,
	})
	const implementation = boundCloneImplementation(await client.getCode({ address: auction, blockNumber }), bindings, 'security pool auction')
	verifyRuntimeIdentity(await client.getCode({ address: implementation, blockNumber }), securityPoolRuntimeIdentities.SecurityPoolRepairAuction, 'security pool auction')
	const registered = await client.readContract({ address: getAddress(fork), abi: links, functionName: 'repairAuctions', args: [snapshot.universeId], blockNumber })
	if (typeof registered !== 'string') throw new Error('Security pool auction registration is invalid')
	if (getAddress(securityPool) !== snapshot.securityPool || getAddress(capital) !== snapshot.capitalLedger || universe !== snapshot.universeId || getAddress(authority) !== getAddress(fork) || getAddress(registered) !== auction || !finalized)
		throw new Error('Auction custody identity does not match finalized security pool capital')
	return { address: auction, bidCount: count }
}

/**
 * A takeover of a winning bid first claims that one bid, moving its lots into the bidder's own position (merging into
 * any position the bidder already held), so the target is that resulting position, not the bid's lots alone. The claim
 * is simulated at the pinned block to read the exact position the takeover would act on.
 */
export async function loadSecurityPoolAuctionPosition(client: ReadClient, multicall3: Address, snapshot: SecurityPoolCapitalSnapshot, auction: Awaited<ReturnType<typeof authenticateSecurityPoolAuction>>, bidId: bigint): Promise<SecurityPoolPosition | undefined> {
	if (bidId <= 0n || bidId > auction.bidCount) throw new Error('Auction bid is outside the authenticated registry')
	const blockNumber = snapshot.blockNumber
	const lens = await client.readContract({ address: snapshot.capitalLedger, abi: capitalAbi, functionName: 'lens', blockNumber })
	const [positions, fill] = await Promise.all([
		client.readContract({ address: lens, abi: securityPoolCapitalLensAbi, functionName: 'repairAuctionPositions', args: [snapshot.capitalLedger, [bidId]], blockNumber }),
		client.readContract({ address: auction.address, abi: auctionAbi, functionName: 'previewBid', args: [bidId], blockNumber }),
	])
	const [position] = positions
	if (position === undefined || positions.length !== 1) throw new Error('Auction bid position response is invalid')
	// A claimed bid belongs exclusively to the ordinary position registry.
	if (position.claimed || fill.filledLots === 0n) return undefined
	const bidder = getAddress(position.bidder)
	if (bidder === zeroAddress || getAddress(fill.bidder) !== bidder) throw new Error('Auction bid identity changed')
	const materialize = { address: snapshot.capitalLedger, abi: capitalAbi, functionName: 'claimRepairAuctionBids', args: [[bidId]] } as const
	const [joined] = await client.multicall({ contracts: [materialize], allowFailure: false, blockNumber, multicallAddress: multicall3 })
	const id = joined?.[0]
	if (joined === undefined || joined.length !== 1 || id === undefined || id === 0n) throw new Error('Auction bid did not join its bidder position')
	const merged = await client.multicall({
		contracts: [
			materialize,
			{ address: snapshot.commitmentIndex, abi: indexAbi, functionName: 'accountOf', args: [id] },
			{ address: snapshot.capitalLedger, abi: capitalAbi, functionName: 'liquidationStarted', args: [id] },
			{ address: snapshot.capitalLedger, abi: capitalAbi, functionName: 'liquidationPenaltyPaid', args: [id] },
			{ address: snapshot.capitalLedger, abi: capitalAbi, functionName: 'liquidationElapsed', args: [id] },
		],
		allowFailure: false,
		blockNumber,
		multicallAddress: multicall3,
	})
	const account = record(merged[1], 'Merged auction position')
	if (address(account['owner']) !== bidder) throw new Error('Merged auction position belongs to another owner')
	const batch = uint(account['batch'])
	return {
		id: bidId,
		auctionTarget: { auction: auction.address, bidId, bidder },
		owner: bidder,
		batch,
		rep: uint(account['rep']),
		commitment: uint(account['commitment']),
		maxHealthyPrice: uint(account['maxHealthyPrice']),
		remainingCommitment: uint(account['remainingCommitment']),
		liquidationStarted: uint(merged[2]),
		liquidationElapsed: uint(merged[4]),
		liquidationPenaltyPaid: uint(merged[3]),
		retirementStatus: batch === 0n ? 'No pending reduction' : 'Bidder position is retiring',
		stalledRetirement: false,
	}
}
