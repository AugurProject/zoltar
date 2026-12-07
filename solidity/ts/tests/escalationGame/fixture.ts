import assert from '../../testSupport/simulator/utils/assert'
import { beforeAll, beforeEach } from 'bun:test'
import { decodeEventLog, encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import type { AnvilWindowEthereum } from '../../testSupport/simulator/AnvilWindowEthereum'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES, MAX_UINT256 } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { depositIdOf, getEscrowedRepByVault, getTotalEscrowedRep, readCarryTotal, readIsDepositConsumed, readTimeSinceStartFromAttritionCost } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { ensureZoltarDeployed, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { ensureInfraDeployed, getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import {
	statoblast_EscalationGame_EscalationGame,
	statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier,
	ReputationToken_ReputationToken,
	test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as escalationGameProofTestPoolArtifact,
	test_statoblast_FalseReturningERC20_FalseReturningERC20,
} from '../../types/contractArtifact'
import { isIgnorableLogDecodeError } from '../logDecodeErrors'
import { FRESH_FORK_RESPONSE_PERIOD, requireContractAddress, type LocalAccountingDeposit, createEscalationGameCarryHelpers } from './carryHelpers'

export function useEscalationGameFixture() {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient
	const carryHelpers = createEscalationGameCarryHelpers(() => client)
	const { assertOutcomeCarryTotalsMatchComponents } = carryHelpers
	const reportBond = 1n * 10n ** 18n
	const nonDecisionThresholdAttoRep = 1000n * 10n ** 18n
	const recursiveResolutionTargetCost = (25n * reportBond) / 10n

	const questionLedgerByEscalationGame = new Map<Address, Address>()

	const deployEscalationGameTestQuestionLedger = async () => {
		const deployment = await deployEscalationGameWithProofPool()
		await startEscalation(deployment.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep)
		return deployment
	}

	async function deployEscalationGameWithProofPool(repTokenAddress: Address = getRepTokenAddress(0n)) {
		const testQuestionLedgerAddress = await deployProofTestQuestionLedger()
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: ReputationToken_ReputationToken.abi,
					address: getRepTokenAddress(0n),
					functionName: 'approve',
					args: [testQuestionLedgerAddress, MAX_UINT256],
				}),
		)
		const verifierDeploymentHash = await client.sendTransaction({
			data: encodeDeployData({
				abi: statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.abi,
				bytecode: `0x${statoblast_EscalationGameProofVerifier_EscalationGameProofVerifier.evm.bytecode.object}`,
			}),
		})
		const verifierDeploymentReceipt = await client.waitForTransactionReceipt({ hash: verifierDeploymentHash })
		const proofVerifierAddress = requireContractAddress(verifierDeploymentReceipt.contractAddress, 'proof verifier deployment address')
		const escalationGameDeploymentHash = await client.sendTransaction({
			data: encodeDeployData({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				bytecode: `0x${statoblast_EscalationGame_EscalationGame.evm.bytecode.object}`,
				args: [testQuestionLedgerAddress, repTokenAddress, proofVerifierAddress, getInfraContractAddresses().escalationGameDepositDelegate],
			}),
		})
		const escalationGameDeploymentReceipt = await client.waitForTransactionReceipt({ hash: escalationGameDeploymentHash })
		const escalationGameAddress = requireContractAddress(escalationGameDeploymentReceipt.contractAddress, 'escalation game deployment address')
		questionLedgerByEscalationGame.set(escalationGameAddress, testQuestionLedgerAddress)
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: testQuestionLedgerAddress,
					functionName: 'setEscalationGame',
					args: [escalationGameAddress],
				}),
		)
		return { escalationGameAddress, testQuestionLedgerAddress, proofVerifierAddress }
	}

	async function deployProofTestQuestionLedger() {
		const zoltarAddress = getZoltarAddress()
		const testQuestionLedgerDeploymentHash = await client.sendTransaction({
			data: encodeDeployData({
				abi: escalationGameProofTestPoolArtifact.abi,
				bytecode: `0x${escalationGameProofTestPoolArtifact.evm.bytecode.object}`,
				args: [zoltarAddress, 0n],
			}),
		})
		const testQuestionLedgerDeploymentReceipt = await client.waitForTransactionReceipt({ hash: testQuestionLedgerDeploymentHash })
		return requireContractAddress(testQuestionLedgerDeploymentReceipt.contractAddress, 'proof test question ledger deployment address')
	}

	async function deployFalseReturningToken() {
		const tokenDeploymentHash = await client.sendTransaction({
			data: encodeDeployData({
				abi: test_statoblast_FalseReturningERC20_FalseReturningERC20.abi,
				bytecode: `0x${test_statoblast_FalseReturningERC20_FalseReturningERC20.evm.bytecode.object}`,
			}),
		})
		const tokenDeploymentReceipt = await client.waitForTransactionReceipt({ hash: tokenDeploymentHash })
		return requireContractAddress(tokenDeploymentReceipt.contractAddress, 'false-returning token deployment address')
	}

	const startEscalation = async (escalationGameAddress: Address, startBondAttoRep: bigint, nonDecisionThresholdAttoRep: bigint) =>
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: statoblast_EscalationGame_EscalationGame.abi,
					address: escalationGameAddress,
					functionName: 'start',
					args: [startBondAttoRep, nonDecisionThresholdAttoRep],
				}),
		)

	// `forkCarryInitialBackingAttoRep` is the reporter escrow the canonical factory binds from the parent.
	const startEscalationFromFork = async (escalationGameAddress: Address, startBondAttoRep: bigint, nonDecisionThresholdAttoRep: bigint, elapsedAtFork: bigint, fixedQuestionOutcome = QuestionOutcome.None, forkCarryInitialBackingAttoRep = 0n) =>
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: statoblast_EscalationGame_EscalationGame.abi,
					address: escalationGameAddress,
					functionName: 'startFromFork',
					args: [startBondAttoRep, nonDecisionThresholdAttoRep, elapsedAtFork, fixedQuestionOutcome, false, forkCarryInitialBackingAttoRep],
				}),
		)

	const requireQuestionLedger = (escalationGameAddress: Address) => {
		const questionLedgerAddress = questionLedgerByEscalationGame.get(escalationGameAddress)
		if (questionLedgerAddress === undefined) throw new Error('Missing escalation game question ledger')
		return questionLedgerAddress
	}

	const resumeEscalationFromFork = async (escalationGameAddress: Address) => {
		const questionLedgerAddress = requireQuestionLedger(escalationGameAddress)
		return await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: questionLedgerAddress,
					functionName: 'resumeEscalationGameFromFork',
					args: [],
				}),
		)
	}

	const deployForkContinuationEscalationGame = async (elapsedAtFork = 0n, forkCarryInitialBackingAttoRep = 0n) => {
		const deployment = await deployEscalationGameWithProofPool()
		await startEscalationFromFork(deployment.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, elapsedAtFork, QuestionOutcome.None, forkCarryInitialBackingAttoRep)
		return deployment
	}

	// Credits the game's reporter custody, the only REP balance a security pool game counts.
	const fundEscalationGame = async (escalationGameAddress: Address, amountAttoRep: bigint) =>
		await writeContractAndWait(client, async () =>
			client.writeContract({
				abi: escalationGameProofTestPoolArtifact.abi,
				address: requireQuestionLedger(escalationGameAddress),
				functionName: 'fundReporterBalance',
				args: [amountAttoRep],
			}),
		)

	const advanceForkContinuationPastStart = async (escalationGameAddress: Address, targetAttritionCost = reportBond + 1n) => {
		const resumedAt = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGameAddress, functionName: 'forkResumedAt' })
		if (resumedAt === 0n) await resumeEscalationFromFork(escalationGameAddress)
		const forkResumedAt = await client.readContract({
			abi: statoblast_EscalationGame_EscalationGame.abi,
			address: escalationGameAddress,
			functionName: 'forkResumedAt',
			args: [],
		})
		const elapsedAtTargetCost = await readTimeSinceStartFromAttritionCost(client, escalationGameAddress, targetAttritionCost)
		const elapsedAtFork = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGameAddress, functionName: 'forkElapsedAtStart' })
		const remainingCurveTime = elapsedAtTargetCost - elapsedAtFork
		const elapsedAfterResume = remainingCurveTime > FRESH_FORK_RESPONSE_PERIOD ? remainingCurveTime : FRESH_FORK_RESPONSE_PERIOD
		await mockWindow.setTime(forkResumedAt + elapsedAfterResume + 1n)
	}

	const depositOnOutcomeViaProofTestQuestionLedger = async (testQuestionLedgerAddress: Address, depositor: Address, outcome: QuestionOutcome, amountAttoRep: bigint) =>
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: testQuestionLedgerAddress,
					functionName: 'depositOnOutcome',
					args: [depositor, outcome, amountAttoRep],
				}),
		)

	const assertEscrowAccounting = async (escalationGameAddress: Address, expectedTotalEscrowedAttoRep: bigint) => {
		assert.strictEqual(await getTotalEscrowedRep(client, escalationGameAddress), expectedTotalEscrowedAttoRep, 'total escrowed REP should match scenario accounting')
	}

	const assertLocalYesAccountingModel = async (escalationGameAddress: Address, vaults: readonly Address[], deposits: readonly LocalAccountingDeposit[]) => {
		const activeCarryDeposits = deposits.filter(deposit => deposit.carryActive)
		const escrowedDeposits = deposits.filter(deposit => deposit.escrowed)
		const activeCarryTotal = activeCarryDeposits.reduce((total, deposit) => total + deposit.amountAttoRep, 0n)
		await assertEscrowAccounting(
			escalationGameAddress,
			escrowedDeposits.reduce((total, deposit) => total + deposit.amountAttoRep, 0n),
		)
		await assertOutcomeCarryTotalsMatchComponents(escalationGameAddress)
		assert.strictEqual(await readCarryTotal(client, escalationGameAddress, QuestionOutcome.Yes), activeCarryTotal, 'active local Yes commitments should match carry total')

		for (const vault of vaults) {
			const expectedVaultTotal = escrowedDeposits.filter(deposit => deposit.vault === vault).reduce((total, deposit) => total + deposit.amountAttoRep, 0n)
			assert.strictEqual(await getEscrowedRepByVault(client, escalationGameAddress, vault), expectedVaultTotal, 'vault escrow should match active local deposits')
		}

		// Every active deposit is still unconsumed and readable from the game's own deposit list.
		for (const deposit of deposits) {
			const stored = await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: escalationGameAddress, functionName: 'getDeposit', args: [QuestionOutcome.Yes, deposit.depositIndex] })
			assert.strictEqual(stored.depositor, deposit.vault, 'stored deposit should keep its depositor')
			assert.strictEqual(stored.amountAttoRep, deposit.amountAttoRep, 'stored deposit should keep its accepted amount')
			if (deposit.carryActive) assert.strictEqual(await readIsDepositConsumed(client, escalationGameAddress, depositIdOf(escalationGameAddress, QuestionOutcome.Yes, deposit.depositIndex)), false, 'active deposit should be unconsumed')
		}
	}

	// Claims `originGame`'s deposit `depositIndex` on `outcome`, carried into the ledger's continuation game.
	const withdrawCarriedDepositViaTestQuestionLedger = async (testQuestionLedgerAddress: Address, originGame: Address, outcome: QuestionOutcome, depositIndex: bigint) =>
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: testQuestionLedgerAddress,
					functionName: 'withdrawCarriedDeposit',
					args: [originGame, outcome, depositIndex],
				}),
		)

	// Settles one local deposit through the question ledger's `withdrawDeposit(depositIndex, outcome)` path.
	const withdrawLocalDepositViaTestQuestionLedger = async (testQuestionLedgerAddress: Address, depositIndex: bigint, outcome: QuestionOutcome) =>
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: testQuestionLedgerAddress,
					functionName: 'withdrawLocalDeposit',
					args: [depositIndex, outcome],
				}),
		)

	const depositOnOutcomeViaTestQuestionLedger = async (testQuestionLedgerAddress: Address, depositor: Address, outcome: QuestionOutcome, amountAttoRep: bigint) =>
		await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: testQuestionLedgerAddress,
					functionName: 'depositOnOutcome',
					args: [depositor, outcome, amountAttoRep],
				}),
		)

	const claimWinningDepositAndReadClaimLog = async (testQuestionLedgerAddress: Address, depositIndex: bigint, outcome: QuestionOutcome) => {
		const claimHash = await writeContractAndWait(
			client,
			async () =>
				await client.writeContract({
					abi: escalationGameProofTestPoolArtifact.abi,
					address: testQuestionLedgerAddress,
					functionName: 'withdrawLocalDeposit',
					args: [depositIndex, outcome],
				}),
		)
		const receipt = await client.waitForTransactionReceipt({ hash: claimHash })
		const claimLog = receipt.logs
			.map(log => {
				try {
					return decodeEventLog({
						abi: statoblast_EscalationGame_EscalationGame.abi,
						data: log.data,
						topics: log.topics,
					})
				} catch (error) {
					if (!isIgnorableLogDecodeError(error)) throw error
					return undefined
				}
			})
			.find(log => log?.eventName === 'ClaimDeposit')
		if (claimLog === undefined) throw new Error('ClaimDeposit log missing')
		return claimLog
	}

	beforeAll(async () => {
		mockWindow = getAnvilWindowEthereum()
		client = createWriteClient(mockWindow, TEST_ADDRESSES[0])
		await setupTestAccounts(mockWindow)
		await ensureZoltarDeployed(client)
		await ensureInfraDeployed(client)
		await setBaselineSnapshot()
	})

	beforeEach(() => {
		mockWindow = getAnvilWindowEthereum()
		client = createWriteClient(mockWindow, TEST_ADDRESSES[0])
	})

	return {
		get mockWindow() {
			return mockWindow
		},
		get client() {
			return client
		},
		reportBond,
		nonDecisionThresholdAttoRep,
		recursiveResolutionTargetCost,
		deployEscalationGameTestQuestionLedger,
		deployEscalationGameWithProofPool,
		deployProofTestQuestionLedger,
		deployFalseReturningToken,
		startEscalation,
		startEscalationFromFork,
		resumeEscalationFromFork,
		deployForkContinuationEscalationGame,
		fundEscalationGame,
		advanceForkContinuationPastStart,
		depositOnOutcomeViaProofTestQuestionLedger,
		assertEscrowAccounting,
		assertLocalYesAccountingModel,
		withdrawCarriedDepositViaTestQuestionLedger,
		withdrawLocalDepositViaTestQuestionLedger,
		depositOnOutcomeViaTestQuestionLedger,
		claimWinningDepositAndReadClaimLog,
		...carryHelpers,
	}
}
