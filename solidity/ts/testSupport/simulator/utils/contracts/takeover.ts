import { buildSecurityPoolCapitalTakeOverWithBoundsRequest } from '@zoltar/statoblast-shared/statoblast/securityPoolCapital'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact, statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact } from '../../../../types/contractArtifact'
import type { WriteClient } from '../clients'

/** Snapshot quote identity for tests of takeover mechanics; consent-limit tests supply explicit bounds. */
export async function takeoverRequest(client: WriteClient, capitalLedger: Address, positionId: bigint, commitment: bigint, minimumTakeoverReward: bigint, maximumOwnRep: bigint) {
	const capital = { abi: capitalArtifact.abi, address: capitalLedger }
	const [owner, epoch, index] = await Promise.all([client.readContract({ ...capital, functionName: 'ownerAccount', args: [client.account.address] }), client.readContract({ ...capital, functionName: 'acceptedPriceEpoch' }), client.readContract({ ...capital, functionName: 'commitmentIndex' })])
	const source = await client.readContract({ abi: indexArtifact.abi, address: index, functionName: 'accountOf', args: [positionId] })
	return buildSecurityPoolCapitalTakeOverWithBoundsRequest({
		owner: client.account.address,
		capitalLedger,
		positionId,
		commitment,
		minimumTakeoverReward,
		maximumOwnRep,
		bounds: {
			maximumOwnerPrincipal: (1n << 256n) - 1n,
			maximumOwnerCommitment: (1n << 256n) - 1n,
			expectedTargetHealthFactorBps: owner.targetHealthFactorBps || 10_000n,
			expectedAcceptedPriceEpoch: epoch,
			expectedSourceBatch: source.batch,
		},
	})
}
