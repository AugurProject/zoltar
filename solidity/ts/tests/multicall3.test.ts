import { encodeDeployData, encodeFunctionData, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import { deployContract } from '../testSupport/deployContract'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import assert from '../testSupport/simulator/utils/assert'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { statoblast_Multicall3_Multicall3 } from '../types/contractArtifact'

describe('Multicall3', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient

	const deployMulticall = async () =>
		await deployContract(
			client,
			encodeDeployData({
				abi: statoblast_Multicall3_Multicall3.abi,
				bytecode: `0x${statoblast_Multicall3_Multicall3.evm.bytecode.object}`,
			}),
		)

	const executeCall = async (address: Address, data: Hex, value = 0n) => {
		await writeContractAndWait(client, () =>
			client.sendTransaction({
				to: address,
				data,
				value,
			}),
		)
	}

	beforeEach(async () => {
		mockWindow = getAnvilWindowEthereum()
		client = createWriteClient(mockWindow, TEST_ADDRESSES[0])
		await setupTestAccounts(mockWindow)
	})

	test('block and account helper getters execute successfully', async () => {
		const multicall = await deployMulticall()
		const account = client.account.address
		if (account === null) throw new Error('account address missing')

		const latestBlock = await client.getBlock()
		if (latestBlock.number === undefined) throw new Error('latest block number missing')
		const previousBlockNumber = latestBlock.number - 1n

		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getBlockHash', args: [previousBlockNumber] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getBlockNumber', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getCurrentBlockCoinbase', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getCurrentBlockDifficulty', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getCurrentBlockGasLimit', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getCurrentBlockTimestamp', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getEthBalance', args: [account] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getBasefee', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi: statoblast_Multicall3_Multicall3.abi, functionName: 'getChainId', args: [] }))

		const blockNumber = await client.readContract({
			abi: statoblast_Multicall3_Multicall3.abi,
			address: multicall,
			functionName: 'getBlockNumber',
			args: [],
		})
		const prevrandao = await client.readContract({
			abi: statoblast_Multicall3_Multicall3.abi,
			address: multicall,
			functionName: 'getCurrentBlockDifficulty',
			args: [],
		})
		const chainId = await client.readContract({
			abi: statoblast_Multicall3_Multicall3.abi,
			address: multicall,
			functionName: 'getChainId',
			args: [],
		})

		assert.ok(blockNumber > previousBlockNumber, 'block number should advance while getter transactions execute')
		assert.ok(prevrandao >= 0n, 'prevrandao should be readable through the compatibility getter')
		assert.strictEqual(chainId, 1n, 'test chain id mismatch')
	})

	test('block-aware aggregate variants and getLastBlockHash report the executing block', async () => {
		const multicall = await deployMulticall()
		const abi = statoblast_Multicall3_Multicall3.abi
		const getBlockNumberCall = { callData: encodeFunctionData({ abi, functionName: 'getBlockNumber', args: [] }), target: multicall }
		const failingCall = { callData: '0xdeadbeef' as Hex, target: multicall }

		const [tryBlockNumber, tryBlockHash, tryResults] = await client.readContract({ abi, address: multicall, functionName: 'tryBlockAndAggregate', args: [false, [getBlockNumberCall, failingCall]] })
		const executingBlockNumber = await client.readContract({ abi, address: multicall, functionName: 'getBlockNumber', args: [] })
		assert.strictEqual(tryBlockNumber, executingBlockNumber, 'tryBlockAndAggregate must report the executing block number')
		assert.strictEqual(tryBlockHash, `0x${'00'.repeat(32)}`, 'blockhash of the executing block is zero')
		assert.strictEqual(tryResults.length, 2, 'tryBlockAndAggregate must return one result per call')
		assert.strictEqual(tryResults[0]?.success, true, 'successful subcall must be reported as successful')
		assert.strictEqual(tryResults[1]?.success, false, 'failing subcall must be reported as failed when failures are allowed')

		const [blockNumber, blockHash, results] = await client.readContract({ abi, address: multicall, functionName: 'blockAndAggregate', args: [[getBlockNumberCall]] })
		assert.strictEqual(blockNumber, executingBlockNumber, 'blockAndAggregate must report the executing block number')
		assert.strictEqual(blockHash, `0x${'00'.repeat(32)}`, 'blockhash of the executing block is zero')
		assert.strictEqual(results[0]?.success, true, 'blockAndAggregate subcall must succeed')

		const lastBlockHash = await client.readContract({ abi, address: multicall, functionName: 'getLastBlockHash', args: [] })
		const previousBlock = await client.getBlock({ blockNumber: executingBlockNumber - 1n })
		assert.strictEqual(lastBlockHash, previousBlock.hash, 'getLastBlockHash must return the hash of the block before the executing block')

		await executeCall(multicall, encodeFunctionData({ abi, functionName: 'getLastBlockHash', args: [] }))
		await executeCall(multicall, encodeFunctionData({ abi, functionName: 'tryBlockAndAggregate', args: [false, [getBlockNumberCall, failingCall]] }))
		await executeCall(multicall, encodeFunctionData({ abi, functionName: 'blockAndAggregate', args: [[getBlockNumberCall]] }))
	})

	test('every required-success aggregate variant exposes the canonical call failure', async () => {
		const multicall = await deployMulticall()
		const abi = statoblast_Multicall3_Multicall3.abi
		const failingCall = { callData: '0xdeadbeef' as Hex, target: multicall }
		const failureCases = [
			encodeFunctionData({ abi, functionName: 'aggregate', args: [[failingCall]] }),
			encodeFunctionData({ abi, functionName: 'tryAggregate', args: [true, [failingCall]] }),
			encodeFunctionData({ abi, functionName: 'tryBlockAndAggregate', args: [true, [failingCall]] }),
			encodeFunctionData({ abi, functionName: 'blockAndAggregate', args: [[failingCall]] }),
			encodeFunctionData({
				abi,
				functionName: 'aggregate3',
				args: [[{ ...failingCall, allowFailure: false }]],
			}),
			encodeFunctionData({
				abi,
				functionName: 'aggregate3Value',
				args: [[{ ...failingCall, allowFailure: false, value: 0n }]],
			}),
		]

		for (const data of failureCases) {
			await assert.rejects(executeCall(multicall, data), /Multicall3: call failed/)
		}
		assert.strictEqual(await client.getBalance({ address: multicall }), 0n, 'rejected aggregate calls must not retain ETH')
	})

	test('aggregate3Value rejects a value mismatch and rolls back successful subcalls', async () => {
		const multicall = await deployMulticall()
		const recipient = createWriteClient(mockWindow, TEST_ADDRESSES[1]).account.address
		const recipientBalanceBefore = await client.getBalance({ address: recipient })
		const multicallBalanceBefore = await client.getBalance({ address: multicall })
		const data = encodeFunctionData({
			abi: statoblast_Multicall3_Multicall3.abi,
			functionName: 'aggregate3Value',
			args: [
				[
					{
						allowFailure: false,
						callData: '0x',
						target: recipient,
						value: 1n,
					},
				],
			],
		})

		await assert.rejects(executeCall(multicall, data, 2n), /Multicall3: value mismatch/)
		assert.strictEqual(await client.getBalance({ address: recipient }), recipientBalanceBefore, 'value mismatch must roll back successful value subcalls')
		assert.strictEqual(await client.getBalance({ address: multicall }), multicallBalanceBefore, 'value mismatch must not retain the excess msg.value')
	})
})
