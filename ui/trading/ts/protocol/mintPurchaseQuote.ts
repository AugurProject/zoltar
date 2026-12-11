import { readRequiredMulticall } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import { statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as servicesArtifact, statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact } from '@zoltar/ui-statoblast-shared/contractArtifact.js'
import type { PublicClient, Address } from '@zoltar/core-shared/evm/ethereum'
import type { LiveMarket } from './liveMarket.js'

/** Quote after the purchase's own checkpoint so fractional fees use the same state. */
export async function loadMintPurchaseQuote(client: Pick<PublicClient, 'multicall'>, market: Pick<LiveMarket, 'pool' | 'universeId' | 'questionId'>, services: Address, cash: bigint, blockNumber: bigint) {
	const [, value] = await readRequiredMulticall(
		client,
		[
			{ abi: poolArtifact.abi, address: market.pool, functionName: 'refreshSecurityPoolFees', args: [] },
			{ abi: servicesArtifact.abi, address: services, functionName: 'purchaseQuote', args: [market.universeId, market.questionId, cash] },
		],
		blockNumber,
	)
	if (typeof value !== 'bigint') throw new Error('Invalid purchase quote')
	return { fee: value }
}
