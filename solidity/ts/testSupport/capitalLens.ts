import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as ledgerArtifact, statoblast_securityPool_capital_SecurityPoolCapitalLens_SecurityPoolCapitalLens as lensArtifact } from '../types/contractArtifact'
import type { ReadClient } from './simulator/utils/clients'

export async function readOwnerCollateral(client: Pick<ReadClient, 'readContract'>, ledger: Address, owner: Address) {
	const lens = await client.readContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'lens' })
	return client.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'ownerCollateral', args: [ledger, owner] })
}

export async function readRepairAuctionPositions(client: Pick<ReadClient, 'readContract'>, ledger: Address, bidIds: readonly bigint[]) {
	const lens = await client.readContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'lens' })
	return client.readContract({ abi: lensArtifact.abi, address: lens, functionName: 'repairAuctionPositions', args: [ledger, bidIds] })
}
