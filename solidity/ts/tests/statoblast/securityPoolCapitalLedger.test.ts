import { beforeAll, describe, expect, test } from 'bun:test'
import { decodeEventLog, parseAbi, toEventSelector, type Address } from '@zoltar/core-shared/evm/ethereum'
import { buildSecurityPoolCapitalTakeOverRequest } from '@zoltar/statoblast-shared/statoblast/securityPool'
import {
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as artifact,
	statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact,
	test_statoblast_CapitalLedgerHarness_CapitalLedgerHarness as harnessArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { deployCapitalLedgerHarness, fundCapitalOwners } from './securityPoolCapitalTestComponents'
import { collateralBalance, burnedCollateralBalance, receiptBurns } from './burnEvidence'

const E = 10n ** 18n

describe('Statoblast: individual shared-custody capital', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let alice: WriteClient
	let bob: WriteClient
	let keeper: WriteClient
	let ledger: Address
	let index: Address
	let harness: Address
	let token: Address
	const account = (client: WriteClient) => alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'ownerAccount', args: [client.account.address] })
	const position = (id: bigint) => alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'accountOf', args: [id] })
	const price = async (amount: bigint, duration = 100_000) => {
		const now = (await alice.getBlock()).timestamp
		return writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setPrice', args: [amount, Number(now) + duration] }))
	}
	const demand = (amount: bigint) => writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setDemand', args: [amount] }))
	const deposit = (client: WriteClient, amount: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address: ledger, functionName: 'deposit', args: [amount] }))
	const authorize = async (client: WriteClient, commitment: bigint) => {
		await writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setCommitment', args: [commitment] }))
		const owner = await account(client)
		if (owner.positionId === 0n) throw new Error('Authorized position missing')
		return owner.positionId
	}
	const setCommitment = (client: WriteClient, commitment: bigint, gasPrice?: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setCommitment', args: [commitment], ...(gasPrice === undefined ? {} : { gasPrice }) }))
	const repSupply = () => alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'totalSupply' })
	const withdraw = (client: WriteClient, amount: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address: ledger, functionName: 'withdrawPrincipal', args: [amount, client.account.address] }))

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		alice = createWriteClient(ethereum, TEST_ADDRESSES[0])
		bob = createWriteClient(ethereum, TEST_ADDRESSES[1])
		keeper = createWriteClient(ethereum, TEST_ADDRESSES[2])
		const deployment = await deployCapitalLedgerHarness(alice)
		harness = deployment.harness
		ledger = deployment.ledger
		token = deployment.token
		index = deployment.index
		await fundCapitalOwners(alice, deployment, [alice, bob, keeper], 10_000n * E)
		await price(E)
		await setBaselineSnapshot()
	})

	test('principal alone authorizes underwriting without an ETH execution deposit', async () => {
		await deposit(alice, 210n * E)
		const id = await authorize(alice, 100n * E)
		expect((await position(id)).commitment).toBe(100n * E)
		expect(await collateralBalance(alice, harness, ledger)).toBe(0n)
	})
	test('#1552 anyone serves exactly the requested retirement once it is ready', async () => {
		await deposit(alice, 210n * E)
		await deposit(bob, 210n * E)
		const id = await authorize(alice, 100n * E)
		await authorize(bob, 100n * E)
		await demand(190n * E)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setCommitment', args: [0n] }))
		// Not ready: serving leaves the request queued.
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'serveRetirement', args: [id] }))
		expect((await position(id)).commitment).toBe(100n * E)
		await demand(100n * E)
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'serveRetirement', args: [id] }))
		expect((await position(id)).commitment).toBe(0n)
		// An unknown position has no request to serve.
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'serveRetirement', args: [999n] }))
	})
	test('#1326 ready principal is quoted and withdrawn without processing other owners', async () => {
		await deposit(alice, 210n * E)
		await deposit(bob, 210n * E)
		await authorize(alice, 100n * E)
		const otherId = await authorize(bob, 100n * E)
		await demand(200n * E)
		await setCommitment(alice, 0n)
		await demand(100n * E)
		const collateral = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'ownerCollateral', args: [alice.account.address] })
		expect(collateral[2]).toBe(210n * E)
		await withdraw(alice, collateral[2])
		expect((await position(otherId)).commitment).toBe(100n * E)
		expect((await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'ownerCollateral', args: [alice.account.address] }))[0]).toBe(0n)
	})

	test('oracle uncertainty cannot create distress without a real price decline', async () => {
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setPriceError', args: [500_000n] }))
		await price(E)
		const required = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'requiredRep', args: [100n * E, 10_000n] })
		await deposit(alice, required)
		const id = await authorize(alice, 100n * E)
		await price((E * 1_005n) / 1_000n)
		expect(await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
		expect((await position(id)).commitment).toBe(100n * E)
		expect((await account(keeper)).feesAttoEth).toBe(0n)
	})

	test('opposite ends of the correction band cannot create liquidation or a takeover clock', async () => {
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setPriceError', args: [500_000n] }))
		await price((E * 95n) / 100n)
		const required = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'requiredRep', args: [100n * E, 10_000n] })
		expect(required).toBe(105n * E)
		await deposit(alice, required)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price((E * 105n) / 100n)
		expect((await position(id)).commitment).toBe(100n * E)
		expect((await account(keeper)).feesAttoEth).toBe(0n)
		expect(await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
		await deposit(keeper, 1_000n * E)
		await expect(writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'takeOver', args: [id, 100n * E, 0n, 1_000n * E] }))).rejects.toThrow('Adverse observation missing')
	})

	test('one healthy commitment cannot collect the fees of a hundred unhealthy commitments', async () => {
		await deposit(alice, 105n * E)
		await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		await deposit(bob, 3n * E)
		const id = await authorize(bob, E)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundFees', value: 101n * E }))
		await getAnvilWindowEthereum().request({ method: 'evm_increaseTime', params: [86_401] })
		await getAnvilWindowEthereum().request({ method: 'evm_mine' })
		await writeContractAndWait(bob, () => bob.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
		expect((await account(bob)).feesAttoEth + (await position(id)).ethFees).toBeLessThanOrEqual(E)
	})

	test('a fork choice preserves principal and leaves no ETH funding to transfer', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		const forkTime = (await alice.getBlock()).timestamp
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setFork', args: [forkTime] }))
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'exportChoice', args: [alice.account.address] }))
		expect(await position(id)).toMatchObject({ rep: 105n * E, commitment: 100n * E })
		expect(await collateralBalance(alice, harness, ledger)).toBe(0n)
		await expect(withdraw(alice, E)).rejects.toThrow('Capital universe inactive')
	})

	test('records a standalone change to the authorized owner health target (#1418)', async () => {
		await deposit(alice, 200n * E)
		const setTarget = (target: bigint) => writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setHealthTarget', args: [target] }))
		await setTarget(15_000n)
		await authorize(alice, 100n * E)
		const receipt = await alice.getTransactionReceipt({ hash: await setTarget(12_000n) })
		expect((await account(alice)).targetHealthFactorBps).toBe(12_000n)
		const [event] = parseAbi(['event HealthTargetSet(address indexed owner, uint256 targetHealthFactorBps)'])
		if (event === undefined) throw new Error('Missing health target event ABI')
		const abi = [event]
		expect(receipt.logs.filter(log => log.topics[0] === toEventSelector(event)).map(log => decodeEventLog({ abi, topics: log.topics, data: log.data }).args)).toEqual([{ owner: alice.account.address, targetHealthFactorBps: 12_000n }])
	})

	test('personal health targets and exact principal survive other owners entering and leaving', async () => {
		await deposit(alice, 110n * E)
		await deposit(bob, 400n * E)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setHealthTarget', args: [12_000n] }))
		await expect(authorize(alice, 100n * E)).rejects.toThrow('Chosen health target unmet')
		await deposit(alice, 16n * E)
		const a = await authorize(alice, 100n * E)
		await deposit(alice, 74n * E)
		const b = await authorize(bob, 100n * E)
		await withdraw(bob, 295n * E)
		expect((await account(alice)).freeAttoRep).toBe(0n)
		expect((await position(a)).rep).toBe(200n * E)
		expect((await position(b)).rep).toBe(105n * E)
		expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })).toBe(305n * E)
	})

	test('an owner rescues its liquidating position in place only with a full rescue at a fresh price', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E, 20)
		const started = await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })
		expect(started).toBeGreaterThan(0n)
		// The rescue must restore backing at the conservative repair price that a takeover restores.
		const rescue = (await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'requiredRep', args: [100n * E, 10_000n] })) - 105n * E
		expect(rescue).toBeGreaterThan(0n)
		await expect(deposit(alice, rescue - 1n)).rejects.toThrow('Deposit must fully rescue the liquidating position')
		await expect(writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'depositAndSetHealthTarget', args: [rescue - 1n, 12_000n] }))).rejects.toThrow('Deposit must fully rescue the liquidating position')
		// A stale price cannot prove the rescue, so it cannot clear distress either.
		await getAnvilWindowEthereum().advanceTime(21n)
		await expect(deposit(alice, rescue)).rejects.toThrow('Capital price stale')
		expect(await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })).toBe(started)
		await price(2n * E)
		await deposit(alice, rescue)
		expect((await position(id)).rep).toBe(105n * E + rescue)
		expect(await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
		// The rescue pays no takeover reward and leaves nothing for a keeper to take over.
		await getAnvilWindowEthereum().advanceTime(3601n)
		await expect(writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))).rejects.toThrow('Adverse observation missing')
		expect((await position(id)).rep).toBe(105n * E + rescue)
	})

	test('security pool underbacking blocks pledged withdrawals until another healthy owner supplies capacity', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 300n * E)
		const a = await authorize(alice, 100n * E)
		await authorize(bob, 100n * E)
		await demand(200n * E)
		await price((15n * E) / 10n)
		await expect(withdraw(bob, 90n * E)).rejects.toThrow('Security pool backing insufficient')
		await deposit(keeper, 210n * E)
		await authorize(keeper, 100n * E)
		await withdraw(bob, 90n * E)
		expect((await position(a)).rep).toBe(105n * E)
		expect((await account(bob)).freeAttoRep).toBe(0n)
		await demand(200n * E)
	})

	test('minimal cure consumes only spare nominal commitments and never another vault principal', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 210n * E)
		const a = await authorize(alice, 100n * E)
		const b = await authorize(bob, 100n * E)
		await demand(150n * E)
		await price(2n * E)
		await setCommitment(alice, 50n * E)
		expect((await position(a)).commitment).toBe(50n * E)
		expect((await position(a)).batch).toBe(0n)
		expect((await position(a)).rep).toBe(105n * E)
		expect((await position(b)).rep).toBe(210n * E)
		expect((await position(b)).commitment).toBe(100n * E)
	})

	test('an owner cure removes exactly the rounded-up deficit, pays no one and leaves the residual fully backed', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await price(3n * E)
		const walletBefore = await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [alice.account.address] })
		const ledgerRepBefore = await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })
		const ownerBefore = await account(alice)
		// The ledger multiplier is 10_500 bps, so 105 REP supports floor(100 / 3) ETH of K.
		const supported = (100n * E * E) / (3n * E)
		expect(supported * 3n).toBeLessThan(100n * E)
		const hash = await setCommitment(alice, supported)
		const remaining = await position(id)
		const removed = 100n * E - remaining.commitment
		expect(removed).toBe(100n * E - supported)
		expect(remaining.commitment).toBe(supported)
		expect(remaining.rep).toBe(105n * E)
		const required = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'requiredRep', args: [remaining.commitment, 10_000n] })
		expect(remaining.rep).toBeGreaterThanOrEqual(required)
		expect(remaining.maxHealthyPrice).toBeGreaterThanOrEqual(3n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
		const cured = (await alice.getTransactionReceipt({ hash })).logs
			.filter(log => log.address.toLowerCase() === ledger.toLowerCase())
			.map(log => decodeEventLog({ abi: artifact.abi, data: log.data, topics: log.topics }))
			.filter(log => log.eventName === 'CommitmentCured')
		expect(cured.map(log => log.args)).toEqual([{ positionId: id, removedCommitment: removed }])
		// Nobody is paid: no REP or ETH fee credit, no wallet transfer, no principal leaves the vault.
		expect(await account(alice)).toEqual(ownerBefore)
		expect((await account(keeper)).feesAttoEth).toBe(0n)
		expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [alice.account.address] })).toBe(walletBefore)
		expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })).toBe(ledgerRepBefore)
		// Repeating the cured value only keeps the healthy commitment.
		await setCommitment(alice, supported)
		expect(await position(id)).toMatchObject({ rep: 105n * E, commitment: supported, batch: 0n })
		expect(await account(alice)).toEqual(ownerBefore)
	})

	test('cure is capped by spare capacity, queues the rest and keeps a partial cure fully disclosed as still unhealthy', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(80n * E)
		await price(3n * E)
		const supported = (100n * E * E) / (3n * E)
		await setCommitment(alice, supported)
		expect(await position(id)).toMatchObject({ rep: 105n * E, commitment: 80n * E, remainingCommitment: supported })
		expect((await position(id)).batch).not.toBe(0n)
		const totals = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'totals' })
		expect(totals[1]).toBe(80n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBeGreaterThan(0n)
	})

	test('subminimum cure headroom cannot make repeated tiny progress or pay anyone', async () => {
		const minimumK = E / 1_000n
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E - minimumK + 1n)
		await price(E + 1n)
		// Spare is one atto-ETH short of the minimum, so nothing is cured and the reduction waits in the queue.
		await setCommitment(alice, 100n * E - minimumK)
		expect((await position(id)).commitment).toBe(100n * E)
		expect((await account(keeper)).feesAttoEth).toBe(0n)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBeGreaterThan(0n)
		await demand(100n * E - minimumK)
		await setCommitment(alice, 100n * E - minimumK)
		// The deficit is far below the minimum, so the owner's reduction queues instead of cutting a whole minimum (#1449).
		expect(await position(id)).toMatchObject({ commitment: 100n * E, remainingCommitment: 100n * E - minimumK, rep: 105n * E })
		await setCommitment(alice, 100n * E - minimumK)
		expect(await position(id)).toMatchObject({ commitment: 100n * E, remainingCommitment: 100n * E - minimumK })
	})

	test('increasing authorized capacity needs only sufficient REP collateral', async () => {
		await deposit(alice, 200n * E)
		const id = await authorize(alice, 100n * E)
		await authorize(alice, 120n * E + 1n)
		expect((await position(id)).commitment).toBe(120n * E + 1n)
		expect(await collateralBalance(alice, harness, ledger)).toBe(0n)
	})

	test('a takeover reward moves only source principal and adds no nominal commitment', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 210n * E)
		await deposit(keeper, 500n * E)
		const a = await authorize(alice, 100n * E)
		const b = await authorize(bob, 100n * E)
		await demand(200n * E)
		await price(2n * E)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await expect(writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'takeOver', args: [a, 50n * E, 0n, 500n * E - 1n] }))).rejects.toThrow('Receiver consent exceeded')
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'takeOver', args: [a, 50n * E, 0n, 500n * E] }))
		expect((await position(b)).rep).toBe(210n * E)
		expect((await position(a)).rep).toBe((105n * E) / 2n)
		expect((await position(a)).commitment).toBe(50n * E)
		expect((await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'totals' }))[1]).toBe(200n * E)
		expect((await account(keeper)).freeAttoRep).toBe(0n)
		expect((await position((await account(keeper)).positionId)).rep).toBe((1105n * E) / 2n)
		expect((await account(keeper)).feesAttoEth).toBe(0n)
		await expect(demand(201n * E)).rejects.toThrow('Healthy commitment insufficient')
	})

	test('#1255 an active keeper can repair a queued source without inheriting its retirement', async () => {
		await deposit(alice, 105n * E)
		await deposit(keeper, 1_000n * E)
		const source = await authorize(alice, 100n * E)
		const receiver = await authorize(keeper, 100n * E)
		await demand(200n * E)
		await setCommitment(alice, 99n * E)
		expect((await position(source)).batch).not.toBe(0n)
		await price(2n * E)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'takeOver', args: [source, 50n * E, 0n, 0n] }))
		expect(await position(receiver)).toMatchObject({ commitment: 150n * E, batch: 0n, remainingCommitment: 0n })
		expect(await position(source)).toMatchObject({ rep: (105n * E) / 2n, commitment: 50n * E, batch: 0n })
	})

	test('a takeover into an existing receiver requires its entire chosen health target without pledging new principal', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 210n * E)
		await deposit(keeper, 210n * E)
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setHealthTarget', args: [15_000n] }))
		const source = await authorize(alice, 100n * E)
		await authorize(bob, 100n * E)
		const receiver = await authorize(keeper, 100n * E)
		await demand(300n * E)
		await price(2n * E)
		await getAnvilWindowEthereum().advanceTime(3601n)
		const takeover = (maximumOwn: bigint) => writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: source, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: maximumOwn })))
		await expect(takeover(0n)).rejects.toThrow('Receiver collateral insufficient')
		expect((await position(receiver)).rep).toBe(210n * E)
		await deposit(keeper, 210n * E - 1n)
		await expect(takeover(0n)).rejects.toThrow('Receiver collateral insufficient')
		await deposit(keeper, 1n)
		await takeover(0n)
		expect(await position(receiver)).toMatchObject({ rep: (945n * E) / 2n, commitment: 150n * E })
		expect((await account(keeper)).freeAttoRep).toBe(0n)
		expect((await position(source)).rep).toBe((105n * E) / 2n)
		expect((await position(source)).commitment).toBe(50n * E)
	})

	test('healthy reauthorization requires a new liquidation interval after a later price decline', async () => {
		await deposit(alice, 105n * E)
		await deposit(keeper, 1_000n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		const previousStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })
		expect(previousStart).toBeGreaterThan(0n)
		await price(E)
		await deposit(alice, 105n * E)
		expect(await authorize(alice, 100n * E)).toBe(id)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await price(3n * E)
		const nextStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })
		expect(nextStart).toBe((await alice.getBlock()).timestamp)
		expect(nextStart).toBeGreaterThan(previousStart + 3600n)
		const takeover = () => writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		await getAnvilWindowEthereum().advanceTime(3601n)
		await takeover()
		expect((await position(id)).rep).toBe(105n * E)
	})

	test('a receiver must restore aggregate health before takeover and cannot retain an older liquidation interval', async () => {
		await deposit(alice, 105n * E)
		await deposit(keeper, 105n * E)
		await deposit(bob, 1_000n * E)
		const source = await authorize(alice, 100n * E)
		const receiver = await authorize(keeper, 100n * E)
		await demand(200n * E)
		await price(2n * E)
		const previousStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [receiver] })
		expect(previousStart).toBeGreaterThan(0n)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await expect(writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: source, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 0n })))).rejects.toThrow('Receiver collateral insufficient')
		// The receiver rescues its own position in place, which ends its older liquidation interval.
		await deposit(keeper, 210n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [receiver] })).toBe(0n)
		await price(2n * E)
		await getAnvilWindowEthereum().advanceTime(3601n)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [receiver] })).toBe(0n)
		await writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: source, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		expect(await position(receiver)).toMatchObject({ rep: (735n * E) / 2n, commitment: 150n * E })
		await price(3n * E)
		const nextStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [receiver] })
		expect(nextStart).toBe((await alice.getBlock()).timestamp)
		expect(nextStart).toBeGreaterThan(previousStart + 3600n)
		const takeover = () => writeContractAndWait(bob, () => bob.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: bob.account.address, capitalLedger: ledger, positionId: receiver, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		await getAnvilWindowEthereum().advanceTime(3601n)
		await takeover()
		expect(await position(receiver)).toMatchObject({ rep: 245n * E, commitment: 100n * E })
	})

	test('triggered liquidation rejects partial and stale top-ups while fresh observations after gaps restart eligibility', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E, 20)
		const previousStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })
		await expect(deposit(alice, E)).rejects.toThrow('Deposit must fully rescue the liquidating position')
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(previousStart)
		await getAnvilWindowEthereum().advanceTime(21n)
		await expect(deposit(alice, 104n * E)).rejects.toThrow('Capital price stale')
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'isPriceValid' })).toBe(false)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(previousStart)
		await price(3n * E)
		// The new adverse observation restarts the takeover reward after a stale gap.
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe((await alice.getBlock()).timestamp)
		await expect(deposit(alice, 105n * E)).rejects.toThrow('Deposit must fully rescue the liquidating position')
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBeGreaterThan(previousStart)
	})

	test('#1906 stale-price partial takeovers preserve source liquidation history', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await deposit(bob, 1_000n * E)
		await price(2n * E, 20)
		const started = await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })
		expect(started).toBeGreaterThan(0n)
		await getAnvilWindowEthereum().advanceTime(1800n)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'isPriceValid' })).toBe(false)
		await writeContractAndWait(bob, () => bob.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: bob.account.address, capitalLedger: ledger, positionId: id, commitment: 100n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		const remaining = await position(id)
		expect(remaining.commitment).toBeGreaterThan(0n)
		expect(remaining.rep).toBeLessThan(105n * E)
		expect(remaining.maxHealthyPrice).toBeGreaterThanOrEqual(2n * E)
		// A healthy balance at the expired price is not a certified recovery.
		await price(3n * E)
		expect(await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationElapsed', args: [id] })).toBe((await alice.getBlock()).timestamp - started)
	})

	test('#1906 a stale-price cure during takeover preserves source liquidation history', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await deposit(bob, 1_000n * E)
		await price(2n * E, 20)
		const started = await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationStarted', args: [id] })
		expect(started).toBeGreaterThan(0n)
		await getAnvilWindowEthereum().advanceTime(1800n)
		// With spare capacity, the cure repairs the source without a transfer.
		await writeContractAndWait(bob, () => bob.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: bob.account.address, capitalLedger: ledger, positionId: id, commitment: 100n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		expect((await position(id)).commitment).toBe(50n * E)
		expect((await position(id)).rep).toBe(105n * E)
		await price(3n * E)
		expect(await alice.readContract({ abi: indexArtifact.abi, address: index, functionName: 'liquidationElapsed', args: [id] })).toBe((await alice.getBlock()).timestamp - started)
	})

	test('oracle-only recovery clears the old distress interval before a later price decline', async () => {
		await deposit(alice, 105n * E)
		await deposit(keeper, 1_000n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await price(E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
		await price(3n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe((await alice.getBlock()).timestamp)
		const takeover = () => writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		await getAnvilWindowEthereum().advanceTime(3601n)
		await takeover()
		expect((await position(id)).rep).toBe((105n * E) / 2n)
	})

	test('the public liquidation timer immediately reflects a price-only recovery', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBeGreaterThan(0n)
		await price(E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
	})

	test('same-block oracle recovery and relapse cannot retain an older liquidation interval', async () => {
		await deposit(alice, 105n * E)
		await deposit(keeper, 1_000n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		const previousStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })
		await getAnvilWindowEthereum().advanceTime(100n)
		const now = (await alice.getBlock()).timestamp
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'checkpointAndSetPrices', args: [E, 3n * E, Number(now) + 100_000] }))
		const nextStart = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })
		expect(nextStart).toBe((await alice.getBlock()).timestamp)
		expect(nextStart).toBeGreaterThan(previousStart)
		const takeover = () => writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		await getAnvilWindowEthereum().advanceTime(3601n)
		await takeover()
		expect((await position(id)).rep).toBe((105n * E) / 2n)
	})

	test('oracle updates that never restore health preserve the distress interval', async () => {
		await deposit(alice, 105n * E)
		await deposit(keeper, 1_000n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		const started = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })
		await getAnvilWindowEthereum().advanceTime(3601n)
		await price(3n * E)
		await price(2n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(started)
		await writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		expect((await position(id)).rep).toBe((105n * E) / 2n)
	})

	test('partial takeover rounding that restores source health clears its previous interval', async () => {
		await deposit(alice, 105n * E - 1n)
		await deposit(keeper, 1_000n * E)
		await price(E - 1n)
		const id = await authorize(alice, 100n * E)
		await authorize(keeper, E)
		await demand(101n * E)
		await price(E)
		await getAnvilWindowEthereum().advanceTime(3601n)
		await writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		expect(await position(id)).toMatchObject({ rep: (105n * E) / 2n, commitment: 50n * E })
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe(0n)
		await price(2n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBe((await alice.getBlock()).timestamp)
		const takeover = () => writeContractAndWait(keeper, () => keeper.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: keeper.account.address, capitalLedger: ledger, positionId: id, commitment: 50n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		await getAnvilWindowEthereum().advanceTime(3601n)
		await takeover()
		expect((await position(id)).commitment).toBe(0n)
		expect((await position(id)).rep).toBe(0n)
	})

	test('returned demand closes retirement into exact cash and unrelated deficits cannot seize that cash', async () => {
		await deposit(alice, 210n * E)
		await deposit(bob, 105n * E)
		const a = await authorize(alice, 100n * E)
		await authorize(bob, 100n * E)
		await demand(200n * E)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'setCommitment', args: [0n] }))
		await demand(100n * E)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'serveRetirement', args: [a] }))
		expect((await position(a)).releasedRep).toBe(210n * E)
		await price(2n * E)
		await withdraw(alice, 210n * E)
		expect((await account(alice)).freeAttoRep).toBe(0n)
	})

	test('#1332 stale prepaid income stays with old healthy commitments', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await price(E, 100)
		const initialEth = await collateralBalance(alice, harness, ledger)
		const initialRep = await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })
		const burnedBefore = await burnedCollateralBalance(alice, harness)
		const supplyBefore = await repSupply()
		const harnessBefore = await collateralBalance(alice, harness, harness)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundFees', value: 86_400n * E }))
		await getAnvilWindowEthereum().advanceTime(200n)
		const refresh = await price(E)
		const refreshBurns = await receiptBurns(alice, refresh)
		expect(refreshBurns.unassignedEth).toBe(0n)
		expect(await burnedCollateralBalance(alice, harness)).toBe(burnedBefore + refreshBurns.unassignedEth)
		expect(await collateralBalance(alice, harness, harness)).toBe(harnessBefore)
		const before = await position(id)
		expect(before.ethFees).toBeGreaterThanOrEqual(200n * E)
		await getAnvilWindowEthereum().advanceTime(86_401n)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
		const after = await position(id)
		expect(after.ethFees).toBe(86_400n * E)
		// All income remains assigned to the backing that earned it.
		expect(after.ethFees + (await burnedCollateralBalance(alice, harness)) - burnedBefore).toBe(86_400n * E)
		expect(await repSupply()).toBe(supplyBefore)
		expect(await collateralBalance(alice, harness, harness)).toBe(harnessBefore)
		expect(await collateralBalance(alice, harness, ledger)).toBe(initialEth + after.ethFees)
		expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })).toBe(initialRep)
	})

	for (const mode of ['stale', 'unhealthy', 'empty'] as const) {
		test(`terminal ${mode} fee income preserves eligible frozen earnings and quarantines the rest (#1574)`, async () => {
			await deposit(alice, 105n * E)
			const id = mode === 'empty' ? 0n : await authorize(alice, 100n * E)
			await price(mode === 'unhealthy' ? 2n * E : E, mode === 'stale' ? 100 : 100_000)
			const originalEth = await collateralBalance(alice, harness, ledger)
			const originalRep = await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })
			const burnedBefore = await burnedCollateralBalance(alice, harness)
			const supplyBefore = await repSupply()
			await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundFees', value: 86_400n * E }))
			await getAnvilWindowEthereum().advanceTime(200n)
			const forkTime = (await alice.getBlock()).timestamp
			await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'setFork', args: [forkTime] }))
			if (mode === 'stale') {
				await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
				const atFork = await position(id)
				expect(atFork.ethFees).toBeGreaterThan(0n)
				expect(atFork.ethFees).toBeLessThan(86_400n * E)
				await getAnvilWindowEthereum().advanceTime(600n)
				await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
				const stillVesting = await position(id)
				expect(stillVesting.ethFees).toBeGreaterThan(atFork.ethFees)
				expect(stillVesting.ethFees).toBeLessThan(86_400n * E)
			}
			await getAnvilWindowEthereum().advanceTime(86_401n)
			await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
			const earned = await position(id)
			expect(earned.ethFees).toBe(mode === 'stale' ? 86_400n * E : 0n)
			expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'pendingBurnCash' })).toBe(86_400n * E - earned.ethFees)
			expect(await burnedCollateralBalance(alice, harness)).toBe(burnedBefore)
			await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'flushBurn' }))
			expect(await burnedCollateralBalance(alice, harness)).toBe(burnedBefore + 86_400n * E - earned.ethFees)
			expect(await collateralBalance(alice, harness, ledger)).toBe(originalEth + earned.ethFees)
			// A late resolution fee follows the same frozen eligibility, never a new provider.
			await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundResolutionFees', value: E }))
			await getAnvilWindowEthereum().advanceTime(3n * 86_400n + 1n)
			await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
			const final = await position(id)
			expect(final.ethFees).toBe(mode === 'stale' ? 86_401n * E : 0n)
			expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'pendingBurnCash' })).toBe(mode === 'stale' ? 0n : E)
			expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })).toBe(originalRep)
			expect(await repSupply()).toBe(supplyBefore)
		})
	}

	test('a full-utilization takeover needs no unpaid timer-start transaction', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 1_000n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'liquidationStarted', args: [id] })).toBeGreaterThan(0n)
		await getAnvilWindowEthereum().advanceTime(3_601n)
		await writeContractAndWait(bob, () => bob.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: bob.account.address, capitalLedger: ledger, positionId: id, commitment: 100n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		expect((await account(keeper)).feesAttoEth).toBe(0n)
		expect((await account(bob)).feesAttoEth).toBe(0n)
	})

	test('partial insolvent cleanup cannot pay REP or worsen the remaining collateral ratio', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(90n * E)
		await price(2n * E)
		const before = await position(id)
		await setCommitment(alice, 50n * E)
		expect(await position(id)).toMatchObject({ rep: before.rep, commitment: 90n * E, remainingCommitment: 50n * E })
		await setCommitment(alice, 50n * E)
		expect(await position(id)).toMatchObject({ rep: before.rep, commitment: 90n * E })
	})

	test('an extreme adverse price can remove spare commitment without overflowing unfunded backing', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(99n * E)
		await price(((1n << 256n) - 1n) / 4n)
		await setCommitment(alice, 0n)
		expect(await position(id)).toMatchObject({ rep: 105n * E, commitment: 99n * E, remainingCommitment: 0n })
	})

	test('retirement preserves supported commitment when the cure is below the economic minimum (#1364)', async () => {
		const minimum = E / 1_000n
		const commitment = minimum + 1n
		const required = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'requiredRep', args: [commitment, 10_000n] })
		await deposit(alice, required)
		const id = await authorize(alice, commitment)
		await demand(1n)
		await price((12n * E) / 10n)

		await setCommitment(alice, 0n)

		expect(await position(id)).toMatchObject({ rep: required, commitment, remainingCommitment: 0n })
		expect((await account(alice)).freeAttoRep).toBe(0n)
	})

	test('a partial reduction queues instead of cutting a whole minimum when the deficit is below the minimum (#1449)', async () => {
		const minimum = E / 1_000n
		const commitment = 2n * minimum
		const required = await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'requiredRep', args: [commitment, 10_000n] })
		await deposit(alice, required)
		const id = await authorize(alice, commitment)
		// Healthy positions cover demand up to price 2; a healthy exit leaves no healthy spare and queues.
		await deposit(bob, 210n * E)
		await authorize(bob, 100n * E)
		await deposit(keeper, (21n * E) / 10n)
		const queued = await authorize(keeper, E)
		await demand((1005n * E) / 10n)
		await price((101n * E) / 100n)
		await setCommitment(keeper, 0n)
		expect((await position(queued)).remainingCommitment).toBe(0n)
		expect((await position(queued)).commitment).toBeGreaterThan(0n)

		await setCommitment(alice, minimum)

		expect(await position(id)).toMatchObject({ rep: required, commitment, remainingCommitment: minimum })
		expect((await account(alice)).freeAttoRep).toBe(0n)
	})

	test('an extreme adverse price releases principal only through retirement when demand is zero', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await price(((1n << 256n) - 1n) / 4n)
		await setCommitment(alice, 0n)
		expect(await position(id)).toMatchObject({ rep: 0n, commitment: 0n })
		expect((await account(keeper)).freeAttoRep).toBe(0n)
		expect((await account(alice)).freeAttoRep).toBe(0n)
		expect((await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'ownerCollateral', args: [alice.account.address] }))[2]).toBe(105n * E)
		expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [ledger] })).toBe(105n * E)
	})

	test('splitting spare capacity across cures reaches the same residual as one cure', async () => {
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(90n * E)
		await price(2n * E)
		const baseline = await getAnvilWindowEthereum().anvilSnapshot()
		await demand(0n)
		await setCommitment(alice, 50n * E)
		const combined = await position(id)
		expect(combined).toMatchObject({ rep: 105n * E, commitment: 50n * E })
		await getAnvilWindowEthereum().anvilRevert(baseline)
		await setCommitment(alice, 50n * E)
		expect(await position(id)).toMatchObject({ rep: 105n * E, commitment: 90n * E, remainingCommitment: 50n * E })
		await demand(0n)
		// Repeating the pending value keeps the request and cures the rest of the deficit.
		await setCommitment(alice, 50n * E)
		expect(await position(id)).toMatchObject({ rep: combined.rep, commitment: combined.commitment, batch: 0n })
		for (let i = 0; i < 3; i++) await setCommitment(alice, 50n * E)
		expect(await position(id)).toMatchObject({ rep: combined.rep, commitment: combined.commitment })
		expect((await account(keeper)).feesAttoEth).toBe(0n)
	})

	test('a higher transaction gas price changes neither the cure outcome nor any account fees', async () => {
		const minimumK = E / 1_000n
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E - minimumK)
		await price(E + 1n)
		await setCommitment(alice, 100n * E - minimumK, 2_000_000_000n)
		// The deficit is below the minimum, so the reduction queues instead of cutting (#1449).
		expect(await position(id)).toMatchObject({ rep: 105n * E, commitment: 100n * E, remainingCommitment: 100n * E - minimumK })
		expect((await account(keeper)).feesAttoEth).toBe(0n)
	})

	test('a higher transaction gas price changes neither a whole-minimum cure cut nor any account fees', async () => {
		const minimumK = E / 1_000n
		await deposit(alice, 105n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E - minimumK)
		// The deficit is about ten minimums, so the owner's reduction is cut rather than queued.
		await price(E + E / 10_000n)
		const baseline = await getAnvilWindowEthereum().anvilSnapshot()
		const outcomes = []
		for (const gasPrice of [undefined, 2_000_000_000n]) {
			await setCommitment(alice, 100n * E - minimumK, gasPrice)
			outcomes.push({ position: await position(id), keeper: await account(keeper), bob: await account(bob) })
			if (gasPrice === undefined) await getAnvilWindowEthereum().anvilRevert(baseline)
		}
		expect(outcomes[0]?.position).toMatchObject({ rep: 105n * E, commitment: 100n * E - minimumK, batch: 0n })
		expect(outcomes[1]).toEqual(outcomes[0])
		expect(outcomes[1]?.keeper.feesAttoEth).toBe(0n)
	})

	test('a fresh price after a gap allows repair without any historical takeover reward (#1325)', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 1_000n * E)
		const id = await authorize(alice, 100n * E)
		await demand(100n * E)
		await price(2n * E, 20)
		expect((await account(bob)).feesAttoEth).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(21n)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'isPriceValid' })).toBe(false)
		await price(2n * E)
		await expect(writeContractAndWait(bob, () => bob.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: bob.account.address, capitalLedger: ledger, positionId: id, commitment: 100n * E, minimumTakeoverReward: 106n * E, maximumOwnRep: 1_000n * E })))).rejects.toThrow('Takeover reward below minimum')
		await writeContractAndWait(bob, () => bob.sendTransaction(buildSecurityPoolCapitalTakeOverRequest({ owner: bob.account.address, capitalLedger: ledger, positionId: id, commitment: 100n * E, minimumTakeoverReward: 0n, maximumOwnRep: 1_000n * E })))
		expect((await position(id)).rep).toBeLessThanOrEqual(105n * E)
		expect((await position(id)).rep + (await position((await account(bob)).positionId)).rep).toBe(1105n * E)
		expect((await account(keeper)).feesAttoEth).toBe(0n)
		expect((await account(bob)).feesAttoEth).toBe(0n)
	})

	test('#1333 healthy unused commitment earns vesting rewards and can retire without an occupancy requirement', async () => {
		await deposit(alice, 105n * E)
		const a = await authorize(alice, 100n * E)
		await demand(100n * E)
		await deposit(bob, 945n * E)
		const b = await authorize(bob, 900n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'demandAttoEth' })).toBe(100n * E)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundFees', value: 86_400n * E }))
		await getAnvilWindowEthereum().advanceTime(100n)
		await setCommitment(bob, 0n)
		const latecomer = await account(bob)
		const incumbent = (await account(alice)).feesAttoEth + (await position(a)).ethFees
		expect(latecomer.feesAttoEth).toBeGreaterThan(incumbent * 8n)
		expect(await position(b)).toMatchObject({ commitment: 0n, releasedRep: 945n * E })
		const walletBefore = await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [bob.account.address] })
		await withdraw(bob, 945n * E)
		expect(await alice.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [bob.account.address] })).toBe(walletBefore + 945n * E)
		expect((await account(bob)).feesAttoEth).toBe(latecomer.feesAttoEth)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'demandAttoEth' })).toBe(100n * E)
	})

	test('income with no eligible commitment cannot be captured by a later authorization', async () => {
		await deposit(alice, 105n * E)
		const burnedBefore = await burnedCollateralBalance(alice, harness)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundFees', value: 86_400n * E }))
		await getAnvilWindowEthereum().advanceTime(200n)
		const id = await authorize(alice, 100n * E)
		expect(await alice.readContract({ abi: artifact.abi, address: ledger, functionName: 'pendingBurnCash' })).toBeGreaterThan(0n)
		expect(await burnedCollateralBalance(alice, harness)).toBe(burnedBefore)
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'flushBurn' }))
		expect(await burnedCollateralBalance(alice, harness)).toBeGreaterThan(burnedBefore)
		expect((await position(id)).ethFees).toBe(0n)
		for (let i = 0; i < 3; i++) {
			await getAnvilWindowEthereum().advanceTime(100n)
			await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
		}
		await getAnvilWindowEthereum().advanceTime(86_101n)
		await writeContractAndWait(keeper, () => keeper.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
		const earned = (await position(id)).ethFees
		expect(earned).toBeLessThan(86_400n * E)
		expect(earned + (await burnedCollateralBalance(alice, harness)) - burnedBefore).toBe(86_400n * E)
		expect(await collateralBalance(alice, harness, ledger)).toBe(earned)
	})

	test('old-price eligibility checkpoints atomically and stale vested income never backdates', async () => {
		await deposit(alice, 105n * E)
		await deposit(bob, 210n * E)
		const a = await authorize(alice, 100n * E)
		const b = await authorize(bob, 100n * E)
		await price(E, 1000)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'fundFees', value: 86400n * E }))
		await getAnvilWindowEthereum().advanceTime(1100n)
		await price(2n * E)
		const oldA = (await position(a)).ethFees
		const oldB = (await position(b)).ethFees
		expect(oldA).toBeGreaterThan(0n)
		expect(oldA).toBe(oldB)
		// The old healthy weights earn stale time; only new healthy coverage earns after repricing.
		expect(oldB).toBeGreaterThanOrEqual(550n * E)
		expect(oldB).toBeLessThan(552n * E)
		await getAnvilWindowEthereum().advanceTime(100n)
		await writeContractAndWait(alice, () => alice.writeContract({ abi: artifact.abi, address: ledger, functionName: 'checkpoint' }))
		expect((await position(a)).ethFees).toBe(oldA)
		expect((await position(b)).ethFees).toBeGreaterThanOrEqual(oldB + 50n * E)
		expect((await position(b)).ethFees).toBeLessThan(oldB + 52n * E)
	})
})
