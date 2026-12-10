import { decodeEventLog, parseAbi, toEventSelector, type Hash, type Address, getAddress } from '@zoltar/core-shared/evm/ethereum'
import { addressString } from '../../testSupport/simulator/utils/bigint'
import type { ReadClient } from '../../testSupport/simulator/utils/clients'
import { BURN_ADDRESS } from '../../testSupport/simulator/utils/constants'
import { statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact } from '../../types/contractArtifact'

const burnAddress = addressString(BURN_ADDRESS)

const unassignedBurnEvent = parseAbi(['event UnassignedFeesBurned(uint256 ethAmount, uint256 repAmount)'])[0]
if (unassignedBurnEvent === undefined) throw new Error('Burn event ABI missing')
const unassignedBurnSelector = toEventSelector(unassignedBurnEvent).toLowerCase()

const collateralAbi = parseAbi(['function collateralToken() view returns (address)', 'function balanceOf(address owner) view returns (uint256)'])
export async function collateralBalance(client: ReadClient, configuration: Address, account: Address) {
	const token = await client.readContract({ abi: collateralAbi, address: configuration, functionName: 'collateralToken' })
	if (typeof token !== 'string') throw new Error('Collateral token address missing')
	const balance = await client.readContract({ abi: collateralAbi, address: getAddress(token), functionName: 'balanceOf', args: [account] })
	if (typeof balance !== 'bigint') throw new Error('Collateral balance missing')
	return balance
}
export const burnedCollateralBalance = (client: ReadClient, configuration: Address) => collateralBalance(client, configuration, burnAddress)

/** Sum every unassigned-fee burn a transaction reports. */
export const receiptBurns = async (client: ReadClient, hash: Hash) => {
	const receipt = await client.getTransactionReceipt({ hash })
	let unassignedEth = 0n
	for (const log of receipt.logs) {
		if (log.topics[0]?.toLowerCase() !== unassignedBurnSelector) continue
		const decoded = decodeEventLog({ abi: capitalArtifact.abi, data: log.data, topics: log.topics })
		if (decoded.eventName !== 'UnassignedFeesBurned') throw new Error('Unexpected capital burn event')
		unassignedEth += decoded.args.ethAmount
	}
	return { unassignedEth }
}
