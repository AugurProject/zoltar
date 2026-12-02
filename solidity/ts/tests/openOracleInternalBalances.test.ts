import { encodeDeployData, getAddress, hexToBytes, keccak256, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import { deployContract } from '../testSupport/deployContract'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import assert from '../testSupport/simulator/utils/assert'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { MAX_UINT256, TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { ensureDefined } from '../testSupport/simulator/utils/testUtils'
import { setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { statoblast_openOracle_OpenOracle_OpenOracle, statoblast_WETH9_WETH9, test_statoblast_FalseReturningERC20_FalseReturningERC20 } from '../types/contractArtifact'

const oracleAbi = statoblast_openOracle_OpenOracle_OpenOracle.abi
const wethAbi = statoblast_WETH9_WETH9.abi
const ETH = getAddress('0x0000000000000000000000000000000000000000')
const PERMIT2 = getAddress('0x000000000022D473030F116dDEE9F6B43aC78BA3')
const STOP_BYTECODE = new Uint8Array([0x00])
const REVERT_BYTECODE = hexToBytes('0x60006000fd')
const NO_TIMING = { blockNumber: 0n, blockNumberBound: 0n, blockTimestamp: 0n, blockTimestampBound: 0n }

describe('OpenOracle internal balances', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let owner: WriteClient
	let spender: WriteClient
	let recipient: WriteClient
	let openOracle: Address
	let weth: Address

	const clientFor = (index: number) => createWriteClient(mockWindow, ensureDefined(TEST_ADDRESSES[index], `missing test account ${index.toString()}`))

	const assertCustomError = async (execute: () => Promise<unknown>, errorName: string) => {
		let rejection: unknown
		try {
			await execute()
		} catch (error) {
			rejection = error
		}
		if (!(rejection instanceof Error)) throw new Error(`Expected ${errorName} custom error`)
		const selector = keccak256(`${errorName}()`).slice(0, 10).toLowerCase()
		const message = rejection.message.toLowerCase()
		assert.ok(message.includes(errorName.toLowerCase()) || message.includes(selector), `Expected ${errorName} (${selector}), received: ${rejection.message}`)
	}

	const held = async (holder: Address, token: Address) => await owner.readContract({ abi: oracleAbi, address: openOracle, functionName: 'tokenHolder', args: [holder, token] })
	const internalAllowance = async (from: Address, to: Address, token: Address) => await owner.readContract({ abi: oracleAbi, address: openOracle, functionName: 'internalAllowance', args: [from, to, token] })
	const wethBalanceAttoEth = async (account: Address) => await owner.readContract({ abi: wethAbi, address: weth, functionName: 'balanceOf', args: [account] })

	const depositEth = async (client: WriteClient, amount: bigint) => await writeContractAndWait(client, () => client.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'deposit', args: [ETH, amount, client.account.address], value: amount }))

	const approveInternal = async (client: WriteClient, to: Address, token: Address, amount: bigint) => await writeContractAndWait(client, () => client.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'approveInternal', args: [to, token, amount] }))

	const fundWeth = async (client: WriteClient, amount: bigint) => {
		await writeContractAndWait(client, () => client.writeContract({ abi: wethAbi, address: weth, functionName: 'deposit', args: [], value: amount }))
		await writeContractAndWait(client, () => client.writeContract({ abi: wethAbi, address: weth, functionName: 'approve', args: [openOracle, MAX_UINT256] }))
	}

	const reportParameters = (reporter: Address, overrides: { readonly currentAmount1?: bigint; readonly currentAmount2?: bigint; readonly escalationHalt?: bigint } = {}) => ({
		callbackContract: ETH,
		callbackGasLimit: 0,
		currentAmount1: overrides.currentAmount1 ?? 20n,
		currentAmount2: overrides.currentAmount2 ?? 20n,
		currentReporter: reporter,
		disputeDelay: 0,
		escalationHalt: overrides.escalationHalt ?? 0n,
		feePercentage: 0,
		flags: 0,
		lastReportOppoTime: 0,
		multiplier: 120,
		numReports: 0,
		protocolFee: 0,
		protocolFeeRecipient: ETH,
		reportTimestamp: 0,
		settlementTime: 100,
		settlementTimestamp: 0,
		settlerReward: 0n,
		token1: ETH,
		token2: weth,
	})

	const submitReport = async (client: WriteClient, params: ReturnType<typeof reportParameters>, tryInternalBalance1: boolean, value = 0n) =>
		await writeContractAndWait(client, () => client.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'report', args: [params, tryInternalBalance1, false, NO_TIMING], value }))

	beforeEach(async () => {
		mockWindow = getAnvilWindowEthereum()
		await setupTestAccounts(mockWindow)
		owner = clientFor(0)
		spender = clientFor(1)
		recipient = clientFor(2)
		openOracle = await deployContract(owner, encodeDeployData({ abi: oracleAbi, bytecode: `0x${statoblast_openOracle_OpenOracle_OpenOracle.evm.bytecode.object}` }))
		weth = await deployContract(owner, encodeDeployData({ abi: wethAbi, bytecode: `0x${statoblast_WETH9_WETH9.evm.bytecode.object}` }))
	})

	test('dust seeds the one-unit sentinel for both tokens and leaves existing balances unchanged', async () => {
		await depositEth(owner, 5n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'dust', args: [ETH, weth] }))

		assert.strictEqual(await held(owner.account.address, weth), 1n, 'dust must seed the empty token slot with the sentinel')
		assert.strictEqual(await held(owner.account.address, ETH), 6n, 'dust must not change a seeded balance')
		assert.strictEqual(await owner.getBalance({ address: openOracle }), 5n, 'dust must not move funds')
	})

	test('internalTransferFrom spends a finite internal allowance and leaves an infinite allowance intact', async () => {
		const from = owner.account.address
		const to = recipient.account.address
		const transferFrom = async (amount: bigint) => await writeContractAndWait(spender, () => spender.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'internalTransferFrom', args: [from, to, ETH, amount] }))

		await depositEth(owner, 10n)
		await approveInternal(owner, spender.account.address, ETH, 4n)
		await transferFrom(3n)
		assert.strictEqual(await held(from, ETH), 8n, 'delegated transfer must debit the owner')
		assert.strictEqual(await held(to, ETH), 4n, 'delegated transfer must credit the recipient on top of the sentinel')
		assert.strictEqual(await internalAllowance(from, spender.account.address, ETH), 1n, 'finite allowance must be decremented')
		await assertCustomError(() => transferFrom(2n), 'InsufficientInternalAllowance')

		await approveInternal(owner, spender.account.address, ETH, 0n)
		await approveInternal(owner, spender.account.address, ETH, MAX_UINT256)
		await transferFrom(7n)
		assert.strictEqual(await held(from, ETH), 1n, 'delegated transfer may drain the owner down to the sentinel')
		assert.strictEqual(await held(to, ETH), 11n, 'second delegated transfer must credit the recipient')
		assert.strictEqual(await internalAllowance(from, spender.account.address, ETH), MAX_UINT256, 'infinite allowance must not be decremented')
		await assertCustomError(() => transferFrom(1n), 'InsufficientInternalBalance')
		assert.strictEqual(await owner.getBalance({ address: openOracle }), 10n, 'internal transfers must not move ETH collateral')
	})

	test('depositFromPermit2 credits the beneficiary only when Permit2 accepts the witness transfer', async () => {
		const permit = { permitted: { token: weth, amount: 6n }, nonce: 0n, deadline: MAX_UINT256 }
		const intent = `0x${'11'.repeat(32)}` satisfies Hex
		const depositFromPermit2 = async () => await writeContractAndWait(spender, () => spender.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'depositFromPermit2', args: [6n, recipient.account.address, owner.account.address, intent, permit, '0x'] }))

		await mockWindow.addStateOverrides({ [PERMIT2]: { code: REVERT_BYTECODE } })
		await assert.rejects(depositFromPermit2(), /revert/i)
		assert.strictEqual(await held(recipient.account.address, weth), 0n, 'a rejected Permit2 transfer must not credit the beneficiary')

		await mockWindow.addStateOverrides({ [PERMIT2]: { code: STOP_BYTECODE } })
		await depositFromPermit2()
		assert.strictEqual(await held(recipient.account.address, weth), 7n, 'an accepted Permit2 transfer must credit the beneficiary on top of the sentinel')
		assert.strictEqual(await held(spender.account.address, weth), 0n, 'the relayer must not be credited')
		assert.strictEqual(await held(owner.account.address, weth), 0n, 'the permit signer must not be credited')
	})

	test('pushOrCredit pushes ERC20 tokens externally and credits the recipient internally when the push fails', async () => {
		await fundWeth(owner, 10n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'deposit', args: [weth, 10n, owner.account.address] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'pushOrCredit', args: [weth, recipient.account.address, 4n, 100_000] }))
		assert.strictEqual(await wethBalanceAttoEth(recipient.account.address), 4n, 'a successful push must deliver the tokens externally')
		assert.strictEqual(await held(recipient.account.address, weth), 0n, 'a successful push must not credit the recipient internally')
		assert.strictEqual(await held(owner.account.address, weth), 7n, 'a push must debit the caller')
		assert.strictEqual(await wethBalanceAttoEth(openOracle), 6n, 'a successful push must release the oracle collateral')

		const falseToken = await deployContract(owner, encodeDeployData({ abi: test_statoblast_FalseReturningERC20_FalseReturningERC20.abi, bytecode: `0x${test_statoblast_FalseReturningERC20_FalseReturningERC20.evm.bytecode.object}` }))
		await mockWindow.addStateOverrides({ [PERMIT2]: { code: STOP_BYTECODE } })
		const permit = { permitted: { token: falseToken, amount: 5n }, nonce: 0n, deadline: MAX_UINT256 }
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'depositFromPermit2', args: [5n, owner.account.address, owner.account.address, `0x${'00'.repeat(32)}`, permit, '0x'] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'pushOrCredit', args: [falseToken, recipient.account.address, 2n] }))
		assert.strictEqual(await held(recipient.account.address, falseToken), 3n, 'a false-returning push must fall back to an internal credit')
		assert.strictEqual(await held(owner.account.address, falseToken), 4n, 'a failed push must still debit the caller')

		const creditViaPermit2 = async (token: Address, amount: bigint) =>
			await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'depositFromPermit2', args: [amount, owner.account.address, owner.account.address, `0x${'00'.repeat(32)}`, { permitted: { token, amount }, nonce: 0n, deadline: MAX_UINT256 }, '0x'] }))
		await creditViaPermit2(weth, 10n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'pushOrCredit', args: [weth, recipient.account.address, 12n] }))
		assert.strictEqual(await held(recipient.account.address, weth), 13n, 'a reverting push must fall back to an internal credit')
		assert.strictEqual(await wethBalanceAttoEth(openOracle), 6n, 'a reverting push must not move the oracle collateral')

		const emptyReturnToken = getAddress('0x00000000000000000000000000000000000e3f7e')
		await mockWindow.addStateOverrides({ [emptyReturnToken]: { code: STOP_BYTECODE } })
		await creditViaPermit2(emptyReturnToken, 5n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'pushOrCredit', args: [emptyReturnToken, recipient.account.address, 2n] }))
		assert.strictEqual(await held(recipient.account.address, emptyReturnToken), 0n, 'an empty-return push from a contract token counts as delivered')
		assert.strictEqual(await held(owner.account.address, emptyReturnToken), 4n, 'an empty-return push must debit the caller')
	})

	test('delegated report funding draws the owner internal balance through the internal allowance', async () => {
		const reporter = owner.account.address
		await depositEth(owner, 100n)
		await fundWeth(owner, 100n)
		await fundWeth(spender, 100n)

		await approveInternal(owner, spender.account.address, ETH, 30n)
		await assertCustomError(() => submitReport(spender, reportParameters(reporter, { currentAmount1: 40n }), true), 'InsufficientInternalBalance')
		assert.strictEqual(await held(reporter, ETH), 101n, 'a rejected delegated report must not debit the owner')

		await submitReport(spender, reportParameters(reporter), true)
		assert.strictEqual(await held(reporter, ETH), 81n, 'delegated report must fund token1 from the owner internal balance')
		assert.strictEqual(await internalAllowance(reporter, spender.account.address, ETH), 10n, 'delegated report must spend the finite internal allowance')
		assert.strictEqual(await wethBalanceAttoEth(openOracle), 20n, 'token2 must be pulled externally from the caller')

		const unlimitedSpender = recipient
		await fundWeth(unlimitedSpender, 100n)
		await approveInternal(owner, unlimitedSpender.account.address, ETH, MAX_UINT256)
		await submitReport(unlimitedSpender, reportParameters(reporter), true)
		assert.strictEqual(await held(reporter, ETH), 61n, 'an unlimited delegate must still debit the owner internal balance')
		assert.strictEqual(await internalAllowance(reporter, unlimitedSpender.account.address, ETH), MAX_UINT256, 'an infinite internal allowance must not be decremented')

		await submitReport(owner, reportParameters(reporter, { currentAmount1: 70n }), true, 10n)
		assert.strictEqual(await held(reporter, ETH), 1n, 'self-funded report must use the available internal balance before msg.value')
		assert.strictEqual(await owner.getBalance({ address: openOracle }), 110n, 'only the external shortfall may be paid with msg.value')
	})

	test('dispute clamps the standard escalation amount to escalationHalt', async () => {
		const params = reportParameters(owner.account.address, { currentAmount1: 1_000n, currentAmount2: 1_000n, escalationHalt: 1_100n })
		await fundWeth(owner, 1_000n)
		await fundWeth(spender, 1_000n)
		const reportId = await owner.readContract({ abi: oracleAbi, address: openOracle, functionName: 'nextReportId', args: [] })
		const receipt = await owner.waitForTransactionReceipt({ hash: await submitReport(owner, params, false, 1_000n) })
		const reportBlock = await owner.getBlock({ blockNumber: receipt.blockNumber })
		const game = { ...params, reportTimestamp: Number(receipt.blockNumber), lastReportOppoTime: Number(reportBlock.timestamp) }
		const helper = { reportId, creator: owner.account.address, blockTimestamp: reportBlock.timestamp, blockNumber: receipt.blockNumber }
		const dispute = async (newAmount1: bigint) => await writeContractAndWait(spender, () => spender.writeContract({ abi: oracleAbi, address: openOracle, functionName: 'dispute', args: [reportId, newAmount1, 1_100n, spender.account.address, false, false, game, helper, NO_TIMING], value: newAmount1 + 1_000n }))

		await assertCustomError(() => dispute(1_200n), 'InvalidAmount1')
		await dispute(1_100n)
		assert.strictEqual(await held(owner.account.address, ETH), 2_001n, 'the previous reporter must receive twice the replaced token1 amount')
		assert.strictEqual(await wethBalanceAttoEth(openOracle), 1_100n, 'the disputer must contribute only the token2 increase')
		assert.strictEqual(await owner.getBalance({ address: openOracle }), 3_100n, 'the oracle must hold the clamped dispute and returned token1 amounts')
	})
})
