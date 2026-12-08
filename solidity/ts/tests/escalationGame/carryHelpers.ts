import { decodeEventLog, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import assert from '../../testSupport/simulator/utils/assert'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { getEscalationGameOutcomeState, readCarryTotal } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { statoblast_EscalationGame_EscalationGame, test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as proofTestQuestionLedgerArtifact } from '../../types/contractArtifact'
import type { ReplayLog } from '../eventReplay/eventReplayModel'
import { isIgnorableLogDecodeError } from '../logDecodeErrors'

export const ESCALATION_TIME_LENGTH = 4233600n
export const FRESH_FORK_RESPONSE_PERIOD = 3n * 24n * 60n * 60n
export const NON_DECISION_STATE_NONE = 0n
export const NON_DECISION_STATE_LOCAL = 1n
export const NON_DECISION_STATE_INHERITED_THRESHOLD_TIE = 2n

export const requireContractAddress = (value: `0x${string}` | null | undefined, context: string): `0x${string}` => {
	if (value === undefined || value === null) throw new Error(`${context} missing`)
	return value
}

export type LocalAccountingDeposit = {
	vault: Address
	amountAttoRep: bigint
	depositIndex: bigint
	carryActive: boolean
	escrowed: boolean
}

export const createDeterministicRng = (initialSeed: bigint) => {
	let seed = initialSeed
	return () => {
		seed = (seed * 1103515245n + 12345n) % (1n << 31n)
		return Number.parseInt(seed.toString(), 10)
	}
}

export function createEscalationGameCarryHelpers(getClient: () => WriteClient) {
	const assertOutcomeCarryTotalsMatchComponents = async (escalationGameAddress: Address) => {
		for (const outcome of [QuestionOutcome.Invalid, QuestionOutcome.Yes, QuestionOutcome.No]) {
			const state = await getEscalationGameOutcomeState(getClient(), escalationGameAddress, outcome)
			assert.strictEqual(await readCarryTotal(getClient(), escalationGameAddress, outcome), state.inheritedUnresolvedTotalAttoRep + state.localUnresolvedTotalAttoRep, 'outcome carry total should equal inherited plus local unresolved REP')
		}
	}

	// The test question ledger stands in for the source game, exporting exactly these totals.
	const initializeCarryViaTestQuestionLedger = async (testQuestionLedgerAddress: Address, inheritedCarryTotals: readonly [bigint, bigint, bigint]) =>
		await writeContractAndWait(getClient(), () => getClient().writeContract({ abi: proofTestQuestionLedgerArtifact.abi, address: testQuestionLedgerAddress, functionName: 'initializeForkCarry', args: [inheritedCarryTotals] }))

	const initializeCarryWithResolutionBalancesViaTestQuestionLedger = async (testQuestionLedgerAddress: Address, inheritedCarryTotals: readonly [bigint, bigint, bigint], inheritedResolutionBalances: readonly [bigint, bigint, bigint]) =>
		await writeContractAndWait(getClient(), () => getClient().writeContract({ abi: proofTestQuestionLedgerArtifact.abi, address: testQuestionLedgerAddress, functionName: 'initializeForkCarryWithResolutionBalances', args: [inheritedCarryTotals, inheritedResolutionBalances] }))

	// Installs exactly what a real source game exports, so claims can look its deposits up.
	const initializeCarryFromSourceViaTestQuestionLedger = async (testQuestionLedgerAddress: Address, sourceGame: Address) =>
		await writeContractAndWait(getClient(), () => getClient().writeContract({ abi: proofTestQuestionLedgerArtifact.abi, address: testQuestionLedgerAddress, functionName: 'initializeForkCarryFromSource', args: [sourceGame] }))

	const getEscalationReplayLogs = async (transactionHashes: readonly Hex[], gameAddresses: ReadonlySet<string>) => {
		const chainId = BigInt(await getClient().getChainId())
		const replayLogs: ReplayLog[] = []
		for (const transactionHash of transactionHashes) {
			const receipt = await getClient().getTransactionReceipt({ hash: transactionHash })
			for (const log of receipt.logs) {
				if (!gameAddresses.has(log.address.toLowerCase())) continue
				if (log.logIndex === null || log.logIndex === undefined) throw new Error('escalation event log is missing its log index')
				let decoded: ReturnType<typeof decodeEventLog>
				try {
					decoded = decodeEventLog({ abi: statoblast_EscalationGame_EscalationGame.abi, data: log.data, topics: log.topics })
				} catch (error) {
					if (!isIgnorableLogDecodeError(error)) throw error
					continue
				}
				if (typeof decoded.args !== 'object' || decoded.args === null || Array.isArray(decoded.args)) throw new Error('escalation event arguments are not named')
				replayLogs.push({
					chainId,
					blockHash: receipt.blockHash,
					blockNumber: receipt.blockNumber,
					transactionHash: receipt.transactionHash,
					transactionIndex: Number.parseInt(receipt.transactionIndex.toString(), 10),
					logIndex: Number.parseInt(log.logIndex.toString(), 10),
					emitter: log.address,
					eventName: decoded.eventName,
					args: Object.fromEntries(Object.entries(decoded.args)),
				})
			}
		}
		return replayLogs
	}

	return { assertOutcomeCarryTotalsMatchComponents, initializeCarryViaTestQuestionLedger, initializeCarryWithResolutionBalancesViaTestQuestionLedger, initializeCarryFromSourceViaTestQuestionLedger, getEscalationReplayLogs }
}
