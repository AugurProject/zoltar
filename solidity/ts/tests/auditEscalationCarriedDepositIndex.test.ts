import { beforeEach, describe, test } from 'bun:test'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { deployContract } from '../testSupport/deployContract'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { QuestionOutcome } from '../testSupport/simulator/types/types'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import assert from '../testSupport/simulator/utils/assert'
import { addressString } from '../testSupport/simulator/utils/bigint'
import { createWriteClient, type WriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES, MAX_UINT256 } from '../testSupport/simulator/utils/constants'
import { ensureInfraDeployed, getInfraContractAddresses } from '../testSupport/simulator/utils/contracts/deployStatoblast'
import { ensureZoltarDeployed, getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { getERC20Balance, setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { ReputationToken_ReputationToken, statoblast_EscalationGame_EscalationGame, statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier, test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as proofTestPoolArtifact } from '../types/contractArtifact'
import { readCarryTotal } from '../testSupport/simulator/utils/contracts/escalationGame'

const REPORT_BOND = 10n ** 18n
const NON_DECISION_THRESHOLD = 1000n * REPORT_BOND
const FRESH_FORK_RESPONSE_PERIOD = 3n * 24n * 60n * 60n

type Game = { escalationGame: Address; questionLedger: Address }

describe('Audit regression: carried claims name a deposit by its own game and index', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient
	const repToken = getRepTokenAddress(0n)

	beforeEach(async () => {
		mockWindow = getAnvilWindowEthereum()
		client = createWriteClient(mockWindow, TEST_ADDRESSES[0])
		await setupTestAccounts(mockWindow)
		await ensureZoltarDeployed(client)
		await ensureInfraDeployed(client)
	})

	const depositYes = async (questionLedger: Address, depositor: Address, amountAttoRep: bigint) => await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'depositOnOutcome', args: [depositor, QuestionOutcome.Yes, amountAttoRep] }))

	const deployGame = async (): Promise<Game> => {
		const questionLedger = await deployContract(client, encodeDeployData({ abi: proofTestPoolArtifact.abi, bytecode: `0x${proofTestPoolArtifact.evm.bytecode.object}`, args: [getZoltarAddress(), 0n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: ReputationToken_ReputationToken.abi, address: repToken, functionName: 'approve', args: [questionLedger, MAX_UINT256] }))
		const proofVerifier = await deployContract(client, encodeDeployData({ abi: statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi, bytecode: `0x${statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.evm.bytecode.object}` }))
		const escalationGame = await deployContract(
			client,
			encodeDeployData({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				bytecode: `0x${statoblast_EscalationGame_EscalationGame.evm.bytecode.object}`,
				args: [questionLedger, repToken, proofVerifier, getInfraContractAddresses().escalationGameDepositDelegate],
			}),
		)
		await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'setEscalationGame', args: [escalationGame] }))
		return { escalationGame, questionLedger }
	}

	const readYesCarry = async (escalationGame: Address) => await readCarryTotal(client, escalationGame, QuestionOutcome.Yes)

	const deployContinuation = async (source: Address) => {
		const continuation = await deployGame()
		// The inherited backing is the source's reporter escrow, here exactly its Yes carry.
		const inheritedBacking = await readYesCarry(source)
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: continuation.escalationGame, functionName: 'startFromFork', args: [REPORT_BOND, NON_DECISION_THRESHOLD, -FRESH_FORK_RESPONSE_PERIOD, QuestionOutcome.None, false, inheritedBacking] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: continuation.questionLedger, functionName: 'initializeForkCarryFromSource', args: [source] }))
		// Preserve the inherited activation delay, then open local reporting through the real resume gate.
		await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: continuation.questionLedger, functionName: 'resumeEscalationGameFromFork', args: [] }))
		return continuation
	}

	const finalizeContinuation = async ({ escalationGame }: Game) => {
		const forkResumedAt = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'forkResumedAt' })
		const endDate = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'getEscalationGameEndDate' })
		await mockWindow.setTime((endDate > forkResumedAt + FRESH_FORK_RESPONSE_PERIOD ? endDate : forkResumedAt + FRESH_FORK_RESPONSE_PERIOD) + 1n)
		assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'getFinalQuestionResolution' }), BigInt(QuestionOutcome.Yes))
	}

	const claim = (grandchild: Game, origin: Address, depositIndex: bigint) => client.writeContract({ abi: proofTestPoolArtifact.abi, address: grandchild.questionLedger, functionName: 'withdrawCarriedDeposit', args: [origin, QuestionOutcome.Yes, depositIndex] })

	test('a child-local deposit keeps its own interval in a grandchild claim and never aliases an ancestor index', async () => {
		const childDepositorA = addressString(TEST_ADDRESSES[1])
		const childDepositorB = addressString(TEST_ADDRESSES[2])

		// Root game: one Yes deposit at index 0.
		const root = await deployGame()
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: root.escalationGame, functionName: 'start', args: [REPORT_BOND, NON_DECISION_THRESHOLD] }))
		await depositYes(root.questionLedger, client.account.address, 4n * REPORT_BOND)

		// The child carries root deposit 0 and accepts its own Yes deposits 0 and 1.
		const child = await deployContinuation(root.escalationGame)
		await depositYes(child.questionLedger, childDepositorA, REPORT_BOND)
		await depositYes(child.questionLedger, childDepositorB, 2n * REPORT_BOND)
		assert.strictEqual(await readYesCarry(child.escalationGame), 4n * REPORT_BOND + 3n * REPORT_BOND, 'child carry preserves inherited plus local reporter principal')

		const grandchild = await deployContinuation(child.escalationGame)
		await finalizeContinuation(grandchild)

		// Index 1 exists only in the child; naming the root instead must not read another deposit.
		await assert.rejects(claim(grandchild, root.escalationGame, 1n), /Bad deposit index/)
		const balanceBefore = await getERC20Balance(client, repToken, childDepositorB)
		await writeContractAndWait(client, () => claim(grandchild, child.escalationGame, 1n))
		const payout = (await getERC20Balance(client, repToken, childDepositorB)) - balanceBefore
		assert.strictEqual(payout, 2n * REPORT_BOND, 'the child-local depositor receives its complete original stake')

		// Index 0 names a different deposit in each game; both settle once each.
		await writeContractAndWait(client, () => claim(grandchild, root.escalationGame, 0n))
		await writeContractAndWait(client, () => claim(grandchild, child.escalationGame, 0n))
		await assert.rejects(claim(grandchild, root.escalationGame, 0n), /Deposit settled/)
		assert.strictEqual(await readYesCarry(grandchild.escalationGame), 0n, 'every inherited deposit settled, so no inherited principal may remain')
	})
})
