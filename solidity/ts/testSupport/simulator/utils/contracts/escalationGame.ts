import { encodeAbiParameters, encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { boundCloneInitCode } from '../../../boundClones'
import {
	ReputationToken_ReputationToken,
	statoblast_escalation_EscalationGame_EscalationGame,
	statoblast_questions_QuestionLedger_QuestionLedger,
	statoblast_securityPool_SecurityPool_SecurityPool,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator,
	test_statoblast_EscalationGameMathHarness_EscalationGameMathHarness as mathHarnessArtifact,
	test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as poolArtifact,
} from '../../../../types/contractArtifact'
import { deployContract } from '../../../deployContract'
import { type AccountAddress, QuestionOutcome } from '../../types/types'
import type { AnvilWindowEthereum } from '../../AnvilWindowEthereum'
import { createWriteClient, type ReadClient, type WriteClient, writeContractAndWait } from '../clients'
import { CONTRACT_PAGE_SIZE } from './pagination'
import { getRepTokenAddress, getZoltarAddress } from './zoltar'
import { requireAddress, requireArray, requireBigInt } from '../utilities'

function requireContractAddress(value: `0x${string}` | null | undefined, context: string): `0x${string}` {
	if (value === undefined || value === null) throw new Error(`${context} missing`)
	return value
}

function parseQuestionOutcome(value: unknown): QuestionOutcome {
	const outcome = requireBigInt(value, 'Question outcome')
	switch (outcome) {
		case 0n:
			return QuestionOutcome.Invalid
		case 1n:
			return QuestionOutcome.Yes
		case 2n:
			return QuestionOutcome.No
		case 3n:
			return QuestionOutcome.None
		default:
			throw new Error(`Unexpected question outcome: ${String(value)}`)
	}
}

type EscalationDeposit = {
	depositIndex: bigint
	depositor: AccountAddress
	amountAttoRep: bigint
	cumulativeAmountAttoRep: bigint
}

function getTupleField(value: unknown, index: number, key: string, context: string) {
	if (Array.isArray(value)) return value[index]
	if (typeof value !== 'object' || value === null) throw new Error(`${context} must be a tuple`)
	return Reflect.get(value, key)
}

export const getNonDecisionThresholdAttoRep = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'nonDecisionThresholdAttoRep',
			address: escalationGame,
			args: [],
		}),
		'Non-decision threshold',
	)

export const getQuestionResolution = async (client: ReadClient, escalationGame: AccountAddress) =>
	parseQuestionOutcome(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getQuestionResolution',
			address: escalationGame,
			args: [],
		}),
	)

/** The game's REP: what its reporter custody holds, the only escrow figure a game keeps. */
export const getDisputeBacking = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getDisputeBackingAttoRep',
			address: escalationGame,
			args: [],
		}),
		'Total escrowed REP',
	)

export const getEscrowedRepByVault = async (client: ReadClient, escalationGame: AccountAddress, vault: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'disputeStakedRepByVaultAttoRep',
			address: escalationGame,
			args: [vault],
		}),
		'Escrowed REP by vault',
	)

export const getEscalationGameDeposits = async (client: ReadClient, escalationGame: AccountAddress, outcome: QuestionOutcome) => {
	let currentIndex = 0n
	const pages: EscalationDeposit[] = []
	do {
		const returnedDeposits = requireArray(
			await client.readContract({
				abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
				functionName: 'getDeposits',
				address: escalationGame,
				args: [outcome, currentIndex, CONTRACT_PAGE_SIZE],
			}),
			'Escalation game deposit page',
		).map((deposit: unknown, index: number) => ({
			depositIndex: currentIndex + BigInt(index),
			depositor: requireAddress(getTupleField(deposit, 0, 'depositor', 'Escalation deposit'), 'Escalation deposit depositor'),
			amountAttoRep: requireBigInt(getTupleField(deposit, 1, 'amountAttoRep', 'Escalation deposit'), 'Escalation deposit amount'),
			cumulativeAmountAttoRep: requireBigInt(getTupleField(deposit, 2, 'cumulativeAmountAttoRep', 'Escalation deposit'), 'Escalation deposit cumulative amount'),
		}))
		pages.push(...returnedDeposits)
		if (BigInt(returnedDeposits.length) !== CONTRACT_PAGE_SIZE) break
		currentIndex += CONTRACT_PAGE_SIZE
	} while (true)
	return pages
}

export const getEscalationGameOutcomeState = async (client: ReadClient, escalationGame: AccountAddress, outcome: QuestionOutcome) =>
	await client.readContract({
		abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
		functionName: 'getOutcomeState',
		address: escalationGame,
		args: [outcome],
	})

/** Deploys a harness exposing the internal EscalationGameMath library and returns its read target. */
export const deployEscalationGameMath = async (writeClient: WriteClient) => ({
	abi: mathHarnessArtifact.abi,
	address: await deployContract(writeClient, encodeDeployData({ abi: mathHarnessArtifact.abi, bytecode: `0x${mathHarnessArtifact.evm.bytecode.object}` })),
})

/**
 * A game clone bound to `questionLedger` and `repToken`, over a fresh implementation that `writeClient` deploys and
 * therefore owns, so the test can start it directly instead of through the factory.
 */
export async function deployStandaloneEscalationGame(writeClient: WriteClient, questionLedger: Address, repToken: Address) {
	const implementation = await deployContract(writeClient, `0x${statoblast_escalation_EscalationGame_EscalationGame.evm.bytecode.object}`)
	return await deployContract(writeClient, boundCloneInitCode(implementation, encodeAbiParameters([{ type: 'address' }, { type: 'address' }], [questionLedger, repToken])))
}

export const deployEscalationGame = async (writeClient: WriteClient, startBondAttoRep: bigint, nonDecisionThresholdAttoRep: bigint) => {
	const poolHash = await writeClient.sendTransaction({
		data: encodeDeployData({ abi: poolArtifact.abi, bytecode: `0x${poolArtifact.evm.bytecode.object}`, args: [getZoltarAddress(), 0n] }),
	})
	const poolReceipt = await writeClient.waitForTransactionReceipt({ hash: poolHash })
	const pool = requireContractAddress(poolReceipt.contractAddress, 'Escalation test pool deployment address')
	const escalationGameAddress = await deployStandaloneEscalationGame(writeClient, pool, getRepTokenAddress(0n))
	await writeContractAndWait(writeClient, () => writeClient.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'setEscalationGame', args: [escalationGameAddress] }))
	await writeContractAndWait(writeClient, () =>
		writeClient.writeContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'start',
			address: escalationGameAddress,
			args: [startBondAttoRep, nonDecisionThresholdAttoRep],
		}),
	)
	return escalationGameAddress
}

export const getBalances = async (client: ReadClient, escalationGame: AccountAddress) => {
	const [invalidState, yesState, noState] = await Promise.all([
		client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getOutcomeState',
			address: escalationGame,
			args: [0],
		}),
		client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getOutcomeState',
			address: escalationGame,
			args: [1],
		}),
		client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getOutcomeState',
			address: escalationGame,
			args: [2],
		}),
	])
	return { invalid: invalidState.balanceAttoRep, yes: yesState.balanceAttoRep, no: noState.balanceAttoRep }
}

/** Converts security pool time `timestamp` of `escalationGame`'s universe to native time with its fork coordinator's display conversion. */
export const toGameNativeTime = async (client: ReadClient, escalationGame: AccountAddress, timestamp: bigint): Promise<bigint> => {
	const questionLedger = await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, functionName: 'questionLedger', address: escalationGame })
	const [securityPool, universeId] = await Promise.all([
		client.readContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, functionName: 'securityPool', address: questionLedger }),
		client.readContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, functionName: 'universeId', address: questionLedger }),
	])
	const coordinator = await client.readContract({ abi: statoblast_securityPool_SecurityPool_SecurityPool.abi, functionName: 'forkController', address: securityPool })
	return BigInt(await client.readContract({ abi: statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator.abi, functionName: 'nativeTimeForSecurityPoolTime', address: coordinator, args: [universeId, Number(timestamp)] }))
}

/** The curve start of `escalationGame`, in security pool time. */
export const getStartTime = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> => requireBigInt(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, functionName: 'startTime', address: escalationGame, args: [] }), 'Escalation start time')

/** The native time at which `escalationGame`'s curve starts (its activation delay has elapsed). */
export const getActivationTime = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> => await toGameNativeTime(client, escalationGame, await getStartTime(client, escalationGame))

export const depositOnOutcome = async (writeClient: WriteClient, escalationGame: AccountAddress, depositor: AccountAddress, outcome: QuestionOutcome, amount: bigint) => {
	const preview = requireArray(
		await writeClient.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'previewDepositOnOutcome',
			address: escalationGame,
			args: [outcome, amount],
		}),
		'Escalation deposit preview',
	)
	const acceptedAmount = requireBigInt(preview[0], 'Accepted escalation deposit amount')
	const pool = await writeClient.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'questionLedger' })
	await writeContractAndWait(writeClient, () =>
		writeClient.writeContract({
			abi: ReputationToken_ReputationToken.abi,
			functionName: 'approve',
			address: getRepTokenAddress(0n),
			args: [pool, acceptedAmount],
		}),
	)
	await writeContractAndWait(writeClient, () =>
		writeClient.writeContract({
			abi: poolArtifact.abi,
			functionName: 'depositOnOutcome',
			address: pool,
			args: [depositor, outcome, amount],
		}),
	)
}

export const readIterativeAttritionCost = async (client: ReadClient, escalationGame: AccountAddress, timeSinceStart: bigint): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'computeIterativeAttritionCostAttoRep',
			address: escalationGame,
			args: [timeSinceStart],
		}),
		'Iterative attrition cost',
	)

export const readTimeSinceStartFromAttritionCost = async (client: ReadClient, escalationGame: AccountAddress, attritionCost: bigint): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'computeTimeSinceStartFromAttritionCostAttoRep',
			address: escalationGame,
			args: [attritionCost],
		}),
		'Time since start from attrition cost',
	)

export const readBindingCapital = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getBindingCapitalAttoRep',
			address: escalationGame,
			args: [],
		}),
		'Binding capital',
	)

export const readHasReachedNonDecision = async (client: ReadClient, escalationGame: AccountAddress) =>
	await client.readContract({
		abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
		functionName: 'hasReachedNonDecision',
		address: escalationGame,
		args: [],
	})

export const readNonDecisionState = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'nonDecisionState',
			address: escalationGame,
			args: [],
		}),
		'Non-decision state',
	)

export const readCanTriggerOwnFork = async (client: ReadClient, escalationGame: AccountAddress) =>
	await client.readContract({
		abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
		functionName: 'canTriggerOwnFork',
		address: escalationGame,
		args: [],
	})

export const readEscalationGameEndDate = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getEscalationGameEndDate',
			address: escalationGame,
			args: [],
		}),
		'Escalation game end date',
	)

export const readFinalQuestionResolution = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
			functionName: 'getFinalQuestionResolution',
			address: escalationGame,
			args: [],
		}),
		'Final question resolution',
	)

/** The native time at which `escalationGame` reached its non-decision threshold, or zero when it has not. */
export const readNonDecisionTimestamp = async (client: ReadClient, escalationGame: AccountAddress): Promise<bigint> => {
	const nonDecisionTime = requireBigInt(await client.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, functionName: 'nonDecisionTime', address: escalationGame, args: [] }), 'Non-decision time')
	return nonDecisionTime === 0n ? 0n : await toGameNativeTime(client, escalationGame, nonDecisionTime)
}

/** Per-outcome principal a fork continuation of this game would inherit: carried plus local, unconsumed. */
export const readCarryTotal = async (client: ReadClient, escalationGame: AccountAddress, outcome: QuestionOutcome) => {
	const totals = await client.readContract({
		abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
		functionName: 'getCarryTotalsAttoRep',
		address: escalationGame,
		args: [],
	})
	const total = totals[Number(outcome)]
	if (total === undefined) throw new Error(`No carry total for outcome ${outcome.toString()}`)
	return total
}

/** Test-only: empties a game's reporter custody on the proof test question ledger by withdrawing as the game. */
export const drainEscalationGameRepForTest = async (ethereum: AnvilWindowEthereum, escalationGame: AccountAddress, receiver: AccountAddress) => {
	await ethereum.impersonateAccount(escalationGame)
	await ethereum.setBalance(escalationGame, 10n ** 18n)
	const game = createWriteClient(ethereum, BigInt(escalationGame))
	const pool = await game.readContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: escalationGame, functionName: 'questionLedger' })
	const amountAttoRep = await game.readContract({ abi: poolArtifact.abi, address: pool, functionName: 'balanceOfGame', args: [escalationGame] })
	if (amountAttoRep === 0n) return
	await writeContractAndWait(game, () => game.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'transferFromGame', args: [escalationGame, receiver, amountAttoRep] }))
}

/** Whether `escalationGame` consumed `depositId`, one of its own deposits or one it carries. */
export const readIsDepositConsumed = async (client: ReadClient, escalationGame: AccountAddress, depositId: bigint) =>
	await client.readContract({
		abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
		functionName: 'isConsumed',
		address: escalationGame,
		args: [depositId],
	})

/** One id for a deposit in every game that holds or carries it: game address | outcome | index there. */
export const depositIdOf = (game: AccountAddress, outcome: QuestionOutcome | bigint | number, depositIndex: bigint) => (BigInt(game) << 96n) | (BigInt(outcome) << 88n) | depositIndex
