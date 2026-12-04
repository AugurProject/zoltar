import { type Address, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_SecurityPoolRepairAuction_SecurityPoolRepairAuction as auctionArtifact,
	statoblast_SecurityPoolUniformPriceRepairAuction_SecurityPoolUniformPriceRepairAuction as engineArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { openOracleSettle, wrapWeth } from '../../testSupport/simulator/utils/contracts/statoblast'
import { addRepToMigrationBalance, getRepTokenAddress, splitMigrationRep } from '../../testSupport/simulator/utils/contracts/zoltar'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { unit, type useSecurityPoolFixture } from './securityPoolFixture'

/** The ledger's view of one repair auction bid, read through its batched view. */
export async function repairAuctionPositionOf(client: WriteClient, capital: Address, bidId: bigint) {
	const [position] = await client.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionPositions', args: [[bidId]] })
	if (position === undefined) throw new Error('Repair auction position missing')
	return position
}

/** `questionId` holds the minted claims; the default is the question the source universe forks on. `beforeStart` runs after the owner chose the Yes child and before that branch starts. */
export async function prepareSecurityPoolCollateralRepairAuction(fixture: ReturnType<typeof useSecurityPoolFixture>, mintAttoEth = 10n * unit, questionId = fixture.base.questionId, beforeStart?: (child: bigint) => Promise<void>) {
	const owner = fixture.owner()
	const other = fixture.other()
	const source = fixture.base.genesisUniverse
	await fixture.prepare()
	await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: getRepTokenAddress(source), functionName: 'transfer', args: [other.account.address, 1_000n * unit] }))
	await fixture.deposit(1_000n * unit, other)
	await fixture.authorize(200n * unit, other)
	await fixture.mint(mintAttoEth, questionId)
	const { forks, forkTime } = await fixture.forkAndStartYesBranch(beforeStart)
	return { source, ...(await repairAuctionControls(fixture, { forks, parent: source, outcome: 1, deadline: forkTime + 63n * DAY })) }
}

/** Drives the repair auction of the started branch `outcome` of `parent`, which closes at `deadline`. The owner funds its price reports with 200 branch REP migrated from `parent`. */
export async function repairAuctionControls(fixture: ReturnType<typeof useSecurityPoolFixture>, { forks, parent, outcome, deadline }: { forks: Address; parent: bigint; outcome: number; deadline: bigint }) {
	const owner = fixture.owner()
	const other = fixture.other()
	const mock = fixture.base.mockWindow
	const child = getChildUniverseId(parent, outcome)
	const auction = await owner.readContract({ abi: forkArtifact.abi, address: forks, functionName: 'repairAuctions', args: [child] })
	if (auction === zeroAddress) throw new Error('Collateral repair auction was not created')
	const engine = await owner.readContract({ abi: auctionArtifact.abi, address: auction, functionName: 'engine' })
	const capital = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'capitalLedger', args: [child] })
	const index = await owner.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'commitmentIndex' })
	await writeContractAndWait(owner, () => owner.writeContract({ abi: factoryArtifact.abi, address: getInfraContractAddresses().securityPoolFactory, functionName: 'prepareSecurityPoolPriceFeed', args: [fixture.poolFor(fixture.base.questionId).questionLedger, child] }))
	const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [child] })
	await addRepToMigrationBalance(owner, parent, 200n * unit)
	await splitMigrationRep(owner, parent, 200n * unit, [outcome])
	const token = getRepTokenAddress(child)
	const weth = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'weth' })
	await wrapWeth(owner, 100n * unit)
	await approveToken(owner, weth, feed)
	await approveToken(owner, token, feed)
	const report = async (price = unit, budget?: bigint) => {
		const minimum = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [price] })
		const funding = budget ?? (minimum > 10n * unit ? minimum : 10n * unit)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [price, funding, bounty], value: bounty }))
		const id = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		await mock.advanceTime(481n)
		await openOracleSettle(owner, id)
		if ((await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'reportOutcome', args: [id] })) !== 1n) throw new Error('Collateral repair auction price report was not accepted')
		return id
	}
	const open = () => writeContractAndWait(owner, () => owner.writeContract({ abi: auctionArtifact.abi, address: auction, functionName: 'open' }))
	const bid = async (bidder: WriteClient, lots: bigint, price = 6n * unit) => {
		const id = (await bidder.readContract({ abi: engineArtifact.abi, address: engine, functionName: 'bidCount' })) + 1n
		await approveToken(bidder, weth, auction)
		const hash = await writeContractAndWait(bidder, () => bidder.writeContract({ abi: auctionArtifact.abi, address: auction, functionName: 'submitBid', args: [lots, price] }))
		return { id, bidder: bidder.account.address, hash }
	}
	const closingQuote = async (price = unit) => {
		await mock.setTime(deadline - 1_000n)
		await report(price)
	}
	const finalize = async (at = deadline) => {
		await mock.setTime(at)
		return writeContractAndWait(owner, () => owner.writeContract({ abi: forkArtifact.abi, address: forks, functionName: 'finalizeBranch', args: [child] }))
	}
	const balance = (recipient: Address, asset = token) => owner.readContract({ abi: tokenArtifact.abi, address: asset, functionName: 'balanceOf', args: [recipient] })
	return { owner, other, mock, child, forks, auction, engine, capital, index, feed, token, deadline, report, open, bid, closingQuote, finalize, balance }
}
