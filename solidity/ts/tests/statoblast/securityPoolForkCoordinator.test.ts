import { collateralBalance } from './burnEvidence'
import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, parseAbi, zeroAddress, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import {
	test_statoblast_SecurityPoolForkHarness_SecurityPoolForkHarness as rootArtifact,
	test_statoblast_SecurityPoolForkHarness_SecurityPoolForkZoltarMock as zoltarArtifact,
	statoblast_tokens_ShareToken_ShareToken as sharesArtifact,
	test_statoblast_ShareTokenRecoveryTestPool_ShareTokenRecoveryTestPool as poolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { deploySecurityPoolForkHarness } from './securityPoolForkHarnessFixture'
import { deployServices } from '../../testSupport/boundClones'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'

const E = 10n ** 18n
const week = 7n * 24n * 60n * 60n

describe('Statoblast: composed shared fork capital and collateral', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let owner: WriteClient
	let alice: WriteClient
	let bob: WriteClient
	let buyer: WriteClient
	let root: Address
	let zoltar: Address
	let forks: Address
	let capital: Address
	let engine: Address
	let shares: Address
	let forkTime: bigint
	const forkTarget = () => ({ abi: forkArtifact.abi, address: forks })
	const rootTarget = () => ({ abi: rootArtifact.abi, address: root })
	const zoltarTarget = () => ({ abi: zoltarArtifact.abi, address: zoltar })
	const ledger = (address: Address) => ({ abi: capitalArtifact.abi, address })
	const deploy = async (data: Hex) => {
		const receipt = await owner.waitForTransactionReceipt({ hash: await owner.sendTransaction({ data }) })
		if (receipt.contractAddress === undefined) throw new Error('Fork test deployment address missing')
		return receipt.contractAddress
	}
	const moveTo = async (timestamp: bigint) => {
		const now = (await owner.getBlock()).timestamp
		if (timestamp > now) await getAnvilWindowEthereum().advanceTime(timestamp - now)
	}
	const childId = (outcome: bigint) => owner.readContract({ ...zoltarTarget(), functionName: 'getChildUniverseId', args: [0n, outcome] })
	const choose = (client: WriteClient, outcome: bigint) => writeContractAndWait(client, () => client.writeContract({ ...forkTarget(), functionName: 'choose', args: [0n, outcome] }))
	const start = (outcome: bigint) => writeContractAndWait(owner, () => owner.writeContract({ ...forkTarget(), functionName: 'startBranch', args: [0n, outcome] }))
	const finalize = (child: bigint) => writeContractAndWait(owner, () => owner.writeContract({ ...forkTarget(), functionName: 'finalizeBranch', args: [child] }))

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		owner = createWriteClient(ethereum, TEST_ADDRESSES[0])
		alice = createWriteClient(ethereum, TEST_ADDRESSES[1])
		bob = createWriteClient(ethereum, TEST_ADDRESSES[2])
		buyer = createWriteClient(ethereum, TEST_ADDRESSES[3])
		const harness = await deploySecurityPoolForkHarness(owner)
		zoltar = harness.zoltar
		root = harness.root
		engine = harness.engine
		forks = harness.forks
		capital = harness.capital
		shares = await deploy(encodeDeployData({ abi: sharesArtifact.abi, bytecode: `0x${sharesArtifact.evm.bytecode.object}`, args: [owner.account.address, zoltar, 1n] }))
		const pool = await deploy(encodeDeployData({ abi: poolArtifact.abi, bytecode: `0x${poolArtifact.evm.bytecode.object}`, args: [shares, 0n, zeroAddress, root] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: sharesArtifact.abi, address: shares, functionName: 'registerQuestionLedger', args: [0n, pool] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'registerQuestion', args: [0n, 1n, pool] }))
		const now = (await owner.getBlock()).timestamp
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'setPrice', args: [0n, E, Number(now + 100n * 24n * 60n * 60n)] }))
		const token = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [0n] })
		for (const client of [alice, bob]) {
			await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'mint', args: [0n, client.account.address, 150n * E] }))
			await writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [capital, 150n * E] }))
			await writeContractAndWait(client, () => client.writeContract({ ...ledger(capital), functionName: 'deposit', args: [150n * E] }))
			await writeContractAndWait(client, () => client.writeContract({ ...ledger(capital), functionName: 'setHealthTarget', args: [12_000n] }))
			await writeContractAndWait(client, () => client.writeContract({ ...ledger(capital), functionName: 'setCommitment', args: [100n * E] }))
		}
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'mintQuestion', args: [1n], value: 200n * E }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'mintCompleteSets', args: [buyer.account.address, 200n * E] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'setFork', args: [0n, 2n] }))
		forkTime = await owner.readContract({ ...zoltarTarget(), functionName: 'getForkTime', args: [0n] })
		await setBaselineSnapshot()
	})

	test('missing the choice cutoff cannot move the unchosen principal', async () => {
		await choose(alice, 1n)
		await moveTo(forkTime + 8n * week)
		await expect(choose(bob, 1n)).rejects.toThrow('Fork choice window closed')
		expect(await collateralBalance(bob, root, capital)).toBe(0n)
	})

	test('a fully chosen branch activates without an auction or a zero-value recap transaction', async () => {
		await choose(alice, 1n)
		await choose(bob, 1n)
		const child = await childId(1n)
		await moveTo(forkTime + 9n * week)
		await finalize(child)
		expect(await owner.readContract({ ...forkTarget(), functionName: 'isReady', args: [child] })).toBe(true)
		const childCapital = await owner.readContract({ ...rootTarget(), functionName: 'capitalLedger', args: [child] })
		expect(await owner.readContract({ ...ledger(childCapital), functionName: 'demandAttoEth' })).toBe(200n * E)
		expect((await alice.readContract({ ...ledger(childCapital), functionName: 'ownerAccount', args: [alice.account.address] })).targetHealthFactorBps).toBe(12_000n)
		expect((await alice.readContract({ ...ledger(capital), functionName: 'ownerAccount', args: [alice.account.address] })).freeAttoRep).toBe(0n)
	})

	test('branch cash uses cumulative chosen commitment and leaves only floor dust after all owners choose', async () => {
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'redeemQuestion', args: [0n, 1n, 1n, buyer.account.address] }))
		for (const sameBranch of [false, true]) {
			for (const order of [
				[alice, bob],
				[bob, alice],
			] as const) {
				const snapshot = await getAnvilWindowEthereum().anvilSnapshot()
				for (const client of order) {
					const outcome = client === alice || sameBranch ? 1n : 2n
					await choose(client, outcome)
					const fork = await owner.readContract({ ...forkTarget(), functionName: 'forks', args: [0n] })
					const branch = await owner.readContract({ ...forkTarget(), functionName: 'branches', args: [await childId(outcome)] })
					expect(fork.cash).toBe(200n * E - 1n)
					expect(branch.parentCash).toBe((fork.cash * branch.chosenCommitment) / fork.commitment)
				}
				const fork = await owner.readContract({ ...forkTarget(), functionName: 'forks', args: [0n] })
				expect(fork.cash - fork.assignedCash).toBe(sameBranch ? 0n : 1n)
				await getAnvilWindowEthereum().anvilRevert(snapshot)
			}
		}
	})
	test('different choices split cash once while each branch receives its complete nominal liabilities', async () => {
		await choose(alice, 1n)
		await choose(bob, 2n)
		await expect(choose(alice, 2n)).rejects.toThrow('Fork choice already recorded')
		await moveTo(forkTime + 8n * week)
		await start(1n)
		await start(2n)
		const first = await childId(1n)
		const second = await childId(2n)
		for (const child of [first, second]) expect(await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'bookIds', args: [child] })).toBe(0n)
		expect((await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'universes', args: [0n] }))[1]).toBe(200n * E)
		await moveTo(forkTime + 9n * week)
		await finalize(first)
		await finalize(second)
		const bookAddress = await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'ledger' })
		for (const child of [first, second]) {
			const bookId = await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'bookIds', args: [child] })
			expect((await owner.readContract({ abi: bookArtifact.abi, address: bookAddress, functionName: 'totals', args: [bookId] })).slice(0, 2)).toEqual([100n * E, 200n * E])
		}
		expect((await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'universes', args: [0n] }))[1]).toBe(0n)
		expect(await collateralBalance(owner, root, engine)).toBe(200n * E)
	})

	test('an unsold repair auction burns the unchosen child REP instead of holding it for claimants', async () => {
		await choose(alice, 1n)
		await choose(bob, 2n)
		const child = await childId(1n)
		await moveTo(forkTime + 9n * week)
		await finalize(child)
		const token = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [child] })
		const childCapital = await owner.readContract({ ...rootTarget(), functionName: 'capitalLedger', args: [child] })
		const rep = (holder: Address) => owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [holder] })
		// Only Alice's chosen backing survives; Bob's backing found no buyer and was burned.
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'totalSupply' })).toBe(150n * E)
		expect(await rep(childCapital)).toBe(150n * E)
		for (const holder of [engine, forks]) expect(await rep(holder)).toBe(0n)
	})

	test('a stale source price burns an unchosen branch inventory without requiring a recap buyer', async () => {
		const expiry = await owner.readContract({ ...ledger(capital), functionName: 'priceValidUntil' })
		await moveTo(BigInt(expiry) + 1n)
		const staleForkTime = (await owner.getBlock()).timestamp
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'setForkTimestamp', args: [0n, staleForkTime] }))
		await choose(alice, 2n)
		await choose(bob, 2n)
		await moveTo(staleForkTime + 9n * week)
		await start(1n)
		const child = await childId(1n)
		await finalize(child)
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'registerQuestion', args: [child, 1n, buyer.account.address] }))
		const token = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [child] })
		const cashBefore = await collateralBalance(owner, root, buyer.account.address)
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'redeemQuestion', args: [child, 1n, 200n * E, buyer.account.address] }))
		// Nobody chose this branch, so its claims hold no collateral and receive no REP.
		expect(await collateralBalance(owner, root, buyer.account.address)).toBe(cashBefore)
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [buyer.account.address] })).toBe(0n)
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'totalSupply' })).toBe(0n)
	})

	test('a shortfall below the minimum commitment burns the unchosen inventory when the branch starts', async () => {
		// Leave 1,000 attoETH of claims, so the unchosen half of the cash is far below the minimum commitment.
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'redeemQuestion', args: [0n, 1n, 200n * E - 1_000n, buyer.account.address] }))
		await choose(alice, 1n)
		await choose(bob, 2n)
		await moveTo(forkTime + 8n * week)
		await start(1n)
		const child = await childId(1n)
		expect((await owner.readContract({ ...forkTarget(), functionName: 'branches', args: [child] })).repairAuction).toBe(zeroAddress)
		const token = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [child] })
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [forks] })).toBe(0n)
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'totalSupply' })).toBe(150n * E)
		await moveTo(forkTime + 9n * week)
		await finalize(child)
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [engine] })).toBe(0n)
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'totalSupply' })).toBe(150n * E)
	})

	test('cash-rounded baskets reopen for collateral-only minting', async () => {
		await choose(alice, 1n)
		await choose(bob, 2n)
		const child = await childId(1n)
		await moveTo(forkTime + 9n * week)
		await finalize(child)
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'registerQuestion', args: [child, 1n, buyer.account.address] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'redeemQuestion', args: [child, 1n, 200n * E - 1n, buyer.account.address] }))
		const bookAddress = await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'ledger' })
		const bookId = await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'bookIds', args: [child] })
		expect((await owner.readContract({ abi: bookArtifact.abi, address: bookAddress, functionName: 'totals', args: [bookId] })).slice(0, 2)).toEqual([1n, 1n])
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'setPrice', args: [child, E, Number(forkTime + 10n * week)] }))
		expect(await owner.readContract({ abi: bookArtifact.abi, address: bookAddress, functionName: 'isCashFunded', args: [bookId] })).toBe(true)
		expect(await owner.readContract({ abi: bookArtifact.abi, address: bookAddress, functionName: 'quoteMint', args: [bookId, 1n, E] })).toBe(E)
		const services = await deployServices(owner, root)
		expect(await owner.readContract({ abi: servicesArtifact.abi, address: services, functionName: 'availableMintCapacity', args: [child] })).toBeGreaterThan(0n)
	})

	test('a later fork migrates only chosen backing and never moves REP into settlement custody', async () => {
		await choose(alice, 1n)
		await choose(bob, 2n)
		const child = await childId(1n)
		await moveTo(forkTime + 9n * week)
		await finalize(child)
		const childToken = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [child] })
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'setFork', args: [child, 3n] }))
		const secondTime = await owner.readContract({ ...zoltarTarget(), functionName: 'getForkTime', args: [child] })
		await writeContractAndWait(alice, () => alice.writeContract({ ...forkTarget(), functionName: 'choose', args: [child, 1n] }))
		await moveTo(secondTime + 9n * week)
		for (const outcome of [1n, 2n]) {
			await writeContractAndWait(owner, () => owner.writeContract({ ...forkTarget(), functionName: 'startBranch', args: [child, outcome] }))
			const descendant = await owner.readContract({ ...zoltarTarget(), functionName: 'getChildUniverseId', args: [child, outcome] })
			await finalize(descendant)
			const token = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [descendant] })
			expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [engine] })).toBe(0n)
			// Alice's chosen backing reaches her branch; the other branch's unsold inventory is burned.
			expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'totalSupply' })).toBe(outcome === 1n ? 150n * E : 0n)
		}
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: childToken, functionName: 'balanceOf', args: [engine] })).toBe(0n)
		expect(await owner.readContract({ ...zoltarTarget(), functionName: 'getMigrationRepBalanceAttoRep', args: [forks, child] })).toBe(150n * E)
	})

	test('#1661 source migration preparation is available before fork choices close', async () => {
		await writeContractAndWait(owner, () =>
			owner.writeContract({
				abi: parseAbi(['function prepareSourceMigration(uint248 source)']),
				address: forks,
				functionName: 'prepareSourceMigration',
				args: [0n],
			}),
		)
		expect((await owner.readContract({ ...forkTarget(), functionName: 'forks', args: [0n] })).migrationPrepared).toBe(true)
		await choose(alice, 1n)
		await choose(bob, 2n)
		await moveTo(forkTime + 9n * week)
		await start(1n)
		await finalize(await childId(1n))
	})

	test('frozen source backing is released once even when the ledger holds other REP', async () => {
		const token = await owner.readContract({ ...zoltarTarget(), functionName: 'getRepToken', args: [0n] })
		// The capital ledger releases on every call, so this spare REP would fund a second release.
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'mint', args: [0n, buyer.account.address, 1_000n * E] }))
		await writeContractAndWait(buyer, () => buyer.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'transfer', args: [capital, 1_000n * E] }))
		const capitalRep = () => owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [capital] })
		const migrationRep = () => owner.readContract({ ...zoltarTarget(), functionName: 'getMigrationRepBalanceAttoRep', args: [forks, 0n] })
		const prepare = () => writeContractAndWait(owner, () => owner.writeContract({ abi: parseAbi(['function prepareSourceMigration(uint248 source)']), address: forks, functionName: 'prepareSourceMigration', args: [0n] }))
		const before = await capitalRep()
		await prepare()
		const { backing } = await owner.readContract({ ...forkTarget(), functionName: 'forks', args: [0n] })
		expect(backing).toBeGreaterThan(0n)
		const released = await capitalRep()
		expect(released).toBe(before - backing)
		expect(released).toBeGreaterThanOrEqual(backing)
		const migrating = await migrationRep()
		expect(migrating).toBe(backing)
		await prepare()
		expect([await capitalRep(), await migrationRep()]).toEqual([released, migrating])
		await choose(alice, 1n)
		await choose(bob, 2n)
		await moveTo(forkTime + 9n * week)
		await start(1n)
		const afterFirst = await migrationRep()
		await start(2n)
		expect([await capitalRep(), await migrationRep()]).toEqual([released, afterFirst])
	})

	test('floor-backed settlement units preserve neutral recovery and consume the right once', async () => {
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'setQuestionFee', args: [0n, 1n, ((200n * E - 200n * 10n ** 12n) * 1_000_000_000n) / 10n, Number(forkTime + 10n)] }))
		await moveTo(forkTime + 10n)
		const floorForkTime = (await owner.getBlock()).timestamp
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'setForkTimestamp', args: [0n, floorForkTime] }))
		await moveTo(floorForkTime + 8n * week)
		const recoveryQuote = await buyer.simulateContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 200n * E] })
		expect(recoveryQuote.result).toBe(200n * 10n ** 12n)
		for (const amount of [80n * E, 120n * E]) await writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, amount] }))
		expect((await owner.readContract({ ...forkTarget(), functionName: 'forks', args: [0n] })).units).toBe(200n * 10n ** 12n * 1_000_000_000n)
		expect(await owner.readContract({ ...forkTarget(), functionName: 'recoveredQuestionShares', args: [0n, 1n] })).toBe(200n * E)
		await expect(writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 1n] }))).rejects.toThrow('Recovery requires unclaimed complete sets')
	})

	test('already final floor-backed questions have no fork recovery right', async () => {
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'setQuestionFee', args: [0n, 1n, ((200n * E - 200n * 10n ** 12n) * 1_000_000_000n) / 10n, Number(forkTime + 10n)] }))
		await moveTo(forkTime + 10n)
		const finalAfter = (await owner.getBlock()).timestamp
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'setForkTimestamp', args: [0n, finalAfter] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...rootTarget(), functionName: 'scheduleQuestionFinality', args: [0n, 1n, Number(finalAfter)] }))
		await moveTo(finalAfter + 1n)
		const finalForkTime = (await owner.getBlock()).timestamp
		await writeContractAndWait(owner, () => owner.writeContract({ ...zoltarTarget(), functionName: 'setForkTimestamp', args: [0n, finalForkTime] }))
		await moveTo(finalForkTime + 8n * week)
		await expect(writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 200n * E] }))).rejects.toThrow('No live source recovery right')
	})

	test('unchosen cash is recoverable once without spending chosen branch or final-parent backing', async () => {
		await choose(alice, 1n)
		await expect(writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 200n * E] }))).rejects.toThrow('Fork choices still open')
		await moveTo(forkTime + 8n * week)
		await writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 200n * E] }))
		expect((await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'universes', args: [0n] }))[1]).toBe(100n * E)
		await expect(writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 1n] }))).rejects.toThrow('Recovery requires unclaimed complete sets')
		await start(1n)
		expect((await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'universes', args: [0n] }))[1]).toBe(100n * E)
		await moveTo(forkTime + 9n * week)
		await finalize(await childId(1n))
		expect((await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'universes', args: [0n] }))[1]).toBe(0n)
		expect(await collateralBalance(owner, root, engine)).toBe(100n * E)
	})

	test('split holders combine only their recovery rights and collect all unchosen cash in partial redemptions', async () => {
		const target = { abi: sharesArtifact.abi, address: shares }
		await writeContractAndWait(buyer, () => buyer.writeContract({ ...target, functionName: 'safeBatchTransferFrom', args: [buyer.account.address, bob.account.address, [0n, 2n], [200n * E, 200n * E], '0x'] }))
		await choose(alice, 1n)
		await moveTo(forkTime + 8n * week)
		for (const client of [buyer, bob]) await expect(writeContractAndWait(client, () => client.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, E] }))).rejects.toThrow('unclaimed complete sets')
		await writeContractAndWait(bob, () => bob.writeContract({ ...target, functionName: 'transferSecurityPoolRecoveryRights', args: [0n, buyer.account.address, [200n * E, 0n, 200n * E]] }))
		for (const amount of [80n * E, 120n * E]) await writeContractAndWait(buyer, () => buyer.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, amount] }))
		expect((await owner.readContract({ ...forkTarget(), functionName: 'forks', args: [0n] })).neutralCash).toBe(100n * E)
		expect(await collateralBalance(owner, root, forks)).toBe(0n)
		expect(await collateralBalance(owner, root, engine)).toBe(100n * E)
		expect(await owner.readContract({ ...target, functionName: 'balanceOfShares', args: [0n, buyer.account.address] })).toEqual([0n, 200n * E, 0n])
		expect(await owner.readContract({ ...target, functionName: 'balanceOfShares', args: [0n, bob.account.address] })).toEqual([200n * E, 0n, 200n * E])
		for (const client of [buyer, bob]) {
			expect(await owner.readContract({ ...target, functionName: 'balanceOfSecurityPoolRecoveryRights', args: [0n, client.account.address] })).toEqual([0n, 0n, 0n])
			await expect(writeContractAndWait(client, () => client.writeContract({ ...forkTarget(), functionName: 'recoverUnchosenCash', args: [0n, 1n, 1n] }))).rejects.toThrow('unclaimed complete sets')
		}
		await start(1n)
		expect(await collateralBalance(owner, root, engine)).toBe(100n * E)
	})
})
