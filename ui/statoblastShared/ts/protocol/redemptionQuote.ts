import type { Address } from '@zoltar/core-shared/evm/ethereum'
import type { ReadClient } from '@zoltar/ui-core-shared/wallet/clients.js'
import { readRequiredMulticall } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import { statoblast_questions_QuestionLedger_QuestionLedger } from '../contractArtifact.js'
import { requireBigintValue } from './decoders.js'

export async function loadCompleteSetRedemptionQuote(client: Pick<ReadClient, 'multicall'>, pool: Address, shares: bigint, blockNumber: bigint | undefined) {
	const [, cash] = await readRequiredMulticall(
		client,
		[
			{ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: pool, functionName: 'refreshSecurityPoolFees', args: [] },
			{ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: pool, functionName: 'attoSharesToAttoEth', args: [shares] },
		],
		blockNumber,
	)
	return { cash: requireBigintValue(cash, 'redemption collateral quote') }
}
