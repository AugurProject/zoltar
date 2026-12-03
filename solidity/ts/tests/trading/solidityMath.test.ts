import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, encodeFunctionData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { compileArtifactsForTests } from './compileArtifactsForTests'
import { quoteExactInput, quoteExactOutput } from '@zoltar/trading-shared/trading/math'
import { flushSolidityBytecodeCoverageForTest } from '../../testSupport/coverage/traceToSource'

type TradingContracts = Awaited<ReturnType<typeof compileArtifactsForTests>>

// Reference proportional-deposit math for the Solidity parity check: the smaller side limits both deposits.
function quoteAddLiquidity(yesReserve: bigint, noReserve: bigint, maxYes: bigint, maxNo: bigint) {
	const yesLimited = maxYes * noReserve <= maxNo * yesReserve
	const yesUsed = yesLimited ? maxYes : (maxNo * yesReserve) / noReserve
	const noUsed = yesLimited ? (maxYes * noReserve) / yesReserve : maxNo
	return { yesUsed, noUsed }
}

describe('Solidity and TypeScript AMM math parity', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let harness: Address
	let artifact: TradingContracts['contracts/trading/test/TwoWayConstantProductMathHarness.sol']['TwoWayConstantProductMathHarness']

	beforeAll(async () => {
		const contracts = await compileArtifactsForTests()
		artifact = contracts['contracts/trading/test/TwoWayConstantProductMathHarness.sol'].TwoWayConstantProductMathHarness
		const ethereum = getAnvilWindowEthereum()
		const account = `0x${TEST_ADDRESSES[0].toString(16).padStart(40, '0')}`
		await ethereum.impersonateAccount(account)
		await ethereum.setBalance(account, 10n ** 24n)
		client = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const hash = await client.sendTransaction({ data: encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}` }) })
		const receipt = await client.waitForTransactionReceipt({ hash })
		if (receipt.contractAddress === undefined) throw new Error('Math harness deployment address missing')
		harness = receipt.contractAddress
		await setBaselineSnapshot()
	})

	test('matches floor exact-input and ceil exact-output across large values', async () => {
		for (let index = 1n; index <= 40n; index++) {
			const reserveIn = 2n ** (120n + index) + index * 97n
			const reserveOut = 2n ** (180n - index) + index * 193n
			const amountIn = 2n ** (80n + index / 2n)
			const feeBps = (index * 211n) % 9_999n
			const expectedInput = quoteExactInput(reserveIn, reserveOut, amountIn, feeBps)
			const solidityInput = await client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactInput', args: [reserveIn, reserveOut, amountIn, feeBps] })
			expect(solidityInput).toBe(expectedInput.amountOut)

			const requested = reserveOut / (index + 2n)
			const expectedOutput = quoteExactOutput(reserveIn, reserveOut, requested, feeBps)
			const solidityOutput = await client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactOutput', args: [reserveIn, reserveOut, requested, feeBps] })
			expect(solidityOutput).toBe(expectedOutput.amountIn)
			expect(quoteExactInput(reserveIn, reserveOut, solidityOutput, feeBps).amountOut).toBeGreaterThanOrEqual(requested)
		}
	})

	test.each([
		{ name: 'when the reserve and net-input sum exceeds uint256', reserveOutBelowMaximum: 123n },
		{ name: 'with a maximum output reserve and overflowing denominator', reserveOutBelowMaximum: 0n },
	])('matches exact-input math $name', async ({ reserveOutBelowMaximum }) => {
		const maximum = (1n << 256n) - 1n
		const reserveIn = maximum - 10n
		const reserveOut = maximum - reserveOutBelowMaximum
		const amountIn = maximum
		const expected = quoteExactInput(reserveIn, reserveOut, amountIn, 30n)
		const actual = await client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactInput', args: [reserveIn, reserveOut, amountIn, 30n] })
		expect(actual).toBe(expected.amountOut)
	})

	test('full-word forward and inverse quotes agree with an independent rational oracle', async () => {
		const maximum = (1n << 256n) - 1n
		for (const [x, y, input] of [
			[maximum, maximum, maximum],
			[maximum / 10_000n, maximum, maximum / 10_000n],
			[1n, maximum, maximum],
			[maximum, 2n, maximum],
		] as const) {
			for (const fee of [0n, 1n, 30n, 9_999n]) {
				const expected = (input * (10_000n - fee) * y) / (10_000n * x + input * (10_000n - fee))
				if (expected === 0n) continue
				expect(await client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactInput', args: [x, y, input, fee] })).toBe(expected)
				const target = 10_000n * x * expected
				const divisor = (10_000n - fee) * (y - expected)
				const cost = (target + divisor - 1n) / divisor
				expect(await client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactOutput', args: [x, y, expected, fee] })).toBe(cost)
				expect(cost * divisor >= target).toBe(true)
				expect((cost - 1n) * divisor < target).toBe(true)
			}
		}
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactOutput', args: [maximum, 2n, 1n, 1n] })).rejects.toThrow('Swap input exceeds uint256')
		for (const fee of [10_000n, maximum]) await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'quoteExactInput', args: [1n, 3n, 1n, fee] })).rejects.toThrow('Invalid fee')
	})

	test('full-word fallback stays within a bounded quote gas budget', async () => {
		const maximum = (1n << 256n) - 1n
		for (const functionName of ['quoteExactInput', 'quoteExactOutput'] as const) {
			const args = [maximum, maximum, functionName === 'quoteExactInput' ? maximum : maximum / 3n, 30n] as const
			const gas = await client.estimateGas({ to: harness, data: encodeFunctionData({ abi: artifact.abi, functionName, args }) })
			expect(gas).toBeLessThan(1_000_000n)
			console.info(`${functionName} full-word fallback gas: ${gas}`)
		}
	})

	test('selects the limiting proportional deposit before dividing an overflowing quotient', async () => {
		const maximum = (1n << 256n) - 1n
		const expected = quoteAddLiquidity(1n, maximum, maximum, maximum)
		const actual = await client.readContract({ abi: artifact.abi, address: harness, functionName: 'proportionalDeposit', args: [1n, maximum, maximum, maximum] })
		expect(actual[0]).toBe(expected.yesUsed)
		expect(actual[1]).toBe(expected.noUsed)
		expect(actual[0]).toBe(1n)
		expect(actual[1]).toBe(maximum)
	})

	test('preserves imported branchless selection and exact Math panic behavior', async () => {
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'ternary', args: [true, 11n, 29n] })).resolves.toBe(11n)
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'ternary', args: [false, 11n, 29n] })).resolves.toBe(29n)
		await flushSolidityBytecodeCoverageForTest()

		const maximum = (1n << 256n) - 1n
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'mulDiv', args: [maximum, maximum, 0n] })).rejects.toThrow(/division by zero|0x12|4e487b71[0-9a-f]*12/i)
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'mulDiv', args: [maximum, maximum, 1n] })).rejects.toThrow(/underflow or overflow|0x11|4e487b71[0-9a-f]*11/i)
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'panic', args: [0x11n] })).rejects.toThrow(/underflow or overflow|0x11|4e487b71[0-9a-f]*11/i)
		await expect(client.readContract({ abi: artifact.abi, address: harness, functionName: 'panic', args: [0x12n] })).rejects.toThrow(/division by zero|0x12|4e487b71[0-9a-f]*12/i)
	})
})
