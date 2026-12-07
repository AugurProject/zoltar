import type { EcosystemSnapshot, OperationDefinition, OperationEvidence, PoolSnapshot } from '../types.ts'

import { amount, choose, eligible, encodePreflightCall, encodeStep, eventEvidence, eventTopic, mixSeed, planBase } from '../planning.ts'

import { escalationGameAbi, questionLedgerAbi } from '@zoltar/bot-shared/contracts/abi'

import { CLAIM_DEPOSIT_ABI, CLAIM_DEPOSIT_SIGNATURE } from './planning.ts'

function buildResidualSweepPlan(snapshot: EcosystemSnapshot, pool: PoolSnapshot) {
	const signature = pool.escalationForkContinuation ? 'ForkContinuationResidualRepBurned(uint256)' : 'OrdinaryResidualRepBurned(uint256)'
	return planBase({
		definitionId: sweepResidualEscalation.id,
		ecosystem: 'statoblast',
		label: sweepResidualEscalation.label,
		metadata: { balanceBefore: pool.escalationRepBalanceAttoRep, escalationGame: pool.escalationGame, pool: pool.address },
		postconditions: ['Terminal escalation REP beyond reserved winning claims is burned without creating a new pool-owner windfall'],
		priority: 'random',
		risk: 'low',
		snapshot,
		steps: [encodeStep({ abi: escalationGameAbi, evidence: [eventEvidence(pool.escalationGame, signature)], functionName: 'sweepResidualRepToQuestionLedger', id: 'sweep-residual', label: 'Sweep terminal escalation REP', to: pool.escalationGame })],
	})
}

export const sweepResidualEscalation: OperationDefinition = {
	buildPlan(snapshot, options) {
		const pool = choose(
			snapshot.pools.filter(candidate => candidate.escalationResidualSweepExpectedSuccess),
			mixSeed(options.seed, sweepResidualEscalation.id),
		)
		return pool === undefined ? undefined : buildResidualSweepPlan(snapshot, pool)
	},
	classification: 'selectable',
	contract: 'EscalationGame',
	description: 'Selectably sweeps terminal ownerless escalation REP only after the exact mutation succeeds in an anchored simulation.',
	discoveryInputs: ['escalation finality', 'unresolved principal', 'escrow totals', 'REP balance', 'anchored mutation simulation'],
	ecosystem: 'statoblast',
	evaluate: snapshot => eligible(snapshot.pools.some(pool => pool.escalationResidualSweepExpectedSuccess) ? undefined : 'No escalation game has a simulated terminal residual sweep'),
	id: 'statoblast.escalation.sweep-residual',
	label: 'Sweep residual escalation REP',
	method: 'sweepResidualRepToQuestionLedger',
	risk: 'low',
}

type ForkedCarryCandidate = NonNullable<EcosystemSnapshot['forkedCarryWithdrawals']>[number]

/** The question ledger claim entry: the ancestor game that accepted the deposit and its index there. */
function carriedDepositArgument(candidate: ForkedCarryCandidate) {
	return { originGame: candidate.originGame, depositIndex: amount(candidate.depositIndex) }
}

function carriedDepositEvidence(candidate: ForkedCarryCandidate): OperationEvidence[] {
	const claimIndexed = {
		depositor: candidate.depositor,
		outcome: candidate.outcome.toString(),
		depositId: candidate.depositId,
	}
	const claimField = (field: string, equals: string | number | boolean): OperationEvidence => ({
		abi: CLAIM_DEPOSIT_ABI,
		emitter: candidate.game,
		equals,
		field,
		indexed: claimIndexed,
		kind: 'decoded-event-field',
		signature: CLAIM_DEPOSIT_SIGNATURE,
		topic0: eventTopic(CLAIM_DEPOSIT_SIGNATURE),
	})
	return [claimField('transferredRep', true), claimField('originalDepositAmountAttoRep', candidate.amountAttoRep), claimField('amountToWithdrawAttoRep', candidate.amountToWithdrawAttoRep), claimField('burnAmountAttoRep', candidate.burnAmountAttoRep)]
}

function forkedCarryMetadata(candidate: Pick<ForkedCarryCandidate, 'depositId' | 'depositIndex' | 'game' | 'originGame' | 'outcome' | 'pool' | 'sourceGame'>) {
	return {
		depositId: candidate.depositId,
		depositIndex: candidate.depositIndex,
		game: candidate.game,
		originGame: candidate.originGame,
		outcome: candidate.outcome,
		pool: candidate.pool,
		sourceGame: candidate.sourceGame,
	}
}

function buildForkedCarryWithdrawalPlan(snapshot: EcosystemSnapshot, candidate: ForkedCarryCandidate) {
	const claim = carriedDepositArgument(candidate)
	return planBase({
		definitionId: withdrawForkedCarry.id,
		ecosystem: 'statoblast',
		label: withdrawForkedCarry.label,
		lastValidBlockNumber: (amount(snapshot.anchor.blockNumber) + 1n).toString(),
		metadata: forkedCarryMetadata(candidate),
		postconditions: ['The carried deposit is consumed once in the claiming game and its winning REP is transferred to its depositor'],
		priority: 'urgent',
		risk: 'low',
		snapshot,
		steps: [
			encodeStep({
				abi: questionLedgerAbi,
				args: [candidate.outcome, [claim]],
				evidence: carriedDepositEvidence(candidate),
				functionName: 'withdrawForkedEscalationDeposits',
				id: `withdraw-forked-${candidate.outcome.toString()}-${candidate.depositId}`,
				label: 'Withdraw one inherited escalation deposit',
				preflightCalls: [
					encodePreflightCall({
						abi: questionLedgerAbi,
						args: [candidate.outcome, [claim]],
						caller: snapshot.wallet.address,
						expectedResult: candidate.preflightExpectedResult,
						functionName: 'withdrawForkedEscalationDeposits',
						label: 'Revalidate inherited escalation claim',
						to: candidate.pool,
					}),
				],
				to: candidate.pool,
			}),
		],
	})
}

function actionableForkedCarryWithdrawals(snapshot: EcosystemSnapshot) {
	return (snapshot.forkedCarryWithdrawals ?? []).filter(candidate => {
		if (candidate.depositor.toLowerCase() !== snapshot.wallet.address.toLowerCase()) return false
		const pool = snapshot.pools.find(value => value.address.toLowerCase() === candidate.pool.toLowerCase())
		return pool !== undefined
	})
}

export const withdrawForkedCarry: OperationDefinition = {
	buildPlan(snapshot, options) {
		const candidate = choose(actionableForkedCarryWithdrawals(snapshot), mixSeed(options.seed, withdrawForkedCarry.id))
		return candidate === undefined ? undefined : buildForkedCarryWithdrawalPlan(snapshot, candidate)
	},
	buildLifecyclePlans(snapshot) {
		return actionableForkedCarryWithdrawals(snapshot).map(candidate => buildForkedCarryWithdrawalPlan(snapshot, candidate))
	},
	enumerateLifecycleObstructingPresence(snapshot) {
		if (snapshot.forkedCarryWithdrawalPresence === undefined) {
			return (snapshot.forkedCarryWithdrawals ?? []).map(forkedCarryMetadata)
		}
		return snapshot.forkedCarryWithdrawalPresence
			.filter(candidate => {
				const pool = snapshot.pools.find(value => value.address.toLowerCase() === candidate.pool.toLowerCase())
				return pool !== undefined && pool.escalationGame.toLowerCase() === candidate.game.toLowerCase() && pool.systemState === 0 && pool.escalationResolved && pool.forkCarryInitialized && pool.escalationFinalQuestionResolution === candidate.outcome && pool.questionOutcome === candidate.outcome
			})
			.map(forkedCarryMetadata)
	},
	enumerateLifecyclePresence(snapshot) {
		return (snapshot.forkedCarryWithdrawalPresence ?? snapshot.forkedCarryWithdrawals ?? []).map(forkedCarryMetadata)
	},
	classification: 'lifecycle-obligation',
	contract: 'QuestionLedger',
	description: 'Withdraws one anchor-verified inherited escalation deposit, read from its ancestor game, per private next-block transaction.',
	discoveryInputs: ['anchored source-game lineage', 'ancestor deposit lists', 'consumed deposit ids', 'anchored direct-claim state'],
	ecosystem: 'statoblast',
	evaluate(snapshot) {
		const verified = snapshot.forkedCarryWithdrawals ?? []
		const actionable = actionableForkedCarryWithdrawals(snapshot)
		const first = verified.find(candidate => candidate.depositor.toLowerCase() === snapshot.wallet.address.toLowerCase())
		return eligible(actionable.length > 0 ? undefined : 'No verified wallet-owned inherited escalation deposit is withdrawable', first !== undefined ? undefined : 'Verified inherited escalation deposit is not owned by the configured wallet')
	},
	id: 'statoblast.escalation.withdraw-forked',
	label: 'Withdraw forked escalation deposits',
	method: 'withdrawForkedEscalationDeposits',
	risk: 'low',
}
