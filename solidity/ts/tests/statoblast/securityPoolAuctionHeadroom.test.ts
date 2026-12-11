import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData } from '@zoltar/core-shared/evm/ethereum'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { DAY, TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { deployContract } from '../../testSupport/deployContract'
import { statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction as auctionArtifact, test_statoblast_CollateralTestToken_CollateralTestToken as tokenArtifact, test_statoblast_RepairAuctionTestHarness_RepairAuctionTestHarness as harnessArtifact } from '../../types/contractArtifact'

describe('auction cumulative collateral headroom', () => {
	const node = useIsolatedAnvilNode()
	beforeAll(async () => {
		await setupTestAccounts(node.getAnvilWindowEthereum())
	})
	test('#1652 exhausted deposit capacity closes the admission quote even for a better price', async () => {
		const client = createWriteClient(node.getAnvilWindowEthereum(), TEST_ADDRESSES[0])
		const token = await deployContract(client, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [18] }))
		const implementation = await deployContract(client, `0x${auctionArtifact.evm.bytecode.object}`)
		const harness = await deployContract(client, encodeDeployData({ abi: harnessArtifact.abi, bytecode: `0x${harnessArtifact.evm.bytecode.object}`, args: [token, implementation] }))
		const maximum = (1n << 128n) - 1n
		// The harness opens at a conservative price of one, where one lot needs ceil(lot / 1e18) REP.
		const floor = (maximum + 10n ** 18n - 1n) / 10n ** 18n
		const now = (await client.getBlock()).timestamp
		const args = [now + 2n * DAY, 2n * floor, maximum, 1n, 1n] as const
		const { result: auction } = await client.simulateContract({ abi: harnessArtifact.abi, address: harness, functionName: 'create', args })
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'create', args }))
		const target = { abi: auctionArtifact.abi, address: auction }
		expect(await client.readContract({ ...target, functionName: 'minimumCollateralAttoRepPerLot' })).toBe(floor)
		expect(await client.readContract({ ...target, functionName: 'maximumAdmissibleBidAttoRepPerLot' })).toBe(2n * floor)
		await writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [client.account.address, maximum] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [auction, maximum] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target, functionName: 'submitBid', args: [1n, 2n * floor] }))
		expect(await client.readContract({ ...target, functionName: 'maximumAdmissibleBidAttoRepPerLot' })).toBe(0n)
		await expect(client.simulateContract({ ...target, functionName: 'submitBid', args: [1n, floor] })).rejects.toThrow('Auction deposits exceed the supported range')
	})
})
