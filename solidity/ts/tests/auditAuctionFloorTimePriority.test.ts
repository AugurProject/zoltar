import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { deployContract } from '../testSupport/deployContract'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, type WriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { DAY, TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { addressString } from '../testSupport/simulator/utils/bigint'
import { statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction as auctionArtifact, test_statoblast_CollateralTestToken_CollateralTestToken as tokenArtifact, test_statoblast_RepairAuctionTestHarness_RepairAuctionTestHarness as harnessArtifact } from '../types/contractArtifact'

const LOT = 10n ** 15n
const TARGET = 100n
const GRID = 10n ** 12n
const FLOOR = 10n ** 16n
const honestAccount = 0xb001n
const attackerAccount = 0xb002n

// #1256: bids at the health floor cannot be outranked. Under pro-rata sharing a last-block
// bid many times the target took almost the whole fill. Equal limits now fill in
// submission order, so earlier floor bids keep their lots.
describe('audit: collateral repair auction equal-limit bids fill in submission order', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let honest: WriteClient
	let attacker: WriteClient
	let token: Address
	let harness: Address

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		for (const account of [TEST_ADDRESSES[0], honestAccount, attackerAccount]) {
			await ethereum.impersonateAccount(addressString(account))
			await ethereum.setBalance(addressString(account), 10n ** 24n)
		}
		client = createWriteClient(ethereum, TEST_ADDRESSES[0])
		honest = createWriteClient(ethereum, honestAccount)
		attacker = createWriteClient(ethereum, attackerAccount)
		token = await deployContract(client, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [18] }))
		const implementation = await deployContract(client, `0x${auctionArtifact.evm.bytecode.object}`)
		harness = await deployContract(client, encodeDeployData({ abi: harnessArtifact.abi, bytecode: `0x${harnessArtifact.evm.bytecode.object}`, args: [token, implementation] }))
		await setBaselineSnapshot()
	})

	const startAuction = async () => {
		const now = (await client.getBlock()).timestamp
		const args = [now + 2n * DAY, TARGET * FLOOR * 10n, LOT, TARGET, GRID] as const
		const { result: auction } = await client.simulateContract({ abi: harnessArtifact.abi, address: harness, functionName: 'create', args })
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'create', args }))
		const fund = async (bidder: WriteClient, lots: bigint) => {
			await writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [bidder.account.address, lots * LOT] }))
			await writeContractAndWait(bidder, () => bidder.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [auction, lots * LOT] }))
		}
		const bid = async (bidder: WriteClient, lots: bigint) => {
			await fund(bidder, lots)
			await writeContractAndWait(bidder, () => bidder.writeContract({ abi: auctionArtifact.abi, address: auction, functionName: 'submitBid', args: [lots, FLOOR] }))
			return await client.readContract({ abi: auctionArtifact.abi, address: auction, functionName: 'bidCount' })
		}
		const finalize = async () => {
			await getAnvilWindowEthereum().advanceTime(3n * DAY)
			await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'finalize', args: [auction, FLOOR / GRID] }))
		}
		const filled = async (bidId: bigint) => (await client.readContract({ abi: auctionArtifact.abi, address: auction, functionName: 'previewBid', args: [bidId] })).filledLots
		return { auction, fund, bid, finalize, filled }
	}

	test('a late oversized floor bid fills only what earlier floor bids leave', async () => {
		const { bid, finalize, filled } = await startAuction()
		const first = await bid(honest, 60n)
		const late = await bid(attacker, 10_000n)
		await finalize()
		expect(await filled(first)).toBe(60n)
		expect(await filled(late)).toBe(TARGET - 60n)
	})

	test('a floor bid after equal demand that already covers the target is refused', async () => {
		const { auction, fund, bid, finalize, filled } = await startAuction()
		const first = await bid(honest, TARGET)
		await fund(attacker, 10_000n)
		await expect(attacker.simulateContract({ abi: auctionArtifact.abi, address: auction, functionName: 'submitBid', args: [10_000n, FLOOR] })).rejects.toThrow('Better bids already exclude this bid')
		await finalize()
		expect(await filled(first)).toBe(TARGET)
	})
	test('#1331 an undersubscribed bid buys only its clearing-price REP', async () => {
		const { auction, bid, finalize } = await startAuction()
		await bid(honest, 1n)
		await finalize()
		const clearing = await client.readContract({ abi: auctionArtifact.abi, address: auction, functionName: 'clearing' })
		expect(clearing.filledLots).toBe(1n)
		expect(clearing.attoRepPerLot).toBe(FLOOR)
		expect(clearing.soldAttoRep).toBe(FLOOR)
		expect(clearing.soldAttoRep).toBe(clearing.filledLots * clearing.attoRepPerLot)
	})
})
