import { useSecurityPoolFixture, unit } from './securityPoolFixture'
import { loadSecurityPoolCapitalSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact, statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact } from '../../types/contractArtifact'
import { describe, expect, test } from 'bun:test'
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

describe('capital lens snapshots', () => {
	const fixture = useSecurityPoolFixture()
	const snapshots = async () => {
		const client = fixture.owner()
		const ledger = fixture.capitalLedger
		const lens = await client.readContract({ abi: capitalArtifact.abi, address: ledger, functionName: 'lens' })
		const [pool, owned] = await Promise.all([client.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'poolState', args: [ledger] }), client.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'ownerState', args: [ledger, client.account.address] })])
		return { client, ledger, lens, pool, owned }
	}
	test('pool and owner snapshots preserve canonical state and drive the SDK with bounded reads', async () => {
		await fixture.prepare()
		const { client, ledger, lens, pool, owned } = await snapshots()
		const [totals, account, collateral, position, settlement] = await Promise.all([
			client.readContract({ abi: capitalArtifact.abi, address: ledger, functionName: 'totals' }),
			client.readContract({ abi: capitalArtifact.abi, address: ledger, functionName: 'ownerAccount', args: [client.account.address] }),
			client.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'ownerCollateral', args: [ledger, client.account.address] }),
			client.readContract({ abi: indexArtifact.abi, address: pool.commitmentIndex, functionName: 'accountOf', args: [owned.account.positionId] }),
			client.readContract({ abi: capitalArtifact.abi, address: ledger, functionName: 'settlement' }),
		])
		expect(pool).toMatchObject({ securityPool: fixture.securityPool, totalPledgedAttoRep: totals[0], totalCommitmentAttoEth: totals[1], healthyCommitmentAttoEth: totals[2], priceValid: true, forkTime: 0n, forkChoiceDeadline: 0n })
		expect(pool.availableMintCapacityAttoEth).toBe(await client.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'availableMintCapacity', args: [pool.universeId] }))
		expect(owned.account).toEqual(account)
		expect(owned.position).toEqual(position)
		expect([owned.principal, owned.commitment, owned.withdrawable]).toEqual([...collateral])
		expect(owned.accruedFeesAttoEth).toBe(account.feesAttoEth + position.ethFees)
		const snapshot = await loadSecurityPoolCapitalSnapshot({ client, securityPool: fixture.securityPool, owner: client.account.address })
		expect(snapshot).toMatchObject({ ownerPrincipalAttoRep: owned.principal, ownerCommitmentAttoEth: owned.commitment, withdrawableAttoRep: owned.withdrawable, accruedFeesAttoEth: owned.accruedFeesAttoEth, availableMintCapacityAttoEth: pool.availableMintCapacityAttoEth })
	})
	test('idle, queued retirement and stale snapshots retain their distinct meanings', async () => {
		const initial = await snapshots()
		expect(initial.owned).toMatchObject({ principal: 0n, commitment: 0n, withdrawable: 0n, accruedFeesAttoEth: 0n })
		expect(initial.owned.account.positionId).toBe(0n)
		await fixture.prepare()
		await fixture.mint()
		await fixture.authorize(0n)
		const queued = await snapshots()
		expect(queued.owned.position.batch).not.toBe(0n)
		expect(queued.owned.retirement).toEqual(await queued.client.readContract({ abi: indexArtifact.abi, address: queued.pool.commitmentIndex, functionName: 'previewRetirement', args: [queued.owned.account.positionId, queued.pool.conservativePrice, queued.pool.demandAttoEth] }))
		const validUntil = queued.pool.priceValidUntil
		const now = (await queued.client.getBlock()).timestamp
		await fixture.base.mockWindow.advanceTime(BigInt(validUntil) - now + 1n)
		const stale = await snapshots()
		expect(stale.pool.priceValid).toBe(false)
		expect(stale.pool.healthyCommitmentAttoEth).toBe(0n)
		expect(stale.owned.withdrawable).toBe(stale.owned.account.freeAttoRep + stale.owned.position.releasedRep)
		expect(stale.owned.principal).toBe(1_000n * unit)
	})
	test('fork snapshots retain coordinator windows and exported owner guards', async () => {
		await fixture.prepare()
		await fixture.mint()
		await fixture.forkAndStartYesBranch(async () => {
			const { pool, owned } = await snapshots()
			expect(pool.forkTime).toBeGreaterThan(0n)
			expect(pool.frozen).toBe(true)
			expect(pool.forkChoiceDeadline).toBeGreaterThan(pool.forkTime)
			expect(pool.forkRecapitalizationDeadline).toBeGreaterThan(pool.forkChoiceDeadline)
			expect(owned.exported).toBe(true)
			expect(owned.withdrawable).toBe(owned.account.freeAttoRep + owned.position.releasedRep)
		})
	})
})
