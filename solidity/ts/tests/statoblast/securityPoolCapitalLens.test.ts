import { expect, test } from 'bun:test'
import { statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact, statoblast_securityPool_capital_SecurityPoolCapitalLens_SecurityPoolCapitalLens as lensArtifact } from '../../types/contractArtifact'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { deployCapitalLedgerHarness, fundCapitalOwners } from './securityPoolCapitalTestComponents'

const { getAnvilWindowEthereum } = useIsolatedAnvilNode()

test('a stateless capital lens reads the selected ledger without inheriting its bindings or custody', async () => {
	const ethereum = getAnvilWindowEthereum()
	await setupTestAccounts(ethereum)
	const owner = createWriteClient(ethereum, TEST_ADDRESSES[0])
	const first = await deployCapitalLedgerHarness(owner)
	const second = await deployCapitalLedgerHarness(owner)
	await fundCapitalOwners(owner, first, [owner], 123n)
	await writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: first.ledger, functionName: 'deposit', args: [123n] }))
	const lens = await owner.readContract({ abi: capitalArtifact.abi, address: first.ledger, functionName: 'lens' })
	expect(lens).not.toBe(first.ledger)
	expect(await owner.getCode({ address: lens })).toBeDefined()
	expect([...(await owner.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'ownerCollateral', args: [first.ledger, owner.account.address] }))]).toEqual([123n, 0n, 123n])
	expect([...(await owner.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'ownerCollateral', args: [second.ledger, owner.account.address] }))]).toEqual([0n, 0n, 0n])
	expect(capitalArtifact.abi.some(item => item.type === 'function' && ['ownerCollateral', 'repairAuctionPositions'].includes(item.name))).toBe(false)
})
