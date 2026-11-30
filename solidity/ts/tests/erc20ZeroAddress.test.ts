import { encodeAbiParameters, encodeDeployData, getAddress, keccak256, type Address } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import { deployContract } from '../testSupport/deployContract'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import assert from '../testSupport/simulator/utils/assert'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { MAX_UINT256, TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { ensureDefined } from '../testSupport/simulator/utils/testUtils'
import { setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { trading_test_TradingProtocolMocks_TradingMockWeth } from '../types/contractArtifact'

const abi = trading_test_TradingProtocolMocks_TradingMockWeth.abi
const ZERO_ADDRESS = getAddress('0x0000000000000000000000000000000000000000')
// ERC20 storage layout: slot 0 `_balances`, slot 1 `_allowances`.
const ALLOWANCES_SLOT = 1n

const allowanceSlot = (owner: Address, spender: Address) => {
	const ownerSlot = keccak256(encodeAbiParameters([{ type: 'address' }, { type: 'uint256' }], [owner, ALLOWANCES_SLOT]))
	return keccak256(encodeAbiParameters([{ type: 'address' }, { type: 'bytes32' }], [spender, ownerSlot]))
}

describe('ERC20 zero-address transfer guard', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient
	let spender: WriteClient

	beforeEach(async () => {
		mockWindow = getAnvilWindowEthereum()
		await setupTestAccounts(mockWindow)
		client = createWriteClient(mockWindow, ensureDefined(TEST_ADDRESSES[0], 'missing test account 0'))
		spender = createWriteClient(mockWindow, ensureDefined(TEST_ADDRESSES[1], 'missing test account 1'))
	})

	test('transferFrom rejects the zero address as sender even when an infinite allowance bypasses the approval guard', async () => {
		const token = await deployContract(client, encodeDeployData({ abi, bytecode: `0x${trading_test_TradingProtocolMocks_TradingMockWeth.evm.bytecode.object}` }))
		const transferFromZero = async () => await writeContractAndWait(spender, () => spender.writeContract({ abi, address: token, functionName: 'transferFrom', args: [ZERO_ADDRESS, client.account.address, 0n] }))

		await assert.rejects(transferFromZero(), /ERC20 approval owner must not be the zero address/)

		// No public path can grant an allowance owned by the zero address, so inject one to reach the defensive _transfer guard.
		await mockWindow.addStateOverrides({ [token]: { stateDiff: { [allowanceSlot(ZERO_ADDRESS, spender.account.address)]: MAX_UINT256 } } })
		assert.strictEqual(await client.readContract({ abi, address: token, functionName: 'allowance', args: [ZERO_ADDRESS, spender.account.address] }), MAX_UINT256, 'the injected zero-address allowance must be visible')

		await assert.rejects(transferFromZero(), /ERC20 transfer sender must not be the zero address/)
		assert.strictEqual(await client.readContract({ abi, address: token, functionName: 'balanceOf', args: [client.account.address] }), 0n, 'a rejected transfer must not credit the receiver')
	})
})
