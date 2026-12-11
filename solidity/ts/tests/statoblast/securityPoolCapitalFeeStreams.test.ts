import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as artifact, test_statoblast_CapitalFeeStreamsHarness_CapitalFeeStreamsHarness as harnessArtifact } from '../../types/contractArtifact'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'

type Stream = { start: bigint; duration: bigint; eth: bigint }
const vested = (budget: bigint, stream: Stream, timestamp: bigint) => {
	const elapsed = timestamp > stream.start ? timestamp - stream.start : 0n
	if (elapsed >= stream.duration) return budget * stream.duration
	return budget * elapsed
}
const totalVested = (streams: readonly Stream[], timestamp: bigint) => streams.reduce((sum, stream) => sum + vested(stream.eth, stream, timestamp), 0n) / (streams[0]?.duration ?? 1n)

describe('Statoblast: fixed-horizon capital fee streams', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	let harness: Address
	const add = async (start: bigint, eth: bigint) => {
		await getAnvilWindowEthereum().setTime(start - 1n)
		return writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'add', args: [eth] }))
	}
	const release = (time: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'release', args: [time] }))
	const preview = (time: bigint) => client.readContract({ abi: artifact.abi, address, functionName: 'preview', args: [time] })
	const released = () => client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'releasedEth' })
	const totalEarned = async (time: bigint) => (await preview(time)) + (await released())
	const deploy = async (duration: bigint, resolutionDuration = duration) => {
		const hash = await writeContractAndWait(client, () => client.sendTransaction({ data: encodeDeployData({ abi: harnessArtifact.abi, bytecode: `0x${harnessArtifact.evm.bytecode.object}`, args: [Number(duration), Number(resolutionDuration)] }) }))
		const receipt = await client.waitForTransactionReceipt({ hash })
		if (receipt.contractAddress === undefined) throw new Error('Capital fee harness deployment address missing')
		const deployedHarness = receipt.contractAddress
		const deployedStreams = await client.readContract({ abi: harnessArtifact.abi, address: deployedHarness, functionName: 'streams' })
		return { harness: deployedHarness, address: deployedStreams }
	}
	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		client = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const deployed = await deploy(100n)
		harness = deployed.harness
		address = deployed.address
		await setBaselineSnapshot()
	})

	test('fee duration bindings preserve schedule bounds and uint8 overflow diagnostics', async () => {
		const both = await deploy(100n, 300n)
		const duration = (kind: number) => client.readContract({ abi: artifact.abi, address: both.address, functionName: 'rewardDuration', args: [kind] })
		expect(await duration(0)).toBe(100n)
		expect(await duration(1)).toBe(300n)
		for (const kind of [2, 254]) await expect(duration(kind)).rejects.toThrow('Module requires a clone')
		await expect(duration(255)).rejects.toThrow('arithmetic underflow or overflow')
	})

	test('same-duration fractions combine exactly without a scaling-rounding shortfall', async () => {
		const thirds = await deploy(3n)
		await getAnvilWindowEthereum().setTime(9n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: thirds.harness, functionName: 'addTwice', args: [1n, 2n] }))
		for (const [time, expected] of [
			[11n, 1n],
			[12n, 2n],
			[13n, 3n],
		] as const)
			expect(await client.readContract({ abi: artifact.abi, address: thirds.address, functionName: 'preview', args: [time] })).toBe(expected)
	})

	test('low-decimal fees vest throughout the horizon instead of at its last second', async () => {
		await add(10n, 80n)
		expect(await totalEarned(60n)).toBe(40n)
		expect(await totalEarned(109n)).toBe(79n)
		expect(await totalEarned(110n)).toBe(80n)
	})

	test('independent end times preserve every funded attoETH and never accelerate old income', async () => {
		const streams = [
			{ start: 10n, duration: 100n, eth: 1003n },
			{ start: 20n, duration: 100n, eth: 307n },
			{ start: 35n, duration: 100n, eth: 5n },
		]
		for (const stream of streams) await add(stream.start, stream.eth)
		for (const time of [35n, 109n, 110n, 111n, 119n, 120n, 121n, 134n, 135n, 200n]) expect(await totalEarned(time)).toBe(totalVested(streams, time))
		await getAnvilWindowEthereum().setTime(200n)
		await release(200n)
		expect(await released()).toBe(1315n)
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'outstandingEth', args: [0] })).toBe(0n)
		expect(await preview(300n)).toBe(0n)
	})

	test('purchase and resolution schedules vest over their own durations and release together', async () => {
		const both = await deploy(100n, 300n)
		const duration = (schedule: number) => client.readContract({ abi: artifact.abi, address: both.address, functionName: 'rewardDuration', args: [schedule] })
		const outstanding = (schedule: number) => client.readContract({ abi: artifact.abi, address: both.address, functionName: 'outstandingEth', args: [schedule] })
		expect([await duration(0), await duration(1)]).toEqual([100n, 300n])
		await expect(duration(2)).rejects.toThrow('Module requires a clone')
		await expect(duration(255)).rejects.toThrow()
		await getAnvilWindowEthereum().setTime(9n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: both.harness, functionName: 'add', args: [1000n] }))
		await getAnvilWindowEthereum().setTime(10n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: both.harness, functionName: 'addResolution', args: [3001n] }))
		const purchase = { start: 10n, duration: 100n, eth: 1000n }
		const resolution = { start: 11n, duration: 300n, eth: 3001n }
		// Each schedule keeps its own exact numerator over its own duration; their sum is the module's quote.
		const quote = (time: bigint) => vested(purchase.eth, purchase, time) / purchase.duration + vested(resolution.eth, resolution, time) / resolution.duration
		// Funding the resolution fee released the purchase income earned until then; the preview adds what remains.
		const earned = async (time: bigint) => (await client.readContract({ abi: artifact.abi, address: both.address, functionName: 'preview', args: [Number(time)] })) + (await client.readContract({ abi: harnessArtifact.abi, address: both.harness, functionName: 'releasedEth' }))
		for (const time of [11n, 60n, 110n, 111n, 200n, 310n, 311n, 400n]) expect(await earned(time)).toBe(quote(time))
		await getAnvilWindowEthereum().setTime(159n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: both.harness, functionName: 'release', args: [160] }))
		expect(await client.readContract({ abi: harnessArtifact.abi, address: both.harness, functionName: 'releasedEth' })).toBe(quote(160n))
		expect(await client.readContract({ abi: artifact.abi, address: both.address, functionName: 'releasedThrough' })).toBe(160n)
		expect([await outstanding(0), await outstanding(1)]).toEqual([0n, 3001n - vested(resolution.eth, resolution, 160n) / resolution.duration])
	})

	test('funding in the same second merges storage while preserving each stream remainder', async () => {
		await getAnvilWindowEthereum().setTime(9n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'addTwice', args: [101n, 199n] }))
		expect(await totalEarned(109n)).toBe(297n)
		expect(await totalEarned(110n)).toBe(300n)
		await add(20n, 107n)
		expect(await totalEarned(110n)).toBe(396n)
		expect(await totalEarned(120n)).toBe(407n)
	})

	test('checkpoint frequency and an exact oracle-expiry split cannot alter entitlement', async () => {
		const streams = [
			{ start: 10n, duration: 100n, eth: 901n },
			{ start: 20n, duration: 100n, eth: 2003n },
		]
		for (const stream of streams) await add(stream.start, stream.eth)
		await getAnvilWindowEthereum().setTime(250n)
		for (const time of [20n, 21n, 22n, 49n, 50n, 99n, 100n, 101n, 199n, 200n, 250n]) {
			await release(time)
			expect(await released()).toBe(totalVested(streams, time))
		}
		expect(await released()).toBe(2904n)
	})

	test('stale, backwards, future and unauthorized operations cannot alter existing streams', async () => {
		await add(10n, 1001n)
		await getAnvilWindowEthereum().setTime(20n)
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'addWithoutCheckpoint', args: [10n] }))).rejects.toThrow('Checkpoint fees before funding')
		await expect(release(10000n)).rejects.toThrow('Future fee checkpoint')
		await expect(release(9n)).rejects.toThrow('Fee time moved backwards')
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'capitalLedger' })).toBe(harness)
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'release', args: [20n] }))).rejects.toThrow('Only capital ledger')
		await expect(deploy(0n)).rejects.toThrow('Invalid fee duration')
		await expect(deploy(100n, 0n)).rejects.toThrow('Invalid fee duration')
		expect(await totalEarned(110n)).toBe(1001n)
	})

	test('long histories and late collection remain a fixed-width integral with exact tails', async () => {
		const streams: Stream[] = []
		for (let i = 1; i <= 60; i++) {
			const start = BigInt(i * 11)
			const stream = { start, duration: 100n, eth: BigInt(i * 13 + 3) }
			streams.push(stream)
			await add(stream.start, stream.eth)
			expect(await totalEarned(start + 47n)).toBe(totalVested(streams, start + 47n))
			expect(await totalEarned(start + 100n)).toBe(totalVested(streams, start + 100n))
		}
		await getAnvilWindowEthereum().setTime(10000n)
		const hash = await release(10000n)
		const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
		expect(gas).toBeLessThan(500_000n)
		expect(await released()).toBe(totalVested(streams, 10000n))
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ longHistoryReleaseGas: gas })
	})

	test('a sparse cold expiry funds a stream without making the next caller pay for six-slot ancestors', async () => {
		const start = (1n << 24n) + 1n - 100n
		const hash = await add(start, 10n ** 18n + 7n)
		const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ sparseColdFundingGas: gas })
		expect(gas).toBeLessThan(350_000n)
		expect(await totalEarned(start + 100n)).toBe(10n ** 18n + 7n)
	})

	test('full clock-width expiry and outstanding-budget limits fail explicitly rather than wrapping', async () => {
		const maximumTime = 2n ** 48n - 1n
		const maximumBudget = 2n ** 128n - 1n
		const wide = await deploy(maximumTime - 100n)
		const fund = async (start: bigint, eth: bigint) => {
			await getAnvilWindowEthereum().setTime(start - 1n)
			return writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: wide.harness, functionName: 'add', args: [eth] }))
		}
		const quote = () => client.readContract({ abi: artifact.abi, address: wide.address, functionName: 'preview', args: [maximumTime] })
		await fund(10n, maximumBudget)
		expect(await quote()).toBe(maximumBudget)
		await expect(fund(20n, maximumBudget)).rejects.toThrow('Fee budget exceeds token domain')
		await expect(fund(101n, 1n)).rejects.toThrow('Invalid fee duration')
		expect(await quote()).toBe(maximumBudget)
	})

	test('one-second full-budget reuse at a distant timestamp preserves large cumulative integrals', async () => {
		// Anvil's host clock cannot mine near uint48.max. The preceding test
		// covers that endpoint through the contract's explicit timestamp API.
		const distantTime = 2n ** 40n
		const maximumBudget = 2n ** 128n - 1n
		const short = await deploy(1n)
		for (const start of [distantTime - 3n, distantTime - 2n]) {
			await getAnvilWindowEthereum().setTime(start - 1n)
			await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: short.harness, functionName: 'add', args: [maximumBudget] }))
			expect(await client.readContract({ abi: artifact.abi, address: short.address, functionName: 'preview', args: [distantTime] })).toBe(maximumBudget)
		}
		expect(await client.readContract({ abi: harnessArtifact.abi, address: short.harness, functionName: 'releasedEth' })).toBe(maximumBudget)
	})
})
