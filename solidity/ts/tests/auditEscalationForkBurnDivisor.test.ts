import { overrideGenesisTheoreticalSupply } from '../testSupport/simulator/utils/utilities'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import { deployContract } from '../testSupport/deployContract'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { QuestionOutcome } from '../testSupport/simulator/types/types'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import assert from '../testSupport/simulator/utils/assert'
import { addressString } from '../testSupport/simulator/utils/bigint'
import { createWriteClient, type WriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { GENESIS_REPUTATION_TOKEN, TEST_ADDRESSES, MAX_UINT256 } from '../testSupport/simulator/utils/constants'
import { drainEscalationGameRepForTest } from '../testSupport/simulator/utils/contracts/escalationGame'
import { ensureZoltarDeployed, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { getERC20Balance, setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import {
	test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as proofTestPoolArtifact,
	ReputationToken_ReputationToken,
	statoblast_EscalationGame_EscalationGame,
	statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate,
	statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier,
	Zoltar_Zoltar,
} from '../types/contractArtifact'

const ESCALATION_TIME_LENGTH = 4_233_600n
const FORK_THRESHOLD = 20n * 10n ** 18n
const NON_DECISION_THRESHOLD = FORK_THRESHOLD / 2n
const START_BOND = 1n * 10n ** 18n

describe('Audit regression: escalation fork burn divisor solvency', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient
	let depositDelegate: Address
	const repTokenAddress = addressString(GENESIS_REPUTATION_TOKEN)
	type StartFromForkArgs = readonly [startBondAttoRep: bigint, nonDecisionThresholdAttoRep: bigint, elapsedAtFork: bigint, fixedQuestionOutcome: QuestionOutcome, winnerHaircutPaidByFork: boolean, forkCarryInitialBackingAttoRep: bigint]

	const deployGameWithQuestionLedger = async (zoltar: Address, proofVerifier: Address) => {
		const questionLedger = await deployContract(
			client,
			encodeDeployData({
				abi: proofTestPoolArtifact.abi,
				bytecode: `0x${proofTestPoolArtifact.evm.bytecode.object}`,
				args: [zoltar, 0n],
			}),
		)
		const escalationGame = await deployContract(
			client,
			encodeDeployData({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				bytecode: `0x${statoblast_EscalationGame_EscalationGame.evm.bytecode.object}`,
				args: [questionLedger, repTokenAddress, proofVerifier, depositDelegate],
			}),
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: proofTestPoolArtifact.abi,
				address: questionLedger,
				functionName: 'setEscalationGame',
				args: [escalationGame],
			}),
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: ReputationToken_ReputationToken.abi,
				address: repTokenAddress,
				functionName: 'approve',
				args: [questionLedger, MAX_UINT256],
			}),
		)
		return { escalationGame, questionLedger }
	}

	const deployStartedForkContinuation = async (zoltar: Address, proofVerifier: Address, startFromForkArgs: StartFromForkArgs) => {
		const deployment = await deployGameWithQuestionLedger(zoltar, proofVerifier)
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: deployment.escalationGame, functionName: 'startFromFork', args: startFromForkArgs }))
		return deployment
	}

	/** An ordinary source game holding `deposits` (all by the test client), from which a continuation carries. */
	const deploySourceGame = async (proofVerifier: Address, deposits: readonly (readonly [QuestionOutcome, bigint])[]) => {
		const { escalationGame, questionLedger } = await deployGameWithQuestionLedger(getZoltarAddress(), proofVerifier)
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'start', args: [START_BOND, NON_DECISION_THRESHOLD] }))
		for (const [outcome, amount] of deposits) await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'depositOnOutcome', args: [client.account.address, outcome, amount] }))
		return escalationGame
	}
	const installCarryFromSource = (questionLedger: Address, sourceGame: Address) => writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'initializeForkCarryFromSource', args: [sourceGame] }))
	const installStubCarry = (questionLedger: Address, carryTotals: readonly [bigint, bigint, bigint], resolutionBalances: readonly [bigint, bigint, bigint]) =>
		writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'initializeForkCarryWithResolutionBalances', args: [carryTotals, resolutionBalances] }))
	const claimCarried = (questionLedger: Address, originGame: Address, outcome: QuestionOutcome, depositIndex: bigint) =>
		writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'withdrawCarriedDeposit', args: [originGame, outcome, depositIndex] }))

	// Reporter custody, not the game's own token balance, backs a security pool game.
	const fundReporterBalance = async (questionLedger: Address, amountAttoRep: bigint) => await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'fundReporterBalance', args: [amountAttoRep] }))
	const readBacking = async (escalationGame: Address) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'getDisputeBackingAttoRep' })

	beforeEach(async () => {
		mockWindow = getAnvilWindowEthereum()
		client = createWriteClient(mockWindow, TEST_ADDRESSES[0])
		await setupTestAccounts(mockWindow)
		depositDelegate = await deployContract(client, encodeDeployData({ abi: statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate.abi, bytecode: `0x${statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate.evm.bytecode.object}`, args: [] }))
		await ensureZoltarDeployed(client)
	})

	for (const ownFork of [false, true])
		test(`funds three-outcome carry from the exact escrow remaining after irrevocable surplus (${ownFork ? 'own fork' : 'unrelated fork'})`, async () => {
			const proofVerifier = await deployContract(client, encodeDeployData({ abi: statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi, bytecode: `0x${statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.evm.bytecode.object}` }))
			const lowStake = NON_DECISION_THRESHOLD - START_BOND
			const childBacking = FORK_THRESHOLD - (ownFork ? FORK_THRESHOLD / 5n : 0n)
			const { escalationGame, questionLedger } = await deployStartedForkContinuation(getZoltarAddress(), proofVerifier, [START_BOND, NON_DECISION_THRESHOLD, ESCALATION_TIME_LENGTH, QuestionOutcome.Yes, ownFork, childBacking])
			const sourceGame = await deploySourceGame(proofVerifier, [
				[QuestionOutcome.Invalid, lowStake],
				[QuestionOutcome.Yes, NON_DECISION_THRESHOLD],
				[QuestionOutcome.No, NON_DECISION_THRESHOLD],
			])
			await installCarryFromSource(questionLedger, sourceGame)
			assert.deepStrictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'getOutcomeBalancesAttoRep' }), [lowStake, NON_DECISION_THRESHOLD, NON_DECISION_THRESHOLD])
			await drainEscalationGameRepForTest(mockWindow, escalationGame, client.account.address)
			await fundReporterBalance(questionLedger, childBacking)
			assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'isForkCarryFundingComplete' }), true, 'mutually exclusive reporter claims must use the actual remaining escrow, not sum of all original principal')
			await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'resumeEscalationGameFromFork' }))
			const resumedAt = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'forkResumedAt' })
			await mockWindow.setTime(resumedAt + 3n * 24n * 60n * 60n + 1n)
			const walletBefore = await getERC20Balance(client, repTokenAddress, client.account.address)
			await claimCarried(questionLedger, sourceGame, QuestionOutcome.Yes, 0n)
			assert.strictEqual((await getERC20Balance(client, repTokenAddress, client.account.address)) - walletBefore, NON_DECISION_THRESHOLD + (NON_DECISION_THRESHOLD * 3n) / 5n, 'the full original winning payout must remain funded after the surplus is removed')
			assert.strictEqual(await readBacking(escalationGame), 0n)
		})

	test('requires the full authenticated backing snapshot even for a small nominal source', async () => {
		const proofVerifier = await deployContract(
			client,
			encodeDeployData({
				abi: statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi,
				bytecode: `0x${statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.evm.bytecode.object}`,
			}),
		)
		const sourcePrincipalAtFork = 6n
		const exactMinimumBacking = sourcePrincipalAtFork

		const deployContinuation = async (initialBacking: bigint) => {
			const { escalationGame, questionLedger } = await deployStartedForkContinuation(getZoltarAddress(), proofVerifier, [1n, 10n, 0n, QuestionOutcome.Yes, true, initialBacking])

			await installStubCarry(questionLedger, [0n, sourcePrincipalAtFork, 0n], [0n, sourcePrincipalAtFork, 0n])
			return { escalationGame, questionLedger }
		}

		const { escalationGame: underfundedGame, questionLedger: underfundedPool } = await deployContinuation(exactMinimumBacking)
		await drainEscalationGameRepForTest(mockWindow, underfundedGame, client.account.address)
		await fundReporterBalance(underfundedPool, exactMinimumBacking - 1n)
		assert.strictEqual(
			await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: underfundedGame,
				functionName: 'isForkCarryFundingComplete',
				args: [],
			}),
			false,
			'a one-unit shortfall from the authenticated inventory must block resumption',
		)
		await assert.rejects(
			client.writeContract({
				abi: proofTestPoolArtifact.abi,
				address: underfundedPool,
				functionName: 'resumeEscalationGameFromFork',
				args: [],
			}),
			/Fork carry underfunded/,
		)

		const { escalationGame: exactlyFundedGame, questionLedger: exactlyFundedPool } = await deployContinuation(exactMinimumBacking)
		assert.strictEqual(
			await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: exactlyFundedGame,
				functionName: 'isForkCarryFundingComplete',
				args: [],
			}),
			true,
			'the exact authenticated source inventory must permit resumption',
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: proofTestPoolArtifact.abi,
				address: exactlyFundedPool,
				functionName: 'resumeEscalationGameFromFork',
				args: [],
			}),
		)
		assert.ok(
			(await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: exactlyFundedGame,
				functionName: 'forkResumedAt',
				args: [],
			})) > 0n,
			'exactly funded continuation must resume',
		)
	})

	for (const forkBurnDivisor of [5n, 7n, 100n]) {
		test(`below-threshold inherited ties preserve game thresholds with burn divisor ${forkBurnDivisor}`, async () => {
			const canonicalQuestionData = await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'zoltarQuestionData' })
			const zoltar = await deployContract(client, encodeDeployData({ abi: Zoltar_Zoltar.abi, bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`, args: [canonicalQuestionData, repTokenAddress, 20n, forkBurnDivisor] }))
			await overrideGenesisTheoreticalSupply(mockWindow, client, repTokenAddress, FORK_THRESHOLD * 20n)
			const proofVerifier = await deployContract(client, encodeDeployData({ abi: statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi, bytecode: `0x${statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.evm.bytecode.object}` }))
			const { escalationGame, questionLedger } = await deployStartedForkContinuation(zoltar, proofVerifier, [START_BOND, NON_DECISION_THRESHOLD, ESCALATION_TIME_LENGTH, QuestionOutcome.None, false, FORK_THRESHOLD])
			const inheritedBalance = NON_DECISION_THRESHOLD / (2n * forkBurnDivisor)
			await installStubCarry(questionLedger, [0n, NON_DECISION_THRESHOLD, NON_DECISION_THRESHOLD], [0n, inheritedBalance, inheritedBalance])
			await fundReporterBalance(questionLedger, FORK_THRESHOLD - (await readBacking(escalationGame)))
			assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'canTriggerOwnFork' }), false)
			await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'resumeEscalationGameFromFork' }))
			// A real REP burn lowers the universe threshold without changing this game's
			// inherited threshold. A new report must use the game threshold consistently.
			await writeContractAndWait(client, () => client.writeContract({ abi: ReputationToken_ReputationToken.abi, address: repTokenAddress, functionName: 'approve', args: [zoltar, MAX_UINT256] }))
			await writeContractAndWait(client, () => client.writeContract({ abi: Zoltar_Zoltar.abi, address: zoltar, functionName: 'burnRep', args: [0n, FORK_THRESHOLD * 10n] }))
			const liveThreshold = await client.readContract({ abi: Zoltar_Zoltar.abi, address: zoltar, functionName: 'getForkThresholdAttoRep', args: [0n] })
			assert.strictEqual(liveThreshold, FORK_THRESHOLD / 2n)
			const preview = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'previewDepositOnOutcome', args: [QuestionOutcome.Yes, NON_DECISION_THRESHOLD] })
			await writeContractAndWait(client, () => client.writeContract({ abi: proofTestPoolArtifact.abi, address: questionLedger, functionName: 'depositOnOutcome', args: [client.account.address, QuestionOutcome.Yes, NON_DECISION_THRESHOLD] }))
			assert.strictEqual(preview[1], NON_DECISION_THRESHOLD)
			assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'nonDecisionState' }), 0n, 'a strict winning report must not fabricate a local non-decision')
			assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'canTriggerOwnFork' }), false)
			const endDate = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'getEscalationGameEndDate' })
			if ((await mockWindow.getTime()) <= endDate) await mockWindow.setTime(endDate + 1n)
			assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'getFinalQuestionResolution' }), BigInt(QuestionOutcome.Yes))
		})
	}

	test('rejects unsafe divisors and blocks fork resume until the maximum-reward winner is fully backed', async () => {
		const canonicalQuestionData = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			address: getZoltarAddress(),
			functionName: 'zoltarQuestionData',
			args: [],
		})
		const proofVerifier = await deployContract(
			client,
			encodeDeployData({
				abi: statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi,
				bytecode: `0x${statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.evm.bytecode.object}`,
			}),
		)
		const expectedWinningPayout = NON_DECISION_THRESHOLD + (NON_DECISION_THRESHOLD * 3n) / 5n

		for (const unsafeForkBurnDivisor of [2n, 3n, 4n]) {
			await assert.rejects(
				deployContract(
					client,
					encodeDeployData({
						abi: Zoltar_Zoltar.abi,
						bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
						args: [canonicalQuestionData, repTokenAddress, 20n, unsafeForkBurnDivisor],
					}),
				),
				/Zoltar fork burn divisor must be at least five/,
			)
		}

		const forkBurnDivisor = 5n
		const zoltar = await deployContract(
			client,
			encodeDeployData({
				abi: Zoltar_Zoltar.abi,
				bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
				args: [canonicalQuestionData, repTokenAddress, 20n, forkBurnDivisor],
			}),
		)
		await overrideGenesisTheoreticalSupply(mockWindow, client, repTokenAddress, FORK_THRESHOLD * 20n)
		assert.strictEqual(
			await client.readContract({
				abi: Zoltar_Zoltar.abi,
				address: zoltar,
				functionName: 'getForkThresholdAttoRep',
				args: [0n],
			}),
			FORK_THRESHOLD,
			'the isolated Zoltar deployment must use the intended fork threshold',
		)

		const childBacking = FORK_THRESHOLD - FORK_THRESHOLD / forkBurnDivisor
		const { escalationGame, questionLedger } = await deployStartedForkContinuation(zoltar, proofVerifier, [START_BOND, NON_DECISION_THRESHOLD, ESCALATION_TIME_LENGTH, QuestionOutcome.Yes, true, childBacking])

		const sourceGame = await deploySourceGame(proofVerifier, [
			[QuestionOutcome.Yes, NON_DECISION_THRESHOLD],
			[QuestionOutcome.No, NON_DECISION_THRESHOLD],
		])
		await installCarryFromSource(questionLedger, sourceGame)

		// Carry installation transfers the full parent REP principal. Replacing it
		// with one attoREP less than the exact post-fork backing tests both the view gate and
		// the state-changing resume guard at the solvency boundary.
		await drainEscalationGameRepForTest(mockWindow, escalationGame, client.account.address)
		await fundReporterBalance(questionLedger, childBacking - 1n)
		assert.strictEqual(await readBacking(escalationGame), childBacking - 1n, 'child game must begin one attoREP below the safe post-fork backing')
		assert.strictEqual(
			await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'isForkCarryFundingComplete',
				args: [],
			}),
			false,
			'the funding view must reject a one-attoETH shortfall',
		)
		await assert.rejects(
			client.writeContract({
				abi: proofTestPoolArtifact.abi,
				address: questionLedger,
				functionName: 'resumeEscalationGameFromFork',
				args: [],
			}),
			/Fork carry underfunded/,
		)
		await fundReporterBalance(questionLedger, 1n)
		assert.strictEqual(
			await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'isForkCarryFundingComplete',
				args: [],
			}),
			true,
			'the funding view must accept the exact divisor-five backing',
		)

		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: proofTestPoolArtifact.abi,
				address: questionLedger,
				functionName: 'resumeEscalationGameFromFork',
				args: [],
			}),
		)
		const forkResumedAt = await client.readContract({
			abi: statoblast_EscalationGame_EscalationGame.abi,
			address: escalationGame,
			functionName: 'forkResumedAt',
			args: [],
		})
		await mockWindow.setTime(forkResumedAt + 3n * 24n * 60n * 60n + 1n)
		assert.strictEqual(
			await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'getFinalQuestionResolution',
				args: [],
			}),
			BigInt(QuestionOutcome.Yes),
			'the inherited fixed outcome must be final before settlement',
		)

		const walletRepBeforeClaim = await getERC20Balance(client, repTokenAddress, client.account.address)

		assert.strictEqual(childBacking, expectedWinningPayout, 'divisor 5 must leave exactly enough REP for the maximum-reward winner')
		await claimCarried(questionLedger, sourceGame, QuestionOutcome.Yes, 0n)
		assert.strictEqual((await getERC20Balance(client, repTokenAddress, client.account.address)) - walletRepBeforeClaim, expectedWinningPayout, 'the backed winner must receive the full payout')
		assert.strictEqual(await readBacking(escalationGame), 0n, 'the exactly backed game should settle with no residual REP')
	})
})
