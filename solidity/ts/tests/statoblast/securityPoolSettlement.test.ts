import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as artifact,
	test_statoblast_CollateralTestToken_CollateralTestToken as collateralArtifact,
	test_statoblast_SettlementSecurityPoolStub_SettlementSecurityPoolStub as poolStubArtifact,
} from '../../types/contractArtifact'
import { deploySettlement, deploySettlementBook } from '../../testSupport/boundClones'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { addressString } from '../../testSupport/simulator/utils/bigint'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'

describe('Statoblast: central settlement ERC20 custody', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	let book: Address
	let collateral: Address
	const collateralBalance = (account: Address) => client.readContract({ abi: collateralArtifact.abi, address: collateral, functionName: 'balanceOf', args: [account] })
	const target = () => ({ abi: artifact.abi, address })
	const nativePool = addressString(TEST_ADDRESSES[2])
	const childPool = addressString(TEST_ADDRESSES[3])
	const otherPool = addressString(TEST_ADDRESSES[4])
	const finalPool = addressString(TEST_ADDRESSES[5])
	// The canonical capital ledgers the security pool stub names for universes 0 and 1.
	const originCapital = 0xca0n
	const childCapital = 0xca1n
	const register = (pool: Address, universe: bigint, question: bigint) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'registerQuestion', args: [pool, universe, question] }))
	// Services funds custody before minting; this client is the security pool authority.
	const fund = (cash: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: collateralArtifact.abi, address: collateral, functionName: 'transfer', args: [address, cash] }))
	const mint = async (pool: Address, cash: bigint, timestamp = 0) => {
		await fund(cash)
		return await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'mint', args: [pool, cash, timestamp] }))
	}
	const redeem = (pool: Address, shares: bigint, timestamp = 0) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'redeem', args: [pool, addressString(TEST_ADDRESSES[1]), shares, timestamp] }))
	// The bound services account, which alone can collect earned fees.
	const asService = () => createWriteClient(getAnvilWindowEthereum(), TEST_ADDRESSES[1])
	const serviceCheckpoint = (universe: bigint, timestamp: number) => writeContractAndWait(asService(), () => asService().writeContract({ ...target(), functionName: 'checkpointUniverse', args: [universe, timestamp] }))
	const asCapital = (capital = originCapital) => createWriteClient(getAnvilWindowEthereum(), capital)
	const withdrawCapitalFees = (universe = 0n, capital = originCapital) => writeContractAndWait(asCapital(capital), () => asCapital(capital).writeContract({ ...target(), functionName: 'withdrawCapitalFees', args: [universe] }))
	const owedCapitalFees = async (universe = 0n) => (await client.readContract({ ...target(), functionName: 'universes', args: [universe] }))[2]
	const checkpoint = (universe: bigint, timestamp: number) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'checkpointUniverse', args: [universe, timestamp] }))

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		await ethereum.advanceTime(1_000_000n)
		const deployer = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const deploy = async (data: Hex) => {
			const deployed = await deployer.waitForTransactionReceipt({ hash: await deployer.sendTransaction({ data }) })
			if (deployed.contractAddress === undefined) throw new Error('Test contract deployment missing')
			return deployed.contractAddress
		}
		collateral = await deploy(encodeDeployData({ abi: collateralArtifact.abi, bytecode: `0x${collateralArtifact.evm.bytecode.object}`, args: [18] }))
		// This client plays the security pool through its stub, which names each universe's capital ledger.
		const poolStub = await deploy(encodeDeployData({ abi: poolStubArtifact.abi, bytecode: `0x${poolStubArtifact.evm.bytecode.object}` }))
		for (const [universe, capital] of [
			[0n, originCapital],
			[1n, childCapital],
		] as const)
			await writeContractAndWait(deployer, () => deployer.writeContract({ abi: poolStubArtifact.abi, address: poolStub, functionName: 'setCapitalLedger', args: [universe, addressString(capital)] }))
		for (const account of [poolStub, addressString(originCapital), addressString(childCapital)]) {
			await ethereum.impersonateAccount(account)
			await ethereum.setBalance(account, 10n ** 20n)
		}
		client = createWriteClient(ethereum, BigInt(poolStub))
		for (const recipient of [client.account.address, addressString(TEST_ADDRESSES[1])]) await writeContractAndWait(client, () => client.writeContract({ abi: collateralArtifact.abi, address: collateral, functionName: 'mint', args: [recipient, 10n ** 24n] }))

		address = await deploySettlement(client, client.account.address, collateral)
		await writeContractAndWait(client, () => client.writeContract({ abi: collateralArtifact.abi, address: collateral, functionName: 'approve', args: [address, 2n ** 256n - 1n] }))
		book = await deploySettlementBook(client, address, 1n, 1)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'initialize', args: [book, addressString(TEST_ADDRESSES[1]), 0n, 0] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'setFeesEnabled', args: [0n, true, 0] }))
		await register(nativePool, 0n, 1n)
		await setBaselineSnapshot()
	})

	test('earned fees are accounted once and redemptions pay the exact actual cash', async () => {
		await mint(nativePool, 100n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [nativePool, 2n * 1_000_000_000n, 10, 0] }))
		await serviceCheckpoint(0n, 5)
		expect(await owedCapitalFees()).toBe(10n)
		expect((await client.readContract({ abi: bookArtifact.abi, address: book, functionName: 'totals', args: [1n] })).slice(0, 3)).toEqual([90n, 90n, 0n])
		const before = await collateralBalance(addressString(TEST_ADDRESSES[1]))
		await redeem(nativePool, 50n, 5)
		expect(await collateralBalance(addressString(TEST_ADDRESSES[1]))).toBe(before + 45n)
		await serviceCheckpoint(0n, 10)
		expect(await owedCapitalFees()).toBe(15n)
		await redeem(nativePool, 50n, 10)
		expect(await collateralBalance(address)).toBe(15n)
		await withdrawCapitalFees()
		expect(await collateralBalance(address)).toBe(0n)
		expect(await collateralBalance(addressString(originCapital))).toBe(15n)
	})

	test('a non-service caller cannot collect earned fees it has no way to credit', async () => {
		await mint(nativePool, 100n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [nativePool, 2n * 1_000_000_000n, 10, 0] }))
		await expect(checkpoint(0n, 5)).rejects.toThrow('Uncollected settlement fees')
		await expect(writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'sealUniverse', args: [0n, 5] }))).rejects.toThrow('Uncollected settlement fees')
		expect(await collateralBalance(address)).toBe(100n)
	})

	test('only the bound service collects fees and only the universe capital ledger withdraws them, once', async () => {
		const service = createWriteClient(getAnvilWindowEthereum(), TEST_ADDRESSES[1])
		await expect(writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'initialize', args: [book, client.account.address, 0n, 0] }))).rejects.toThrow('Settlement ledger initialized')
		await expect(writeContractAndWait(service, () => service.writeContract({ ...target(), functionName: 'initialize', args: [book, client.account.address, 0n, 0] }))).rejects.toThrow('Only security pool')
		await writeContractAndWait(service, () => service.writeContract({ abi: collateralArtifact.abi, address: collateral, functionName: 'transfer', args: [address, 100n] }))
		await writeContractAndWait(service, () => service.writeContract({ ...target(), functionName: 'mint', args: [nativePool, 100n, 0] }))
		await writeContractAndWait(service, () => service.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [nativePool, 2n * 1_000_000_000n, 10, 0] }))
		const rootBefore = await collateralBalance(client.account.address)
		const serviceBefore = await collateralBalance(service.account.address)
		const hash = await writeContractAndWait(service, () => service.writeContract({ ...target(), functionName: 'checkpointUniverse', args: [0n, 5] }))
		const receipt = await client.waitForTransactionReceipt({ hash })
		expect(receipt.status).toBe('success')
		expect(await collateralBalance(service.account.address)).toBe(serviceBefore)
		expect(await owedCapitalFees()).toBe(10n)
		// The security pool, services and another universe's capital ledger cannot withdraw them.
		for (const caller of [client, service]) await expect(writeContractAndWait(caller, () => caller.writeContract({ ...target(), functionName: 'withdrawCapitalFees', args: [0n] }))).rejects.toThrow('Only universe capital ledger')
		await expect(withdrawCapitalFees(0n, childCapital)).rejects.toThrow('Only universe capital ledger')
		await withdrawCapitalFees()
		expect(await collateralBalance(addressString(originCapital))).toBe(10n)
		expect(await owedCapitalFees()).toBe(0n)
		await withdrawCapitalFees()
		expect(await collateralBalance(addressString(originCapital))).toBe(10n)
		expect(await collateralBalance(service.account.address)).toBe(serviceBefore)
		expect(await collateralBalance(client.account.address)).toBe(rootBefore)
		await expect(checkpoint(0n, 10)).rejects.toThrow('Uncollected settlement fees')
		expect(await collateralBalance(address)).toBe(90n)
	})

	test('fork source cash, final parent claims and child funding cannot spend each other', async () => {
		await register(otherPool, 0n, 2n)
		await register(finalPool, 0n, 3n)
		await mint(nativePool, 200n)
		await mint(otherPool, 300n)
		await mint(finalPool, 100n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'scheduleFinality', args: [finalPool, 99, 0, 0n] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'sealUniverse', args: [0n, 100] }))
		expect((await client.readContract({ ...target(), functionName: 'universes', args: [0n] }))[1]).toBe(500n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'createChildUniverse', args: [0n, 1n, 200n, 0n, 100, 0n, 0] }))
		await register(childPool, 1n, 1n)
		await register(addressString(TEST_ADDRESSES[6]), 1n, 2n)
		expect(await client.readContract({ ...target(), functionName: 'snapshotQuestion', args: [childPool] })).toMatchObject({ demandAttoEth: 200n })
		await expect(writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'createChildUniverse', args: [0n, 2n, 301n, 0n, 100, 0n, 0] }))).rejects.toThrow('Fork settlement cash insufficient')
		await redeem(childPool, 200n, 100)
		expect(await client.readContract({ ...target(), functionName: 'snapshotQuestion', args: [childPool] })).toMatchObject({ demandAttoEth: 120n })
		expect(await collateralBalance(address)).toBe(520n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'withdrawForkRecoveryCash', args: [0n, 300n] }))
		await redeem(finalPool, 100n, 100)
		await register(addressString(0x900n), 1n, 3n)
		expect(await client.readContract({ ...target(), functionName: 'snapshotQuestion', args: [addressString(0x900n)] })).toMatchObject({ outcomeSupplyAttoShares: 0n, questionCashAttoEth: 0n })
		expect(await collateralBalance(address)).toBe(120n)
		await redeem(addressString(TEST_ADDRESSES[6]), 300n, 100)
		expect(await collateralBalance(address)).toBe(0n)
	})

	test('the inherited fork question stays pending until its own checkpoint after the child response window', async () => {
		await mint(nativePool, 100n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'sealUniverse', args: [0n, 100] }))
		const deadline = 100 + 3 * 24 * 60 * 60
		// The child creation also fixes the fork question's inherited deadline.
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'createChildUniverse', args: [0n, 1n, 100n, 0n, 100, 1n, deadline] }))
		await checkpoint(1n, deadline)
		expect((await client.readContract({ abi: bookArtifact.abi, address: book, functionName: 'totals', args: [2n] })).slice(0, 2)).toEqual([100n, 100n])
		await checkpoint(1n, deadline + 1)
		expect((await client.readContract({ abi: bookArtifact.abi, address: book, functionName: 'totals', args: [2n] })).slice(0, 2)).toEqual([100n, 100n])
		await register(childPool, 1n, 1n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'checkpointQuestion', args: [childPool, deadline + 1] }))
		expect((await client.readContract({ abi: bookArtifact.abi, address: book, functionName: 'totals', args: [2n] })).slice(0, 2)).toEqual([0n, 0n])
		expect(await client.readContract({ ...target(), functionName: 'snapshotQuestion', args: [childPool] })).toMatchObject({ questionCashAttoEth: 100n, outcomeSupplyAttoShares: 100n })
		await redeem(childPool, 100n, deadline + 1)
		expect(await collateralBalance(address)).toBe(0n)
	})

	test('forced ETH cannot create virtual claims and direct native callers cannot bypass the security pool', async () => {
		await expect(register(nativePool, 0n, 1n)).rejects.toThrow('Settlement question registered')
		await getAnvilWindowEthereum().setBalance(address, 1_000n)
		expect(await client.readContract({ ...target(), functionName: 'quoteMint', args: [nativePool, 10n] })).toBe(10n)
		await mint(nativePool, 10n)
		await redeem(nativePool, 10n)
		expect(await client.getBalance({ address })).toBe(1_000n)
		expect(await collateralBalance(address)).toBe(0n)
		const outsider = createWriteClient(getAnvilWindowEthereum(), TEST_ADDRESSES[6])
		await expect(writeContractAndWait(outsider, () => outsider.writeContract({ ...target(), functionName: 'mint', args: [nativePool, 100n, 0] }))).rejects.toThrow('Only security pool')
		await expect(writeContractAndWait(outsider, () => outsider.writeContract({ ...target(), functionName: 'registerQuestion', args: [childPool, 0n, 99n] }))).rejects.toThrow('Only security pool')
	})

	test('a zero-collateral branch redeems its inherited claims for no collateral and never pays REP', async () => {
		const shares = 10n ** 18n
		await mint(nativePool, shares)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [nativePool, (shares - 1n) * 1_000_000_000n, 1, 0] }))
		// Capital checkpoints, collecting every fee, before the fork seals the book.
		await serviceCheckpoint(0n, 1)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'sealUniverse', args: [0n, 1] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'createChildUniverse', args: [0n, 1n, 0n, 0n, 1, 0n, 0] }))
		await register(childPool, 1n, 1n)
		expect(await client.readContract({ ...target(), functionName: 'snapshotQuestion', args: [childPool] })).toMatchObject({ demandAttoEth: 0n, outcomeSupplyAttoShares: shares, questionCashAttoEth: 0n })
		const recipientBefore = await collateralBalance(addressString(TEST_ADDRESSES[1]))
		await redeem(childPool, shares / 2n, 1)
		await redeem(childPool, shares / 2n, 1)
		expect(await collateralBalance(addressString(TEST_ADDRESSES[1]))).toBe(recipientBefore)
		expect(await client.readContract({ ...target(), functionName: 'snapshotQuestion', args: [childPool] })).toMatchObject({ outcomeSupplyAttoShares: 0n, questionCashAttoEth: 0n })
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'withdrawForkRecoveryCash', args: [0n, 1n] }))
		// Fees collected before the fork stay owed to the frozen source universe's ledger.
		expect(await owedCapitalFees(1n)).toBe(0n)
		await withdrawCapitalFees()
		expect(await collateralBalance(address)).toBe(0n)
	})
})
