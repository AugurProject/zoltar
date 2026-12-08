import { describe, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { statoblast_EscalationGame_EscalationGame as gameArtifact, statoblast_QuestionForker_QuestionForker as forkerArtifact, statoblast_QuestionLedger_QuestionLedger as ledgerArtifact } from '../../types/contractArtifact'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion } from '../../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { approveToken } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { assertEveryDepositPathRejects } from './forkedDepositGuards'
import { useSecurityPoolFixture } from './securityPoolFixture'

const ATTO_REP_PER_REP = 10n ** 18n

// Fork continuations read carried deposits from ancestor games, so an ancestor's deposit list must be
// complete once its universe forks. This pins that no deposit path reaches a game in a forked universe.
describe('Escalation deposits in a forked universe', () => {
	// A fork continuation in a non-genesis universe is covered in delayedForkCarry.test.ts.
	const fixture = useSecurityPoolFixture()

	test('every deposit path rejects a live game once its universe forks', async () => {
		const { client, mockWindow, questionData, outcomes, genesisUniverse, questionId } = fixture.base
		const depositor = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const ledger = fixture.poolFor(questionId).questionLedger
		const repToken = getRepTokenAddress(genesisUniverse)
		await mockWindow.setTime(questionData.endTime + 10_000n)
		await approveToken(client, repToken, ledger)
		await writeContractAndWait(client, () => client.writeContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'depositWalletRepToEscalationGame', args: [QuestionOutcome.Yes, 100n * ATTO_REP_PER_REP] }))
		const game: Address = await client.readContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'escalationGame' })
		await approveToken(depositor, repToken, ledger)
		await approveToken(depositor, repToken, game)
		// The game is live and open: the same deposit succeeds before the fork.
		await client.readContract({ abi: gameArtifact.abi, address: game, functionName: 'previewDepositOnOutcome', args: [QuestionOutcome.No, 10n * ATTO_REP_PER_REP] })

		const unrelated = { ...questionData, title: 'forked universe deposit guard' }
		await createQuestion(depositor, unrelated, outcomes)
		await approveToken(depositor, repToken, getZoltarAddress())
		await forkUniverse(depositor, genesisUniverse, getQuestionId(unrelated, outcomes))

		// The game's own fork guard rejects first while the ledger is still operational, then the ledger's state once it enters fork mode.
		await assertEveryDepositPathRejects(depositor, ledger, game, { ledger: 'Forked', game: 'Forked' })
		const forker = getInfraContractAddresses().questionForker
		await writeContractAndWait(client, () => client.writeContract({ abi: forkerArtifact.abi, address: forker, functionName: 'initiateQuestionLedgerFork', args: [ledger] }))
		await assertEveryDepositPathRejects(depositor, ledger, game, { ledger: 'Forked', game: 'Pool inactive' })
	})
})
