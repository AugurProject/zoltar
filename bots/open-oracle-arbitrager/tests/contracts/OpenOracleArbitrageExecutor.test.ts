import { encodeAbiParameters, encodeDeployData, getAddress, type Address } from '@zoltar/bot-shared/ethereum'
import { beforeAll, beforeEach, describe, expect, test } from 'bun:test'
import { useIsolatedAnvilNode } from '../../../../solidity/ts/testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, type WriteClient, writeContractAndWait } from '../../../../solidity/ts/testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../../../solidity/ts/testSupport/simulator/utils/constants'
import { ensureDefined } from '../../../../solidity/ts/testSupport/simulator/utils/testUtils'
import { setupTestAccounts } from '../../../../solidity/ts/testSupport/simulator/utils/utilities'
import { executorArtifact } from '#contracts/artifacts.generated'
import { feeTokenArtifact, routerArtifact, targetArtifact, tokenArtifact, v4PoolManagerArtifact, wethArtifact } from './harness-artifacts.generated.ts'
import { statoblast_openOracle_OpenOracle_OpenOracle as openOracleArtifact } from '../../../../solidity/ts/types/contractArtifact'

describe('OpenOracle arbitrage executor', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let executor: Address
	let openOracle: Address
	let router: Address
	let target: Address

	const deploy = async (artifact: typeof executorArtifact | typeof openOracleArtifact | typeof targetArtifact | typeof tokenArtifact | typeof feeTokenArtifact | typeof routerArtifact | typeof v4PoolManagerArtifact | typeof wethArtifact, args: readonly unknown[] = []) => {
		const hash = await client.sendTransaction({
			data: encodeDeployData({
				abi: artifact.abi,
				args,
				bytecode: `0x${artifact.evm.bytecode.object}`,
			}),
		})
		const receipt = await client.waitForTransactionReceipt({ hash })
		if (receipt.contractAddress === null || receipt.contractAddress === undefined) throw new Error('deployment address missing')
		return receipt.contractAddress
	}

	const game = (token1: Address, token2: Address) => ({
		callbackContract: getAddress('0x0000000000000000000000000000000000000000'),
		callbackGasLimit: 0,
		currentAmount1: 1_000n,
		currentAmount2: 1_000n,
		currentReporter: getAddress('0x0000000000000000000000000000000000000001'),
		disputeDelay: 0,
		escalationHalt: 10_000n,
		feePercentage: 0,
		flags: 0,
		lastReportOppoTime: 0,
		multiplier: 120,
		numReports: 0,
		protocolFee: 0,
		protocolFeeRecipient: getAddress('0x0000000000000000000000000000000000000000'),
		reportTimestamp: 1,
		settlementTime: 100,
		settlementTimestamp: 0,
		settlerRewardAttoEth: 0n,
		token1,
		token2,
	})

	const helper = () => ({
		blockNumber: 1n,
		blockTimestamp: 1n,
		creator: client.account.address,
		reportId: 1n,
	})

	const timing = {
		blockNumber: 0n,
		blockNumberBound: 0n,
		blockTimestamp: 0n,
		blockTimestampBound: 0n,
	}

	const mintToken = (token: Address, to: Address, amount: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [to, amount] }))
	const approveToken = (token: Address, spender: Address, amount: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [spender, amount] }))
	const tokenBalance = (token: Address, holder: Address) => client.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [holder] })
	const tokenAllowance = (token: Address, owner: Address, spender: Address) => client.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'allowance', args: [owner, spender] })
	const wethBalanceAttoEth = (weth: Address, holder: Address) => client.readContract({ abi: wethArtifact.abi, address: weth, functionName: 'balanceOf', args: [holder] })
	const openOracleHolding = (token: Address) => client.readContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'tokenHolder', args: [client.account.address, token] })
	const deployTokenPair = async () => [await deploy(tokenArtifact, ['Token 1', 'TK1']), await deploy(tokenArtifact, ['Token 2', 'TK2'])] as const

	const parentBlock = async () => {
		const block = await client.getBlock()
		if (block.number === undefined || block.hash == null) throw new Error('parent block identity missing')
		return { hash: block.hash, number: block.number, timestamp: block.timestamp }
	}

	/** Hedges report token2 against token1 through `router` in the next block and funds a 1_200 token1 dispute. */
	const hedgeAndDispute = async (route: { hedgeWethLimitAttoEth: bigint; newAmount2: bigint; router: Address; venue: 0 | 1 | 2 }, token1: Address, token2: Address, oracleGame = game(token1, token2)) => {
		const parent = await parentBlock()
		return await writeContractAndWait(client, () =>
			client.writeContract({
				abi: executorArtifact.abi,
				address: executor,
				account: client.account,
				functionName: 'hedgeAndDispute',
				args: [
					{
						expectedParentBlockHash: parent.hash,
						hedgeWethLimitAttoEth: route.hedgeWethLimitAttoEth,
						newAmount1: 1_200n,
						newAmount2: route.newAmount2,
						openOracle: target,
						poolFee: 3_000,
						router: route.router,
						swapDeadline: parent.timestamp + 1_000n,
						venue: route.venue,
					},
					oracleGame,
					helper(),
					{ ...timing, blockNumber: parent.number },
				],
			}),
		)
	}

	/** Funds a 1_200 token1 dispute against the target report with 900 token2. */
	const disputeRequest = (token1: Address, token2: Address) =>
		({
			abi: executorArtifact.abi,
			address: executor,
			functionName: 'dispute',
			args: [target, 1_200n, 900n, game(token1, token2), helper(), timing],
		}) as const

	const settleAndWithdraw = (lifecycle: { amount1: bigint; amount2: bigint; parent: { hash: `0x${string}`; number: bigint } }, token1: Address, token2: Address, reportId = 1n) =>
		({
			abi: executorArtifact.abi,
			address: executor,
			functionName: 'settleAndWithdraw',
			args: [{ amount1: lifecycle.amount1, amount2: lifecycle.amount2, expectedParentBlockHash: lifecycle.parent.hash, openOracle, parentBlockNumber: lifecycle.parent.number }, game(token1, token2), { ...helper(), reportId }],
		}) as const

	beforeAll(async () => {
		const window = getAnvilWindowEthereum()
		await setupTestAccounts(window)
		client = createWriteClient(window, ensureDefined(TEST_ADDRESSES[0], 'test account missing'))
		executor = await deploy(executorArtifact)
		openOracle = await deploy(openOracleArtifact)
		target = await deploy(targetArtifact)
		router = await deploy(routerArtifact)
		await setBaselineSnapshot()
	})

	beforeEach(() => {
		const window = getAnvilWindowEthereum()
		client = createWriteClient(window, ensureDefined(TEST_ADDRESSES[0], 'test account missing'))
	})

	for (const flags of [0, 32]) {
		for (const escalationHalt of [999n, 1_000n, 1_001n]) {
			test(`#1558 contributions match fee flag ${flags} at halt ${escalationHalt}`, async () => {
				const [token1, token2] = await deployTokenPair()
				const oracleGame = { ...game(token1, token2), flags, escalationHalt, feePercentage: 100_000, protocolFee: 200_000 }
				const fees = flags === 32 && escalationHalt > 1_000n ? 0n : 30n
				const sell = await client.readContract({ abi: executorArtifact.abi, address: executor, functionName: 'contributions', args: [oracleGame, 1_200n, 900n] })
				expect([...sell]).toEqual([2_200n + fees, 0n])
				const buy = await client.readContract({ abi: executorArtifact.abi, address: executor, functionName: 'contributions', args: [oracleGame, 1_200n, 1_500n] })
				expect([...buy]).toEqual([200n, 2_500n + fees])
			})
		}
	}

	test('funds a vanilla-token dispute atomically and retains no operation-pulled token or allowance', async () => {
		const [token1, token2] = await deployTokenPair()
		await mintToken(token1, client.account.address, 10_000n)
		await mintToken(token2, client.account.address, 10_000n)
		await approveToken(token1, executor, 2_200n)
		await writeContractAndWait(client, () => client.writeContract(disputeRequest(token1, token2)))
		expect(await tokenBalance(token1, executor)).toBe(0n)
		expect(await tokenAllowance(token1, executor, target)).toBe(0n)
		expect(await tokenBalance(token1, target)).toBe(2_200n)
	})

	for (const hedged of [false, true]) {
		for (const newAmount2 of [900n, 1_500n]) {
			test(`#1907 corrects a wallet-attributed report with ordinary accounting (hedged=${hedged}, token2=${newAmount2})`, async () => {
				const [token1, token2] = await deployTokenPair()
				const sponsor = createWriteClient(getAnvilWindowEthereum(), ensureDefined(TEST_ADDRESSES[1], 'sponsor missing'))
				for (const token of [token1, token2]) {
					await mintToken(token, client.account.address, 20_000n)
					await mintToken(token, router, 10_000n)
					await mintToken(token, executor, 77n)
					await mintToken(token, sponsor.account.address, 10_000n)
					await writeContractAndWait(sponsor, () => sponsor.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'approve', args: [openOracle, 10_000n] }))
					await approveToken(token, executor, 10_000n)
				}
				const { settlerRewardAttoEth, ...initial } = {
					...game(token1, token2),
					currentAmount1: 834n,
					currentAmount2: 834n,
					currentReporter: sponsor.account.address,
					feePercentage: 100_000,
					protocolFee: 200_000,
					protocolFeeRecipient: sponsor.account.address,
					flags: 4,
					reportTimestamp: 0,
				}
				const reportId = await client.readContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'nextReportId' })
				const reportHash = await writeContractAndWait(sponsor, () =>
					sponsor.writeContract({
						abi: openOracleArtifact.abi,
						address: openOracle,
						functionName: 'report',
						args: [{ ...initial, settlerReward: settlerRewardAttoEth }, false, false, timing],
					}),
				)
				const receipt = await client.getTransactionReceipt({ hash: reportHash })
				const block = await client.getBlock({ blockNumber: receipt.blockNumber })
				const reported = { ...initial, reportTimestamp: Number(block.number), lastReportOppoTime: Number(block.timestamp) }
				const preimageHelper = { blockNumber: receipt.blockNumber, blockTimestamp: block.timestamp, creator: sponsor.account.address, reportId }
				// A separate caller pays and attributes the replacement to the wallet without its signature.
				const attributedHash = await writeContractAndWait(sponsor, () =>
					sponsor.writeContract({
						abi: openOracleArtifact.abi,
						address: openOracle,
						functionName: 'dispute',
						args: [reportId, 1_000n, 1_000n, client.account.address, false, false, { ...reported, settlerReward: settlerRewardAttoEth }, preimageHelper, timing],
					}),
				)
				const attributedReceipt = await client.getTransactionReceipt({ hash: attributedHash })
				const attributedBlock = await client.getBlock({ blockNumber: attributedReceipt.blockNumber })
				const oracleGame = { ...initial, currentAmount1: 1_000n, currentAmount2: 1_000n, currentReporter: client.account.address, settlerRewardAttoEth, reportTimestamp: Number(attributedBlock.number), lastReportOppoTime: Number(attributedBlock.timestamp) }
				expect(await tokenBalance(token1, client.account.address)).toBe(20_000n)
				expect(await tokenBalance(token2, client.account.address)).toBe(20_000n)
				const before1 = await tokenBalance(token1, openOracle)
				const before2 = await tokenBalance(token2, openOracle)
				const [contribution1, contribution2] = await client.readContract({ abi: executorArtifact.abi, address: executor, functionName: 'contributions', args: [oracleGame, 1_200n, newAmount2] })
				const parent = await parentBlock()
				if (hedged) {
					await writeContractAndWait(client, () =>
						client.writeContract({
							abi: executorArtifact.abi,
							address: executor,
							functionName: 'hedgeAndDispute',
							args: [{ openOracle, router, venue: 0, poolFee: 3_000, newAmount1: 1_200n, newAmount2, hedgeWethLimitAttoEth: newAmount2 === 900n ? 900n : 1_100n, swapDeadline: parent.timestamp + 100n, expectedParentBlockHash: parent.hash }, oracleGame, preimageHelper, { ...timing, blockNumber: parent.number }],
						}),
					)
				} else {
					await writeContractAndWait(client, () =>
						client.writeContract({
							abi: executorArtifact.abi,
							address: executor,
							functionName: 'dispute',
							args: [openOracle, 1_200n, newAmount2, oracleGame, preimageHelper, timing],
						}),
					)
				}
				const routedToken1 = newAmount2 === 900n ? 1_000n : -1_030n
				const hedge1 = hedged ? routedToken1 : 0n
				const hedge2 = -hedge1
				expect(await tokenBalance(token1, client.account.address)).toBe(20_000n - contribution1 + hedge1)
				expect(await tokenBalance(token2, client.account.address)).toBe(20_000n - contribution2 + hedge2)
				expect(await tokenBalance(token1, openOracle)).toBe(before1 + contribution1)
				expect(await tokenBalance(token2, openOracle)).toBe(before2 + contribution2)
				for (const token of [token1, token2]) {
					expect(await tokenBalance(token, executor)).toBe(77n)
					expect(await tokenAllowance(token, executor, openOracle)).toBe(0n)
					expect(await tokenAllowance(token, executor, router)).toBe(0n)
				}
				// The old report credit belongs to the wallet, even when it is also the new reporter.
				expect(await openOracleHolding(newAmount2 === 900n ? token1 : token2)).toBe(2_011n)
				const corrected = await client.readContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'storedGame', args: [reportId] })
				expect(corrected[2]).toBe(client.account.address)
				expect(corrected[0]).toBe(1_200n)
				expect(corrected[1]).toBe(newAmount2)
			})
		}
	}

	test('preserves an unsolicited balance that has no withdrawal path', async () => {
		const [token1, token2] = await deployTokenPair()
		await mintToken(token1, client.account.address, 10_100n)
		await writeContractAndWait(client, () => client.writeContract({ abi: tokenArtifact.abi, address: token1, functionName: 'transfer', args: [executor, 100n] }))
		await approveToken(token1, executor, 2_200n)
		await writeContractAndWait(client, () => client.writeContract(disputeRequest(token1, token2)))
		expect(await tokenBalance(token1, executor)).toBe(100n)
		expect(await tokenBalance(token1, target)).toBe(2_200n)
	})

	test('reverts the complete execution when a token charges a transfer fee', async () => {
		const token1 = await deploy(feeTokenArtifact, [100n])
		const token2 = await deploy(tokenArtifact, ['Token 2', 'TK2'])
		await writeContractAndWait(client, () => client.writeContract({ abi: feeTokenArtifact.abi, address: token1, functionName: 'mint', args: [client.account.address, 10_000n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: feeTokenArtifact.abi, address: token1, functionName: 'approve', args: [executor, 2_200n] }))
		await expect(client.simulateContract({ ...disputeRequest(token1, token2), account: client.account })).rejects.toThrow('Token transfer to executor was not exact')
		expect(await client.readContract({ abi: feeTokenArtifact.abi, address: token1, functionName: 'balanceOf', args: [executor] })).toBe(0n)
		expect(await client.readContract({ abi: feeTokenArtifact.abi, address: token1, functionName: 'balanceOf', args: [target] })).toBe(0n)
	})

	test('binds bundled execution to the exact canonical parent block', async () => {
		const parent = await parentBlock()
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: executorArtifact.abi,
				address: executor,
				functionName: 'assertParentBlock',
				args: [parent.number, parent.hash],
			}),
		)
		await getAnvilWindowEthereum().request({ method: 'evm_mine', params: [] })
		await expect(
			client.simulateContract({
				abi: executorArtifact.abi,
				address: executor,
				functionName: 'assertParentBlock',
				args: [parent.number, parent.hash],
			}),
		).rejects.toThrow('Execution must target the next block')
		await expect(
			client.simulateContract({
				abi: executorArtifact.abi,
				address: executor,
				functionName: 'assertParentBlock',
				args: [parent.number + 1n, `0x${'ff'.repeat(32)}`],
			}),
		).rejects.toThrow('canonical parent block changed')
	})

	test('rejects unauthenticated Uniswap V4 unlock callbacks', async () => {
		await expect(
			client.simulateContract({
				abi: executorArtifact.abi,
				address: executor,
				account: client.account,
				functionName: 'unlockCallback',
				args: ['0x'],
			}),
		).rejects.toThrow('Unauthorized Uniswap V4 unlock callback')
	})

	test('binds the Uniswap V4 callback to one exact invocation without exposing unrelated token balances', async () => {
		const weth = await deploy(wethArtifact)
		const token = await deploy(tokenArtifact, ['Token 2', 'TK2'])
		const unrelatedToken = await deploy(tokenArtifact, ['Unrelated Token', 'OTHER'])
		const poolManager = await deploy(v4PoolManagerArtifact)
		await writeContractAndWait(client, () => client.sendTransaction({ to: weth, value: 10_000n }))
		await writeContractAndWait(client, () => client.sendTransaction({ to: poolManager, value: 10_000n }))
		await mintToken(token, client.account.address, 10_000n)
		await mintToken(unrelatedToken, executor, 77n)
		await writeContractAndWait(client, () => client.writeContract({ abi: wethArtifact.abi, address: weth, functionName: 'approve', args: [executor, 2_200n] }))
		await approveToken(token, executor, 1_000n)
		const alteredCallback = encodeAbiParameters(
			[
				{
					type: 'tuple',
					components: [
						{ name: 'token', type: 'address' },
						{ name: 'poolFee', type: 'uint24' },
						{ name: 'buyToken', type: 'bool' },
						{ name: 'amount', type: 'uint256' },
						{ name: 'limit', type: 'uint256' },
					],
				},
			],
			[{ amount: 77n, buyToken: false, limit: 0n, poolFee: 3_000, token: unrelatedToken }],
		)
		await writeContractAndWait(client, () => client.writeContract({ abi: v4PoolManagerArtifact.abi, address: poolManager, functionName: 'setCallbackAttack', args: [alteredCallback, false] }))
		const route = { hedgeWethLimitAttoEth: 900n, newAmount2: 900n, router: poolManager, venue: 2 } as const
		await expect(hedgeAndDispute(route, weth, token)).rejects.toThrow('Unauthorized Uniswap V4 callback payload')
		expect(await tokenBalance(unrelatedToken, executor)).toBe(77n)

		await writeContractAndWait(client, () => client.writeContract({ abi: v4PoolManagerArtifact.abi, address: poolManager, functionName: 'setCallbackAttack', args: ['0x', true] }))
		await expect(hedgeAndDispute(route, weth, token)).rejects.toThrow('Unauthorized Uniswap V4 unlock callback')
		expect(await tokenBalance(unrelatedToken, executor)).toBe(77n)
	})

	test('atomically isolates exact lifecycle proceeds from permissionless dust and another same-token position', async () => {
		const [token1, token2] = await deployTokenPair()
		await mintToken(token1, client.account.address, 3_001n)
		await mintToken(token2, client.account.address, 5_001n)
		await approveToken(token1, openOracle, 3_001n)
		await approveToken(token2, openOracle, 5_001n)
		await writeContractAndWait(client, () => client.writeContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'deposit', args: [token1, 3_000n, client.account.address] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'deposit', args: [token2, 5_000n, client.account.address] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'deposit', args: [token1, 1n, client.account.address] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'deposit', args: [token2, 1n, client.account.address] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'approveInternal', args: [executor, token1, 2n ** 256n - 1n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: openOracleArtifact.abi, address: openOracle, functionName: 'approveInternal', args: [executor, token2, 2n ** 256n - 1n] }))
		const parent = await parentBlock()
		await writeContractAndWait(client, () => client.writeContract(settleAndWithdraw({ amount1: 1_000n, amount2: 2_000n, parent: parent }, token1, token2)))
		expect(await openOracleHolding(token1)).toBe(2_002n)
		expect(await openOracleHolding(token2)).toBe(3_002n)
		expect(await tokenBalance(token1, client.account.address)).toBe(1_000n)
		expect(await tokenBalance(token2, client.account.address)).toBe(2_000n)
		await getAnvilWindowEthereum().request({ method: 'evm_mine', params: [] })
		await expect(client.simulateContract(settleAndWithdraw({ amount1: 1n, amount2: 1n, parent }, token1, token2))).rejects.toThrow('Execution must target the next block')
		expect(await openOracleHolding(token1)).toBe(2_002n)
		const secondParent = await parentBlock()
		await writeContractAndWait(client, () => client.writeContract(settleAndWithdraw({ amount1: 2_000n, amount2: 3_000n, parent: secondParent }, token1, token2, 2n)))
		expect(await openOracleHolding(token1)).toBe(2n)
		expect(await openOracleHolding(token2)).toBe(2n)
		expect(await tokenBalance(token1, client.account.address)).toBe(3_000n)
		expect(await tokenBalance(token2, client.account.address)).toBe(5_000n)
	})

	test.each([0, 1] as const)('atomically sells the report token through venue %d, funds the dispute, and refunds hedge WETH', async venue => {
		const [token1, token2] = await deployTokenPair()
		await mintToken(token1, client.account.address, 10_000n)
		await mintToken(token2, client.account.address, 10_000n)
		await mintToken(token1, router, 10_000n)
		await approveToken(token1, executor, 2_200n)
		await approveToken(token2, executor, 1_000n)
		await hedgeAndDispute({ hedgeWethLimitAttoEth: 900n, newAmount2: 900n, router, venue }, token1, token2)
		expect(await tokenBalance(token1, client.account.address)).toBe(8_800n)
		expect(await tokenBalance(token1, target)).toBe(2_200n)
		expect(await tokenBalance(token2, router)).toBe(1_000n)
		expect(await tokenAllowance(token1, executor, router)).toBe(0n)
		expect(await tokenAllowance(token2, executor, router)).toBe(0n)
	})

	test.each([0, 1] as const)('atomically buys the report token through venue %d with a capped WETH input and funds the dispute', async venue => {
		const [token1, token2] = await deployTokenPair()
		await mintToken(token1, client.account.address, 10_000n)
		await mintToken(token2, client.account.address, 10_000n)
		await mintToken(token2, router, 10_000n)
		await approveToken(token1, executor, 1_300n)
		await approveToken(token2, executor, 1_300n)
		await hedgeAndDispute({ hedgeWethLimitAttoEth: 1_100n, newAmount2: 1_300n, router, venue }, token1, token2)
		expect(await tokenBalance(token1, client.account.address)).toBe(8_800n)
		expect(await tokenBalance(token2, client.account.address)).toBe(8_700n)
		expect(await tokenBalance(token1, target)).toBe(200n)
		expect(await tokenBalance(token2, target)).toBe(2_300n)
		expect(await tokenAllowance(token1, executor, router)).toBe(0n)
		expect(await tokenAllowance(token2, executor, router)).toBe(0n)
	})

	test('atomically sells the report token through a hookless Uniswap V4 native-ETH pool', async () => {
		const weth = await deploy(wethArtifact)
		const token = await deploy(tokenArtifact, ['Token 2', 'TK2'])
		const poolManager = await deploy(v4PoolManagerArtifact)
		await writeContractAndWait(client, () => client.sendTransaction({ to: weth, value: 10_000n }))
		await writeContractAndWait(client, () => client.sendTransaction({ to: poolManager, value: 10_000n }))
		await mintToken(token, client.account.address, 10_000n)
		await writeContractAndWait(client, () => client.writeContract({ abi: wethArtifact.abi, address: weth, functionName: 'approve', args: [executor, 2_200n] }))
		await approveToken(token, executor, 1_000n)
		await hedgeAndDispute({ hedgeWethLimitAttoEth: 900n, newAmount2: 900n, router: poolManager, venue: 2 }, weth, token)
		expect(await wethBalanceAttoEth(weth, client.account.address)).toBe(8_800n)
		expect(await wethBalanceAttoEth(weth, target)).toBe(2_200n)
		expect(await tokenBalance(token, poolManager)).toBe(1_000n)
		expect(await client.getBalance({ address: executor })).toBe(0n)
	})

	test.each([false, true])('#1558 atomically buys through V4 with fees-only-at-halt: %s', async feesOnlyAtHalt => {
		const weth = await deploy(wethArtifact)
		const token = await deploy(tokenArtifact, ['Token 2', 'TK2'])
		const staleSyncedToken = await deploy(tokenArtifact, ['Stale Synced Token', 'STALE'])
		const poolManager = await deploy(v4PoolManagerArtifact)
		await writeContractAndWait(client, () => client.sendTransaction({ to: weth, value: 10_000n }))
		await mintToken(token, client.account.address, 10_000n)
		await mintToken(token, poolManager, 10_000n)
		await mintToken(staleSyncedToken, poolManager, 10_000n)
		await writeContractAndWait(client, () => client.writeContract({ abi: v4PoolManagerArtifact.abi, address: poolManager, functionName: 'seedSyncedCurrency', args: [staleSyncedToken] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: wethArtifact.abi, address: weth, functionName: 'approve', args: [executor, 1_300n] }))
		await approveToken(token, executor, 1_300n)
		await hedgeAndDispute({ hedgeWethLimitAttoEth: 1_100n, newAmount2: 1_300n, router: poolManager, venue: 2 }, weth, token, { ...game(weth, token), flags: feesOnlyAtHalt ? 32 : 0, feePercentage: feesOnlyAtHalt ? 100_000 : 0, protocolFee: feesOnlyAtHalt ? 200_000 : 0 })
		expect(await wethBalanceAttoEth(weth, client.account.address)).toBe(8_800n)
		expect(await tokenBalance(token, client.account.address)).toBe(8_700n)
		expect(await wethBalanceAttoEth(weth, target)).toBe(200n)
		expect(await tokenBalance(token, target)).toBe(2_300n)
		expect(await client.getBalance({ address: executor })).toBe(0n)
	})

	test('#1496: the executor collects a nonzero native settler reward through the real sentinel rules', async () => {
		const [token1, token2] = await deployTokenPair()
		for (const token of [token1, token2]) {
			await mintToken(token, target, 1000n)
			await writeContractAndWait(client, () => client.writeContract({ abi: targetArtifact.abi, address: target, functionName: 'approveInternal', args: [executor, token, 1000n] }))
		}
		await getAnvilWindowEthereum().request({ method: 'anvil_setBalance', params: [target, '0x64'] })
		const parent = await parentBlock()
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: executorArtifact.abi,
				address: executor,
				functionName: 'settleAndWithdraw',
				args: [{ amount1: 1000n, amount2: 1000n, expectedParentBlockHash: parent.hash, openOracle: target, parentBlockNumber: parent.number }, { ...game(token1, token2), currentReporter: client.account.address, settlerRewardAttoEth: 100n }, helper()],
			}),
		)
		expect(await client.getBalance({ address: target })).toBe(0n)
		expect(await client.readContract({ abi: targetArtifact.abi, address: target, functionName: 'tokenHolder', args: [executor, getAddress('0x0000000000000000000000000000000000000000')] })).toBe(1n)
		expect(await tokenBalance(token1, client.account.address)).toBe(1000n)
		expect(await tokenBalance(token2, client.account.address)).toBe(1000n)
	})

	test('withdraws exact replacement and dispute credits without consuming unrelated holder balances', async () => {
		const replacementAmount = 2n ** 128n + 1n
		const creditedAmount = replacementAmount
		const token = await deploy(tokenArtifact, ['Replacement Token', 'RPL'])
		await mintToken(token, client.account.address, creditedAmount)
		await approveToken(token, target, creditedAmount)
		await writeContractAndWait(client, () => client.writeContract({ abi: targetArtifact.abi, address: target, functionName: 'credit', args: [token, creditedAmount, client.account.address] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: targetArtifact.abi, address: target, functionName: 'approveInternal', args: [executor, token, replacementAmount] }))
		const residualToken = await deploy(tokenArtifact, ['Disputed Token', 'DIS'])
		await mintToken(residualToken, client.account.address, 130n)
		await approveToken(residualToken, target, 130n)
		await writeContractAndWait(client, () => client.writeContract({ abi: targetArtifact.abi, address: target, functionName: 'credit', args: [residualToken, 130n, client.account.address] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: targetArtifact.abi, address: target, functionName: 'approveInternal', args: [executor, residualToken, 30n] }))
		const parent = await parentBlock()
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: executorArtifact.abi,
				address: executor,
				functionName: 'withdrawReplacementCredit',
				args: [
					{
						amount: replacementAmount,
						expectedParentBlockHash: parent.hash,
						openOracle: target,
						parentBlockNumber: parent.number,
						token,
						residualToken,
						residualAmount: 30n,
					},
					7n,
				],
			}),
		)
		expect(await client.readContract({ abi: targetArtifact.abi, address: target, functionName: 'tokenHolder', args: [client.account.address, token] })).toBe(1n)
		expect(await tokenBalance(token, client.account.address)).toBe(replacementAmount)
		expect(await tokenBalance(residualToken, client.account.address)).toBe(30n)
		expect(await client.readContract({ abi: targetArtifact.abi, address: target, functionName: 'tokenHolder', args: [client.account.address, residualToken] })).toBe(101n)
	})
})
