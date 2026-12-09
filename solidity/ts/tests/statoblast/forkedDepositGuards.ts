import { expect } from 'bun:test'
import { parseAbi, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_EscalationGame_EscalationGame as gameArtifact, statoblast_QuestionLedger_QuestionLedger as ledgerArtifact } from '../../types/contractArtifact'
import type { WriteClient } from '../../testSupport/simulator/utils/clients'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'

// Signed deposit entry points reach the game only through its fallback, so they are absent from its ABI.
const signedDepositAbi = parseAbi([
	'function depositRepOnOutcomeWithPermit(uint8 outcome, uint256 maximumDepositAttoRep, uint256 deadline, uint8 v, bytes32 r, bytes32 s)',
	'function depositRepOnOutcomeWithAuthorization(address owner, uint8 outcome, uint256 maximumDepositAttoRep, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s)',
])
const zeroWord = `0x${'0'.repeat(64)}` as const

/** The revert each deposit path must give: the ledger's wallet path, and the game's own direct and signed paths. */
export type ForkedDepositReasons = { ledger: string; game: string }

/**
 * Fork continuations read carried deposits from ancestor games, so an ancestor's deposit list must be complete once
 * its universe forks. Asserts that every deposit path into `game` reverts for the fork, for each outcome, and leaves
 * its balances and escrow unchanged.
 */
export async function assertEveryDepositPathRejects(depositor: WriteClient, ledger: Address, game: Address, reasons: ForkedDepositReasons) {
	const readDepositState = async () => ({
		balances: await depositor.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getOutcomeBalancesAttoRep' }),
		staked: await depositor.readContract({ abi: gameArtifact.abi, address: game, functionName: 'totalDisputeStakedAttoRep' }),
	})
	const before = await readDepositState()
	const amount = 10n * 10n ** 18n
	for (const outcome of [QuestionOutcome.Invalid, QuestionOutcome.Yes, QuestionOutcome.No]) {
		await expect(depositor.readContract({ abi: gameArtifact.abi, address: game, functionName: 'previewDepositOnOutcome', args: [outcome, amount] })).rejects.toThrow('Invalid deposit preview')
		await expect(depositor.writeContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'depositWalletRepToEscalationGame', args: [outcome, amount] })).rejects.toThrow(reasons.ledger)
		await expect(depositor.writeContract({ abi: gameArtifact.abi, address: game, functionName: 'depositRepOnOutcome', args: [outcome, amount] })).rejects.toThrow(reasons.game)
		// The pool-funded record path is the question ledger's alone; a direct caller is refused.
		await expect(depositor.writeContract({ abi: gameArtifact.abi, address: game, functionName: 'recordDepositFromQuestionLedger', args: [depositor.account.address, outcome, amount, amount] })).rejects.toThrow('Only question ledger')
		await expect(depositor.writeContract({ abi: signedDepositAbi, address: game, functionName: 'depositRepOnOutcomeWithPermit', args: [outcome, amount, 2n ** 64n, 27, zeroWord, zeroWord] })).rejects.toThrow(reasons.game)
		await expect(depositor.writeContract({ abi: signedDepositAbi, address: game, functionName: 'depositRepOnOutcomeWithAuthorization', args: [depositor.account.address, outcome, amount, 0n, 2n ** 64n, zeroWord, 27, zeroWord, zeroWord] })).rejects.toThrow(reasons.game)
	}
	expect(await readDepositState()).toEqual(before)
}
