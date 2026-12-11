import { collateralBalance } from './burnEvidence'
import { beforeAll, describe, expect, test } from 'bun:test'
import { decodeEventLog, encodeDeployData, keccak256, type Address, type Hash } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate as delegateArtifact,
	statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact,
	test_statoblast_CapitalRepairAuctionHarness_CapitalRepairAuctionHarness as harnessArtifact,
	test_statoblast_CapitalRepairAuctionHarness_CapitalRepairAuctionAdapterMock as adapterArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { deployCapitalTestComponents } from './securityPoolCapitalTestComponents'

const ATTO_ETH_PER_ETH = 10n ** 18n
const LOT = 10n ** 15n
// The multiplier is 10500; 21 divides REP per lot, making its initial floor exact.
const REP = 2_100_000_000_000_000n

describe('Statoblast: individually owned lazy auction capital', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let caller: WriteClient
	let first: WriteClient
	let second: WriteClient
	let harness: Address
	let capital: Address
	let index: Address
	let adapter: Address
	let token: Address
	const call = (functionName: 'installRepairAuction', rep = REP, lot = LOT) => writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName, args: [adapter, 3n, rep, lot] }))
	const position = (id: bigint) => caller.readContract({ abi: indexArtifact.abi, address: index, functionName: 'accountOf', args: [id] })
	const owner = (address: Address) => caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'ownerAccount', args: [address] })
	const unclaimed = (holder: Address) => caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'unclaimedRepairAuctionBids', args: [holder] })
	const bidPosition = async (id: bigint) => {
		const [result] = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionPositions', args: [[id]] })
		if (result === undefined) throw new Error('Bid position missing')
		return result
	}
	const materialize = (id: bigint) => writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimRepairAuctionBids', args: [[id]] }))
	const setPrice = async (price: bigint, seconds = 100_000n) => {
		const now = (await caller.getBlock()).timestamp
		return writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setPrice', args: [price, Number(now + seconds)] }))
	}
	type Choice = { rep: bigint; commitment: bigint; batch: bigint; remainingCommitment: bigint; retirementOrder: bigint }
	/** Import a branch choice for `holder` during the import phase, with its custody. */
	const importChoice = async (holder: Address, choice: Choice, target = 10_000n) => {
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [capital, choice.rep] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importChoice', args: [holder, choice, target] }))
	}
	const active = (rep: bigint, commitment: bigint): Choice => ({ rep, commitment, batch: 0n, remainingCommitment: 0n, retirementOrder: 0n })
	const activate = async (demand = 3n * LOT) => {
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [capital, 3n * REP] }))
		await call('installRepairAuction')
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'finishImport', args: [demand] }))
	}

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		caller = createWriteClient(ethereum, TEST_ADDRESSES[0])
		first = createWriteClient(ethereum, TEST_ADDRESSES[1])
		second = createWriteClient(ethereum, TEST_ADDRESSES[2])
		const components = await deployCapitalTestComponents(caller)
		if (components.contractAddress === undefined) throw new Error('Test components missing')
		const deployed = await caller.waitForTransactionReceipt({ hash: await caller.sendTransaction({ data: encodeDeployData({ abi: harnessArtifact.abi, bytecode: `0x${harnessArtifact.evm.bytecode.object}`, args: [components.contractAddress] }) }) })
		if (deployed.contractAddress === undefined) throw new Error('Capital auction harness missing')
		harness = deployed.contractAddress
		capital = await caller.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'ledger' })
		index = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'commitmentIndex' })
		token = await caller.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'token' })
		const auction = await caller.waitForTransactionReceipt({ hash: await caller.sendTransaction({ data: encodeDeployData({ abi: adapterArtifact.abi, bytecode: `0x${adapterArtifact.evm.bytecode.object}`, args: [capital] }) }) })
		if (auction.contractAddress === undefined) throw new Error('Auction adapter missing')
		adapter = auction.contractAddress
		await expect(caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [1n, first.account.address, 2n] })).rejects.toThrow('Only the repair auction')
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setRepairAuction', args: [adapter] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [1n, first.account.address, 2n] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [2n, second.account.address, 1n] }))
		await setPrice(ATTO_ETH_PER_ETH)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'beginImport' }))
		await setBaselineSnapshot()
	})

	test('installation requires real collateral, valid lot precision and the fork authority', async () => {
		const delegate = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionDelegate' })
		await expect(caller.writeContract({ abi: delegateArtifact.abi, address: delegate, functionName: 'install', args: [adapter, 3n, REP, LOT] })).rejects.toThrow('Only capital delegatecall')
		await expect(caller.writeContract({ abi: delegateArtifact.abi, address: delegate, functionName: 'claimBid', args: [1n] })).rejects.toThrow('Only capital delegatecall')
		await expect(call('installRepairAuction')).rejects.toThrow('Auction principal unfunded')
		await expect(call('installRepairAuction', REP + 1n)).rejects.toThrow('Auction collateral ratio rounds per vault')
		await expect(call('installRepairAuction', REP, LOT - 1n)).rejects.toThrow('Invalid auction cohort')
		await expect(caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'installRepairAuctionCohort', args: [adapter, 3n, REP, LOT] })).rejects.toThrow('Only fork authority')
		await activate()
		await expect(call('installRepairAuction')).rejects.toThrow('Auction cohort installation unavailable')
	})

	test('unclaimed winners count fully and detach only their own principal and fees', async () => {
		await activate()
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'totals' })).toMatchObject({ rep: 3n * REP, commitment: 3n * LOT, healthy: 3n * LOT })
		// Unclaimed lots stay in the cohort; the bidder's own account shows only what it holds.
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'ownerCollateral', args: [first.account.address] })).toMatchObject({ principal: 0n, commitment: 0n, withdrawable: 0n })
		expect(await unclaimed(first.account.address)).toBe(1n)
		// Bids choose no health target; winning lots arrive at the protocol floor.
		expect((await owner(first.account.address)).targetHealthFactorBps).toBe(0n)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditFees', value: 30n }))
		// Crediting earned fees moves no collateral: the harness plays the settlement that keeps it.
		expect(await collateralBalance(caller, harness, capital)).toBe(0n)
		expect(await bidPosition(1n)).toMatchObject({ principal: 2n * REP, commitment: 2n * LOT, earnedAttoEth: 20n, claimed: false })
		await materialize(1n)
		const firstOwner = await owner(first.account.address)
		expect(firstOwner).toMatchObject({ targetHealthFactorBps: 0n, feesAttoEth: 20n })
		expect(await position(firstOwner.positionId)).toMatchObject({ rep: 2n * REP, commitment: 2n * LOT })
		expect(await position(1n)).toMatchObject({ rep: REP, commitment: LOT })
		await materialize(2n)
		expect((await owner(second.account.address)).feesAttoEth).toBe(10n)
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'totals' })).toMatchObject({ rep: 3n * REP, commitment: 3n * LOT, healthy: 3n * LOT })
		await materialize(1n)
		expect(await owner(first.account.address)).toEqual(firstOwner)
	})

	test('materialization requires no ETH and preserves every winning commitment', async () => {
		await activate()
		await materialize(1n)
		const id = (await owner(first.account.address)).positionId
		expect(await position(id)).toMatchObject({ rep: 2n * REP, commitment: 2n * LOT })
		expect(await collateralBalance(caller, harness, capital)).toBe(0n)
		expect(await collateralBalance(caller, harness, adapter)).toBe(0n)
		expect((await owner(second.account.address)).positionId).toBe(0n)
	})

	test('a materialized distressed winner keeps the original liquidation start and other winners remain unchanged', async () => {
		await activate()
		await setPrice(3n * ATTO_ETH_PER_ETH)
		const started = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationStarted', args: [1n] })
		await getAnvilWindowEthereum().advanceTime(3601n)
		await materialize(1n)
		const id = (await owner(first.account.address)).positionId
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationStarted', args: [id] })).toBe(started)
		expect(await bidPosition(2n)).toMatchObject({ principal: REP, commitment: LOT, liquidationStarted: started, claimed: false })
		await expect(writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOver', args: [1n, LOT, 0n, 0n] }))).rejects.toThrow('Claim an individual repair auction bid')
		await expect(writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [adapter] }))).rejects.toThrow()
	})

	const setCommitment = (client: WriteClient, commitment: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'setCommitment', args: [commitment] }))

	test('a minimum winner retires ordinarily when demand is zero without releasing REP through a cure', async () => {
		await activate(0n)
		await setPrice(3n * ATTO_ETH_PER_ETH)
		const callerBefore = await owner(caller.account.address)
		await materialize(2n)
		const hash = await setCommitment(second, 0n)
		const receipt = await caller.getTransactionReceipt({ hash })
		expect(receipt.logs.some(log => log.topics[0] === keccak256('CommitmentCured(uint96,uint256)'))).toBe(false)
		const secondOwner = await owner(second.account.address)
		expect((await position(secondOwner.positionId)).commitment).toBe(0n)
		// Zero demand lets the ordinary queue release the lot; owner settlement credits its REP.
		expect((await position(secondOwner.positionId)).releasedRep).toBe(REP)
		await writeContractAndWait(second, () => second.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimEarnings', args: [second.account.address] }))
		expect((await owner(second.account.address)).freeAttoRep).toBe(REP)
		expect(await owner(caller.account.address)).toEqual(callerBefore)
		expect(await caller.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [capital] })).toBe(3n * REP)
		expect(await position(1n)).toMatchObject({ rep: 2n * REP, commitment: 2n * LOT })
		expect((await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionCohort' }))[2]).toBe(2n)
	})

	test('a cure never removes more than spare capacity and leaves each residual fully backed', async () => {
		await activate(2n * LOT)
		// At price 4 the first lot's deficit is a whole minimum, so the owner's reduction is cured
		// rather than queued; a smaller deficit would queue (#1449).
		await setPrice(4n * ATTO_ETH_PER_ETH)
		await materialize(1n)
		const firstId = (await owner(first.account.address)).positionId
		await setCommitment(first, LOT)
		const cured = await position(firstId)
		expect(cured).toMatchObject({ rep: 2n * REP, commitment: LOT, batch: 0n })
		const required = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'requiredRep', args: [cured.commitment, 10_000n] })
		expect(cured.rep).toBeGreaterThanOrEqual(required)
		expect((await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'totals' })).commitment).toBe(2n * LOT)
		// Demand now consumes every remaining commitment, so the second winner's exit can only wait in the queue.
		await materialize(2n)
		const secondId = (await owner(second.account.address)).positionId
		await setCommitment(second, 0n)
		expect(await position(secondId)).toMatchObject({ rep: REP, commitment: LOT })
		expect((await position(secondId)).batch).not.toBe(0n)
		expect((await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'totals' })).commitment).toBe(2n * LOT)
		expect((await owner(caller.account.address)).feesAttoEth).toBe(0n)
		// Once healthy commitment covers the returned demand, the queued unbacked exit completes with all its REP.
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setDemand', args: [LOT] }))
		expect(await position(secondId)).toMatchObject({ commitment: LOT, releasedRep: 0n })
		await writeContractAndWait(second, () => second.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'serveRetirement', args: [secondId] }))
		expect(await position(secondId)).toMatchObject({ commitment: 0n, releasedRep: REP })
	})

	test('materialization pays nothing regardless of gas price', async () => {
		await activate(0n)
		await setPrice(3n * ATTO_ETH_PER_ETH)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimRepairAuctionBids', args: [[2n]], gasPrice: 10n ** 9n }))
		expect((await owner(caller.account.address)).feesAttoEth).toBe(0n)
		expect(await collateralBalance(caller, harness, adapter)).toBe(0n)
		expect(await position(1n)).toMatchObject({ rep: 2n * REP, commitment: 2n * LOT })
		expect((await position((await owner(second.account.address)).positionId)).commitment).toBe(LOT)
	})

	test('a healthy winner keeping its commitment removes nothing and pays nothing', async () => {
		await activate(0n)
		await materialize(2n)
		const id = (await owner(second.account.address)).positionId
		await setCommitment(second, LOT)
		expect(await position(id)).toMatchObject({ rep: REP, commitment: LOT })
		expect((await owner(caller.account.address)).feesAttoEth).toBe(0n)
	})

	test.each([false, true])('a funded repair moves only its target takeover reward, preserves another winner’s fees and exports each owner’s held position (expired=%s)', async expired => {
		await activate()
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditFees', value: 30n }))
		await setPrice(6n * ATTO_ETH_PER_ETH, expired ? 60n : 100_000n)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [caller.account.address, 3n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [capital, 3n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'deposit', args: [3n * REP] }))
		if (expired) await getAnvilWindowEthereum().advanceTime(61n)
		const bounds = { maximumOwnerPrincipal: 5n * REP, maximumOwnerCommitment: LOT, expectedTargetHealthFactorBps: 10_000n, expectedAcceptedPriceEpoch: await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'acceptedPriceEpoch' }), expectedSourceBatch: 0n }
		await expect(caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOverRepairAuctionBid', args: [1n, LOT, 0n, 3n * REP, { ...bounds, maximumOwnerPrincipal: 3n * REP - 1n }] })).rejects.toThrow('Takeover owner principal exceeds limit')
		expect((await owner(first.account.address)).positionId).toBe(0n)
		expect((await caller.readContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'bidPosition', args: [1n] })).claimed).toBe(false)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOverRepairAuctionBid', args: [1n, LOT, 0n, 3n * REP, bounds] }))
		const acquired = await position((await owner(caller.account.address)).positionId)
		const firstAccount = await owner(first.account.address)
		const remaining = await position(firstAccount.positionId)
		expect(acquired.commitment).toBe(LOT)
		expect(acquired.rep + remaining.rep + firstAccount.freeAttoRep).toBe(5n * REP)
		expect(remaining.commitment).toBe(LOT)
		expect(firstAccount.feesAttoEth).toBe(20n)
		const [taken, untouched] = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionPositions', args: [[1n, 2n]] })
		expect(taken).toMatchObject({ bidder: first.account.address, claimed: true })
		expect(untouched).toMatchObject({ principal: REP, commitment: LOT, earnedAttoEth: 10n, claimed: false })
		expect(await position(1n)).toMatchObject({ rep: REP, commitment: LOT })
		await expect(caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOverRepairAuctionBid', args: [2n, LOT, 0n, 0n, bounds] })).rejects.toThrow('Receiver collateral insufficient')
		expect((await owner(second.account.address)).positionId).toBe(0n)
		// INV-63: the claim credited both winning lots to the bidder, but fork export
		// carries each owner's position as held after settlement, not the credited lots.
		const forkTime = (await caller.getBlock()).timestamp
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setFork', args: [forkTime] }))
		for (const holder of [first.account.address, caller.account.address]) {
			expect(await unclaimed(holder)).toBe(0n)
			const { result } = await caller.simulateContract({ abi: capitalArtifact.abi, address: capital, functionName: 'exportChoice', args: [holder], account: harness })
			await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [holder] }))
			const [choice] = result
			const held = await position((await owner(holder)).positionId)
			expect(choice).toMatchObject({ rep: held.rep, commitment: LOT })
		}
		expect((await owner(first.account.address)).positionId).toBe(firstAccount.positionId)
		await expect(caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [second.account.address] })).rejects.toThrow('Claim repair auction bids before choosing')
	})

	test('each bid earns the same fees in every claim order, matching its preview, and floors never overpay', async () => {
		const third = createWriteClient(getAnvilWindowEthereum(), TEST_ADDRESSES[3])
		await writeContractAndWait(caller, () => caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [3n, third.account.address, 3n] }))
		// Bids 1, 2 and 3 win 2, 1 and 3 lots.
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [capital, 6n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'installRepairAuction', args: [adapter, 6n, REP, LOT] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'finishImport', args: [6n * LOT] }))
		const credit = 100n
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditFees', value: credit }))
		const bidders = new Map([
			[1n, first.account.address],
			[2n, second.account.address],
			[3n, third.account.address],
		])
		const fees = async (id: bigint) => {
			const bidder = bidders.get(id)
			if (bidder === undefined) throw new Error('Bidder missing')
			return (await owner(bidder)).feesAttoEth
		}
		const orders = [
			[1n, 2n, 3n],
			[1n, 3n, 2n],
			[2n, 1n, 3n],
			[2n, 3n, 1n],
			[3n, 1n, 2n],
			[3n, 2n, 1n],
		]
		const ethereum = getAnvilWindowEthereum()
		const earnedByOrder: bigint[][] = []
		for (const order of orders) {
			const saved = await ethereum.requestRaw({ method: 'evm_snapshot', params: [] })
			if (typeof saved !== 'string') throw new Error('Snapshot identifier missing')
			const earned = new Map<bigint, bigint>()
			for (const id of order) {
				const preview = (await bidPosition(id)).earnedAttoEth
				const before = await fees(id)
				await materialize(id)
				const paid = (await fees(id)) - before
				expect(paid).toBe(preview)
				earned.set(id, paid)
			}
			const cohort = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionCohort' })
			const paid = [...earned.values()].reduce((sum, value) => sum + value, 0n)
			// The cohort is empty; only the floors' dust stays unallocated, below one attoETH per bid plus one.
			expect(cohort[2]).toBe(0n)
			expect(paid + cohort[5]).toBe(credit)
			expect(cohort[5]).toBeLessThan(BigInt(order.length) + 1n)
			earnedByOrder.push([1n, 2n, 3n].map(id => earned.get(id) ?? -1n))
			if ((await ethereum.requestRaw({ method: 'evm_revert', params: [saved] })) !== true) throw new Error('Snapshot revert failed')
		}
		// 100 attoETH over 6 lots: each lot owns 16.67, floored per bid.
		for (const earned of earnedByOrder) expect(earned).toEqual([33n, 16n, 49n])
	})

	test('new income keeps its original ownership when another bidder claims first', async () => {
		await activate()
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditFees', value: 30n }))
		await materialize(1n)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditFees', value: 30n }))
		await materialize(2n)
		await writeContractAndWait(first, () => first.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimEarnings', args: [first.account.address] }))
		expect((await owner(second.account.address)).feesAttoEth).toBe(20n)
		expect((await owner(first.account.address)).feesAttoEth).toBe(0n)
		// The first owner has claimed 40 attoETH; only the second owner
		// still owns the remaining 20 attoETH in capital custody.
		expect(await collateralBalance(caller, harness, capital)).toBe(20n)
	})

	test('frozen ownership detaches after backing migration without moving principal or changing the snapshot', async () => {
		await activate()
		const timestamp = (await caller.getBlock()).timestamp
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setFork', args: [timestamp] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'releaseForkBacking' }))
		expect(await caller.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [capital] })).toBe(0n)
		await materialize(1n)
		// The harness plays the fork coordinator, which keeps the totals the ledger froze.
		expect(await caller.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'frozenBackingAttoRep' })).toBe(3n * REP)
		expect(await caller.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'frozenCommitmentAttoEth' })).toBe(3n * LOT)
		expect(await caller.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [capital] })).toBe(0n)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [first.account.address] }))
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'exported', args: [first.account.address] })).toBe(true)
		expect(await position(1n)).toMatchObject({ rep: REP, commitment: LOT })
	})

	test('a late unchosen winner cannot revive migrated principal', async () => {
		await activate()
		const timestamp = (await caller.getBlock()).timestamp
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setFork', args: [timestamp] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'releaseForkBacking' }))
		await getAnvilWindowEthereum().advanceTime(8n * 7n * 86_400n + 1n)
		await materialize(2n)
		await expect(second.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'withdrawPrincipal', args: [REP, second.account.address] })).rejects.toThrow('Capital universe inactive')
		expect(await caller.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [capital] })).toBe(0n)
	})
	const liquidationStarted = (id: bigint) => caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationStarted', args: [id] })
	const cohortId = async () => (await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'repairAuctionCohort' }))[1]

	test('winning lots merge into the bidder’s distressed position, which keeps its own liquidation start', async () => {
		// The imported position holds 1 ETH of commitment per REP lot: unhealthy above price 1, the lots above 2.
		await importChoice(first.account.address, active(REP, 2n * LOT))
		await activate()
		const existing = (await owner(first.account.address)).positionId
		await setPrice((3n * ATTO_ETH_PER_ETH) / 2n)
		const existingStart = await liquidationStarted(existing)
		expect(existingStart).not.toBe(0n)
		expect(await liquidationStarted(await cohortId())).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await setPrice(3n * ATTO_ETH_PER_ETH)
		const cohortStart = await liquidationStarted(await cohortId())
		expect(cohortStart).toBeGreaterThan(existingStart)
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'ownerCollateral', args: [first.account.address] })).toMatchObject({ principal: REP, commitment: 2n * LOT })
		const hash = await materialize(1n)
		const receipt = await caller.getTransactionReceipt({ hash })
		expect(receipt.logs.filter(log => log.topics[0] === keccak256('RepairAuctionBidClaimed(uint256,address,uint96,uint256,uint256)'))).toHaveLength(1)
		const account = await owner(first.account.address)
		expect(account.positionId).toBe(existing)
		expect(await position(existing)).toMatchObject({ rep: 3n * REP, commitment: 4n * LOT, batch: 0n })
		// The receiver's open liquidation neither restarts nor takes the lots' clock.
		expect(await liquidationStarted(existing)).toBe(existingStart)
		expect(await unclaimed(first.account.address)).toBe(0n)
		expect(await bidPosition(2n)).toMatchObject({ liquidationStarted: cohortStart, claimed: false })
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'totals' })).toMatchObject({ rep: 4n * REP, commitment: 5n * LOT })
	})

	const liquidationElapsed = (id: bigint) => caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationElapsed', args: [id] })
	const blockTime = async (hash: Hash) => (await caller.getBlock({ blockNumber: (await caller.getTransactionReceipt({ hash })).blockNumber })).timestamp
	const fundKeeper = async (amount: bigint) => {
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [caller.account.address, amount] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [capital, amount] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'deposit', args: [amount] }))
	}
	const takeoverReward = async (hash: Hash) => {
		const receipt = await caller.getTransactionReceipt({ hash })
		const log = receipt.logs.find(entry => entry.topics[0] === keccak256('CommitmentTakenOver(uint96,uint96,uint256,uint256)'))
		if (log === undefined) throw new Error('Takeover event missing')
		const event = decodeEventLog({ abi: capitalArtifact.abi, topics: log.topics, data: log.data })
		if (event.eventName !== 'CommitmentTakenOver') throw new Error('Unexpected takeover event')
		return event.args.takeoverRewardAttoRep
	}

	test('a third-party claim of long-distressed lots starts a fresh auction for the healthy receiver (#1810)', async () => {
		// The imported position stays healthy up to price 6, the lots up to 2, and the merged position up to 10/3.
		await importChoice(first.account.address, active(3n * REP, LOT))
		// Demand equals all commitment, so no spare lets a takeover cure instead.
		await activate(4n * LOT)
		const existing = (await owner(first.account.address)).positionId
		// At 5.5 a takeover moves at least the one-lot minimum commitment.
		const PRICE = (11n * ATTO_ETH_PER_ETH) / 2n
		await setPrice(PRICE)
		expect(await liquidationStarted(await cohortId())).not.toBe(0n)
		expect(await liquidationStarted(existing)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await setPrice(PRICE)
		// The lots' own auction is fully vested.
		expect(await liquidationElapsed(await cohortId())).toBeGreaterThanOrEqual(3600n)
		// `caller` is not the bidder: anyone can claim a winning bid.
		const mergedAt = await blockTime(await materialize(1n))
		expect(await position(existing)).toMatchObject({ rep: 5n * REP, commitment: 3n * LOT })
		expect(await liquidationStarted(existing)).toBe(mergedAt)
		expect(await liquidationElapsed(existing)).toBe(0n)
		await fundKeeper(10n * REP)
		const hash = await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOver', args: [existing, 3n * LOT, 0n, 10n * REP] }))
		// The reward vests from the merge, not from the lots' older distress.
		const elapsed = (await blockTime(hash)) - mergedAt
		expect(elapsed).toBeLessThan(60n)
		expect(await takeoverReward(hash)).toBeLessThanOrEqual((5n * REP * elapsed) / 3600n)
	})

	test('only a claim into a position healthy at the latest report restarts its auction; later claims keep that clock', async () => {
		// A third winning bid lets the same bidder claim twice.
		await writeContractAndWait(caller, () => caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [3n, first.account.address, 1n] }))
		await importChoice(first.account.address, active(3n * REP, LOT))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [capital, 4n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'installRepairAuction', args: [adapter, 4n, REP, LOT] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'finishImport', args: [5n * LOT] }))
		const existing = (await owner(first.account.address)).positionId
		await setPrice(4n * ATTO_ETH_PER_ETH)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await setPrice(4n * ATTO_ETH_PER_ETH)
		const mergedAt = await blockTime(await materialize(1n))
		expect(await liquidationStarted(existing)).toBe(mergedAt)
		await getAnvilWindowEthereum().advanceTime(1800n)
		await setPrice(4n * ATTO_ETH_PER_ETH)
		await materialize(3n)
		expect(await position(existing)).toMatchObject({ rep: 6n * REP, commitment: 4n * LOT })
		expect(await liquidationStarted(existing)).toBe(mergedAt)
		expect(await liquidationElapsed(existing)).toBeGreaterThanOrEqual(1800n)
		expect(await unclaimed(first.account.address)).toBe(0n)
	})

	test('a merge healthy at a fresh price ends the receiver’s liquidation, so the next adverse report starts a new auction (#1812)', async () => {
		// The imported position is healthy up to price 1, the lots up to 2 and the merged position up to 1.5.
		await importChoice(first.account.address, active(REP, 2n * LOT))
		await activate(5n * LOT)
		const existing = (await owner(first.account.address)).positionId
		await setPrice((5n * ATTO_ETH_PER_ETH) / 4n)
		expect(await liquidationStarted(existing)).not.toBe(0n)
		await getAnvilWindowEthereum().advanceTime(7200n)
		await setPrice((5n * ATTO_ETH_PER_ETH) / 4n)
		await materialize(1n)
		expect(await liquidationStarted(existing)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(86_400n)
		const reportedAt = await blockTime(await setPrice((7n * ATTO_ETH_PER_ETH) / 4n))
		expect(await liquidationStarted(existing)).toBe(reportedAt)
		expect(await liquidationElapsed(existing)).toBe(0n)
	})

	test('lots that join a healthy merged position clear its distress at the observed price', async () => {
		await importChoice(first.account.address, active(10n * REP, LOT))
		await activate()
		const existing = (await owner(first.account.address)).positionId
		await setPrice(3n * ATTO_ETH_PER_ETH)
		expect(await liquidationStarted(await cohortId())).not.toBe(0n)
		await materialize(1n)
		expect(await liquidationStarted(existing)).toBe(0n)
		await expect(caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOver', args: [existing, LOT, 0n, 0n] })).rejects.toThrow()
	})

	test('a merge into a position under liquidation keeps its clock and the penalty already paid', async () => {
		// The imported position becomes unhealthy above price 6, the lots above 2.
		await importChoice(first.account.address, active(6n * REP, 2n * LOT))
		await activate(5n * LOT)
		const existing = (await owner(first.account.address)).positionId
		await setPrice(3n * ATTO_ETH_PER_ETH)
		const cohortStart = await liquidationStarted(await cohortId())
		expect(cohortStart).not.toBe(0n)
		await getAnvilWindowEthereum().advanceTime(600n)
		await setPrice(7n * ATTO_ETH_PER_ETH)
		expect(await liquidationStarted(existing)).toBeGreaterThan(cohortStart)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await setPrice(7n * ATTO_ETH_PER_ETH)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [caller.account.address, 10n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [capital, 10n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'deposit', args: [10n * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOver', args: [existing, LOT, 0n, 10n * REP] }))
		const paid = await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationPenaltyPaid', args: [existing] })
		expect(paid).toBeGreaterThan(0n)
		expect((await position(existing)).commitment).toBe(LOT)
		const existingStart = await liquidationStarted(existing)
		await materialize(1n)
		expect(await liquidationStarted(existing)).toBe(existingStart)
		// Without carrying the payment, the same clock would reopen the whole penalty on REP that already paid it.
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationPenaltyPaid', args: [existing] })).toBe(paid)
	})

	test('a restarted auction does not reuse a penalty paid in an earlier liquidation from the same report', async () => {
		// The imported position becomes unhealthy above price 6, the lots above 2.
		await importChoice(first.account.address, active(6n * REP, 2n * LOT))
		await activate(5n * LOT)
		const existing = (await owner(first.account.address)).positionId
		await setPrice(3n * ATTO_ETH_PER_ETH)
		await getAnvilWindowEthereum().advanceTime(600n)
		// The position's liquidation and its later restart both use this, the latest, report.
		await setPrice(7n * ATTO_ETH_PER_ETH)
		await getAnvilWindowEthereum().advanceTime(1800n)
		await fundKeeper(10n * REP)
		const takeover = await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'takeOver', args: [existing, LOT, 0n, 10n * REP] }))
		// The paid penalty stays recorded against this report's observation.
		expect(await takeoverReward(takeover)).toBeGreaterThan(0n)
		// Rescue to 4 REP for 1 ETH: healthy up to 8, while the merge below is healthy only up to 4.
		const rescue = 4n * REP - (await position(existing)).rep
		if (rescue > 0n) {
			await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [first.account.address, rescue] }))
			await writeContractAndWait(first, () => first.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [capital, rescue] }))
			await writeContractAndWait(first, () => first.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'deposit', args: [rescue] }))
		}
		expect(await liquidationStarted(existing)).toBe(0n)
		const mergedAt = await blockTime(await materialize(1n))
		expect(await liquidationStarted(existing)).toBe(mergedAt)
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'liquidationPenaltyPaid', args: [existing] })).toBe(0n)
	})

	test.each([1n, 2n])('lots merged into a queued retirement (batch %s) keep the owner’s requested reduction', async batch => {
		await importChoice(first.account.address, { rep: 4n * REP, commitment: 2n * LOT, batch, remainingCommitment: LOT, retirementOrder: 1n })
		await activate(0n)
		const existing = (await owner(first.account.address)).positionId
		const preview = (id: bigint) => caller.readContract({ abi: indexArtifact.abi, address: index, functionName: 'previewRetirement', args: [id, ATTO_ETH_PER_ETH, 0n] })
		expect((await preview(existing)).commitmentReduction).toBe(LOT)
		await materialize(1n)
		const merged = await position(existing)
		expect(merged).toMatchObject({ rep: 6n * REP, commitment: 4n * LOT, remainingCommitment: 3n * LOT })
		expect(merged.batch).not.toBe(0n)
		expect((await preview(existing)).commitmentReduction).toBe(LOT)
		await writeContractAndWait(first, () => first.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'serveRetirement', args: [existing] }))
		// Serving the request removes only the requested reduction; the winning lots stay committed.
		expect(await position(existing)).toMatchObject({ rep: 6n * REP, commitment: 3n * LOT, batch: 0n })
	})

	test('a bidder with unclaimed bids cannot choose a fork branch until each one is claimed', async () => {
		await activate()
		const timestamp = (await caller.getBlock()).timestamp
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setFork', args: [timestamp] }))
		await expect(writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [first.account.address] }))).rejects.toThrow('Claim repair auction bids before choosing')
		// Claims work on the frozen ledger, and then the choice exports the claimed lots.
		await materialize(1n)
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [first.account.address] }))
		const account = await owner(first.account.address)
		expect(await position(account.positionId)).toMatchObject({ rep: 2n * REP, commitment: 2n * LOT })
		expect(await caller.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'exported', args: [first.account.address] })).toBe(true)
	})

	test('a bid that won nothing is claimed without a position and stops blocking fork choices', async () => {
		await writeContractAndWait(caller, () => caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [3n, caller.account.address, 0n] }))
		await activate()
		expect(await unclaimed(caller.account.address)).toBe(1n)
		await materialize(3n)
		expect(await unclaimed(caller.account.address)).toBe(0n)
		expect((await owner(caller.account.address)).positionId).toBe(0n)
		expect(await bidPosition(3n)).toMatchObject({ bidder: caller.account.address, claimed: true, principal: 0n })
		// A repeated claim changes nothing.
		await materialize(3n)
		expect(await unclaimed(caller.account.address)).toBe(0n)
		await expect(caller.simulateContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimRepairAuctionBids', args: [[99n]] })).rejects.toThrow('Auction bid missing')
	})

	test('one bidder may place many bids, claimed in any batches at a cost that does not grow with them', async () => {
		const many = 20n
		for (let id = 100n; id < 100n + many; id++) await writeContractAndWait(caller, () => caller.writeContract({ abi: adapterArtifact.abi, address: adapter, functionName: 'setBid', args: [id, caller.account.address, 1n] }))
		const lots = 3n + many
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'mint', args: [capital, lots * REP] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'installRepairAuction', args: [adapter, lots, REP, LOT] }))
		await writeContractAndWait(caller, () => caller.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'finishImport', args: [lots * LOT] }))
		expect(await unclaimed(caller.account.address)).toBe(many)
		const gasOf = async (ids: bigint[]) => (await caller.getTransactionReceipt({ hash: await writeContractAndWait(caller, () => caller.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimRepairAuctionBids', args: [ids] })) })).gasUsed
		// The first claim creates the bidder's position; every later claim merges one bid into it.
		await gasOf([100n])
		const secondClaim = await gasOf([101n])
		await gasOf(Array.from({ length: 17 }, (_, index) => 102n + BigInt(index)))
		expect(await unclaimed(caller.account.address)).toBe(1n)
		const lastClaim = await gasOf([119n])
		// No path loops over the bidder's bids, so the last claim costs no more than an early one.
		expect(lastClaim).toBeLessThan(secondClaim + 30_000n)
		expect(await unclaimed(caller.account.address)).toBe(0n)
		const account = await owner(caller.account.address)
		expect(await position(account.positionId)).toMatchObject({ rep: many * REP, commitment: many * LOT })
	})
})
