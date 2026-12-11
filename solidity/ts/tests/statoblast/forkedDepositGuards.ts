import { expect } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_escalation_EscalationGame_EscalationGame as gameArtifact, statoblast_questions_QuestionLedger_QuestionLedger as ledgerArtifact } from '../../types/contractArtifact'
import type { WriteClient } from '../../testSupport/simulator/utils/clients'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'

/**
 * Fork continuations read carried deposits from ancestor games, so an ancestor's deposit list must be complete once
 * its universe forks. Asserts that every deposit path into `game` reverts for the fork, for each outcome, and leaves
 * its balances and escrow unchanged. Wallet deposits enter only through the question ledger, which reverts with
 * `ledgerReason`.
 */
export async function assertEveryDepositPathRejects(depositor: WriteClient, ledger: Address, game: Address, ledgerReason: string) {
	const readDepositState = async () => ({
		balances: await depositor.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getOutcomeBalancesAttoRep' }),
		staked: await depositor.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getDisputeBackingAttoRep' }),
	})
	const before = await readDepositState()
	const amount = 10n * 10n ** 18n
	for (const outcome of [QuestionOutcome.Invalid, QuestionOutcome.Yes, QuestionOutcome.No]) {
		await expect(depositor.readContract({ abi: gameArtifact.abi, address: game, functionName: 'previewDepositOnOutcome', args: [outcome, amount] })).rejects.toThrow('Invalid deposit preview')
		await expect(depositor.writeContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'depositWalletRepToEscalationGame', args: [outcome, amount] })).rejects.toThrow(ledgerReason)
		// The pool-funded record path is the question ledger's alone; a direct caller is refused.
		await expect(depositor.writeContract({ abi: gameArtifact.abi, address: game, functionName: 'recordDepositFromQuestionLedger', args: [depositor.account.address, outcome, amount, amount] })).rejects.toThrow('Only question ledger')
	}
	expect(await readDepositState()).toEqual(before)
}
