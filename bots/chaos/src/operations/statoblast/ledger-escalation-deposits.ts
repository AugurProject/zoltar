import type { EcosystemSnapshot, OperationContinuationContext, OperationDefinition, OperationEvidence, PlanningOptions } from '../types.ts'
import { ONE_TOKEN, allowance, amount, choose, eligible, encodePreflightCall, encodeStep, erc20AllowanceEvidence, erc20WalletDebit, eventTopic, mixSeed, optionAmount, planBase, tokenInventory } from '../planning.ts'
import { erc20Abi, questionLedgerAbi } from '@zoltar/bot-shared/contracts/abi'
import { DEPOSIT_ON_OUTCOME_ABI, DEPOSIT_ON_OUTCOME_SIGNATURE, ERC20_TRANSFER_ABI, ERC20_TRANSFER_SIGNATURE, operationalPools, requiredVaultMetadataAmount, requiredVaultMetadataString } from './planning.ts'
import { getAddress, zeroAddress } from '@zoltar/bot-shared/ethereum'

function ledgerEscalationApprovalStep(snapshot: EcosystemSnapshot, token: `0x${string}`, pool: `0x${string}`, required: bigint, id = 'approve-ledger-rep', label = 'Approve REP for escalation deposit through the question ledger') {
	return encodeStep({ abi: erc20Abi, args: [pool, required], evidence: [erc20AllowanceEvidence(token, snapshot.wallet.address, pool, required)], functionName: 'approve', id, label, to: token })
}

function exactPreviousLedgerEscalationApproval(snapshot: EcosystemSnapshot, context: OperationContinuationContext, token: `0x${string}`, pool: `0x${string}`, required: bigint) {
	const previous = context.previousPlan.steps.find(step => step.id === 'approve-ledger-rep')
	if (previous === undefined) return undefined
	const expected = ledgerEscalationApprovalStep(snapshot, token, pool, required)
	return previous.to.toLowerCase() === expected.to.toLowerCase() && previous.data === expected.data ? previous : undefined
}

function ledgerEscalationCleanupPlan(snapshot: EcosystemSnapshot, context: OperationContinuationContext, token: `0x${string}`, pool: `0x${string}`, required: bigint) {
	const previous = exactPreviousLedgerEscalationApproval(snapshot, context, token, pool, required)
	if (previous === undefined || !context.confirmedStepIds.includes(previous.id)) return undefined
	return planBase({
		continuationDisposition: 'cleanup-only',
		definitionId: context.previousPlan.definitionId,
		ecosystem: 'statoblast',
		label: 'Clean up escalation deposit approval',
		metadata: context.previousPlan.metadata,
		postconditions: ['The confirmed workflow-created REP allowance for the question ledger is zero'],
		risk: 'high',
		snapshot,
		steps: [ledgerEscalationApprovalStep(snapshot, token, pool, 0n, 'revoke-ledger-rep', 'Revoke workflow-created REP approval for the question ledger')],
	})
}

function ledgerEscalationDepositEvidence(snapshot: EcosystemSnapshot, token: `0x${string}`, game: `0x${string}`, outcome: number, acceptedAmountAttoRep: bigint, resultingCumulativeAmountAttoRep: bigint): OperationEvidence[] {
	const depositIndexed = { depositor: snapshot.wallet.address, outcome: outcome.toString() }
	const decoded = (abi: string, signature: string, indexed: Record<string, string>, field: string, equals: string): OperationEvidence => ({
		abi,
		emitter: game,
		equals,
		field,
		indexed,
		kind: 'decoded-event-field',
		signature,
		topic0: eventTopic(signature),
	})
	return [
		decoded(DEPOSIT_ON_OUTCOME_ABI, DEPOSIT_ON_OUTCOME_SIGNATURE, depositIndexed, 'amountAttoRep', acceptedAmountAttoRep.toString()),
		decoded(DEPOSIT_ON_OUTCOME_ABI, DEPOSIT_ON_OUTCOME_SIGNATURE, depositIndexed, 'cumulativeRepAmountAttoRep', resultingCumulativeAmountAttoRep.toString()),
		{
			abi: ERC20_TRANSFER_ABI,
			emitter: token,
			equals: acceptedAmountAttoRep.toString(),
			field: 'value',
			indexed: { from: snapshot.wallet.address, to: game },
			kind: 'decoded-event-field',
			signature: ERC20_TRANSFER_SIGNATURE,
			topic0: eventTopic(ERC20_TRANSFER_SIGNATURE),
		},
	]
}

function ledgerEscalationDepositStep(snapshot: EcosystemSnapshot, token: `0x${string}`, pool: `0x${string}`, game: `0x${string}`, outcome: number, maximumDepositAttoRep: bigint, acceptedAmountAttoRep: bigint, resultingCumulativeAmountAttoRep: bigint) {
	return encodeStep({
		abi: questionLedgerAbi,
		args: [outcome, maximumDepositAttoRep],
		evidence: ledgerEscalationDepositEvidence(snapshot, token, game, outcome, acceptedAmountAttoRep, resultingCumulativeAmountAttoRep),
		functionName: 'depositWalletRepToEscalationGame',
		id: 'deposit-wallet-rep',
		label: 'Deposit wallet REP into escalation game through the question ledger',
		preflightCalls: [
			encodePreflightCall({
				abi: questionLedgerAbi,
				args: [outcome, maximumDepositAttoRep],
				caller: snapshot.wallet.address,
				expectedResult: '0x',
				functionName: 'depositWalletRepToEscalationGame',
				label: 'Revalidate exact escalation deposit',
				to: pool,
			}),
		],
		to: pool,
		walletAssetDebits: [erc20WalletDebit(token, acceptedAmountAttoRep, 'rep')],
	})
}

function ledgerEscalationCandidates(snapshot: EcosystemSnapshot, options: PlanningOptions) {
	const maximumSpend = optionAmount(options, 'maxRepSpendAttoRep', ONE_TOKEN)
	const reserve = optionAmount(options, 'minimumRepReserveAttoRep', ONE_TOKEN)
	return operationalPools(snapshot).flatMap(pool => {
		if (pool.escalationGame === zeroAddress) return []
		const inventory = tokenInventory(snapshot, pool.repToken)
		if (inventory === undefined) return []
		return pool.escalationDepositQuotes.flatMap((quote, outcome) => {
			const accepted = amount(quote.acceptedAmountAttoRep)
			const maximum = amount(quote.maximumDepositAttoRep)
			const resultingCumulative = amount(quote.resultingCumulativeAmountAttoRep)
			const currentBalance = amount(pool.escalationOutcomeBalancesAttoRep[outcome] ?? '0')
			if (accepted === 0n || maximum !== accepted || maximum > maximumSpend || resultingCumulative !== currentBalance + accepted || resultingCumulative !== amount(pool.escalationNonDecisionThresholdAttoRep) || amount(inventory.balance) < accepted + reserve) return []
			const approvalRequired = allowance(inventory, pool.address) < accepted
			if (!approvalRequired && !quote.mutationExpectedSuccess) return []
			return [{ accepted, approvalRequired, maximum, outcome, pool, resultingCumulative }]
		})
	})
}

export const ledgerEscalationDeposit: OperationDefinition = {
	buildPlan(snapshot, options) {
		const candidate = choose(ledgerEscalationCandidates(snapshot, options), mixSeed(options.seed, ledgerEscalationDeposit.id))
		if (candidate === undefined) return undefined
		const steps = candidate.approvalRequired ? [ledgerEscalationApprovalStep(snapshot, candidate.pool.repToken, candidate.pool.address, candidate.accepted)] : []
		steps.push(ledgerEscalationDepositStep(snapshot, candidate.pool.repToken, candidate.pool.address, candidate.pool.escalationGame, candidate.outcome, candidate.maximum, candidate.accepted, candidate.resultingCumulative))
		return planBase({
			definitionId: ledgerEscalationDeposit.id,
			ecosystem: 'statoblast',
			label: ledgerEscalationDeposit.label,
			lastValidBlockNumber: (amount(snapshot.anchor.blockNumber) + 1n).toString(),
			maximumCleanupTransactionCount: candidate.approvalRequired ? 1 : undefined,
			metadata: {
				acceptedAmountAttoRep: candidate.accepted.toString(),
				escalationGame: candidate.pool.escalationGame,
				maximumDepositAttoRep: candidate.maximum.toString(),
				outcome: candidate.outcome,
				pool: candidate.pool.address,
				repToken: candidate.pool.repToken,
				resultingCumulativeAmountAttoRep: candidate.resultingCumulative.toString(),
			},
			postconditions: ['Exact wallet REP is escrowed as a canonical local escalation deposit'],
			risk: 'high',
			snapshot,
			steps,
		})
	},
	buildContinuationPlan(snapshot, options, context) {
		const accepted = requiredVaultMetadataAmount(context.previousPlan.metadata, 'acceptedAmountAttoRep')
		const maximum = requiredVaultMetadataAmount(context.previousPlan.metadata, 'maximumDepositAttoRep')
		const resultingCumulative = requiredVaultMetadataAmount(context.previousPlan.metadata, 'resultingCumulativeAmountAttoRep')
		const outcome = context.previousPlan.metadata['outcome']
		const poolAddress = getAddress(requiredVaultMetadataString(context.previousPlan.metadata, 'pool'))
		const repToken = getAddress(requiredVaultMetadataString(context.previousPlan.metadata, 'repToken'))
		const game = getAddress(requiredVaultMetadataString(context.previousPlan.metadata, 'escalationGame'))
		const cleanup = () => ledgerEscalationCleanupPlan(snapshot, context, repToken, poolAddress, accepted)
		if (context.continuationDisposition === 'cleanup-only') return cleanup()
		if (typeof outcome !== 'number' || !Number.isInteger(outcome) || outcome < 0 || outcome > 2) return cleanup()
		const pool = operationalPools(snapshot).find(candidate => candidate.address.toLowerCase() === poolAddress.toLowerCase())
		const inventory = tokenInventory(snapshot, repToken)
		const quote = pool?.escalationDepositQuotes[outcome]
		const previousApproval = exactPreviousLedgerEscalationApproval(snapshot, context, repToken, poolAddress, accepted)
		const hasUnexpectedApproval = context.previousPlan.steps.some(step => step.id === 'approve-ledger-rep') && previousApproval === undefined
		const previousAction = context.previousPlan.steps.find(step => step.id === 'deposit-wallet-rep')
		const expectedAction = ledgerEscalationDepositStep(snapshot, repToken, poolAddress, game, outcome, maximum, accepted, resultingCumulative)
		const actionMatches = previousAction !== undefined && JSON.stringify(previousAction) === JSON.stringify(expectedAction)
		const approvalConfirmed = previousApproval !== undefined && context.confirmedStepIds.includes(previousApproval.id)
		const sufficientAllowance = inventory !== undefined && allowance(inventory, poolAddress) >= accepted
		const simulationRequired = previousApproval === undefined || approvalConfirmed || sufficientAllowance
		const approvalStateMatches = inventory !== undefined && (previousApproval === undefined ? allowance(inventory, poolAddress) >= accepted : !approvalConfirmed || allowance(inventory, poolAddress) >= accepted)
		const safe =
			options.allowHighRisk === true &&
			!hasUnexpectedApproval &&
			actionMatches &&
			pool !== undefined &&
			game !== zeroAddress &&
			pool.repToken.toLowerCase() === repToken.toLowerCase() &&
			pool.escalationGame.toLowerCase() === game.toLowerCase() &&
			quote !== undefined &&
			amount(quote.acceptedAmountAttoRep) === accepted &&
			amount(quote.maximumDepositAttoRep) === maximum &&
			amount(quote.resultingCumulativeAmountAttoRep) === resultingCumulative &&
			resultingCumulative === amount(pool.escalationOutcomeBalancesAttoRep[outcome] ?? '0') + accepted &&
			resultingCumulative === amount(pool.escalationNonDecisionThresholdAttoRep) &&
			(!simulationRequired || quote.mutationExpectedSuccess) &&
			accepted > 0n &&
			maximum === accepted &&
			accepted <= optionAmount(options, 'maxRepSpendAttoRep', ONE_TOKEN) &&
			maximum <= optionAmount(options, 'maxRepSpendAttoRep', ONE_TOKEN) &&
			inventory !== undefined &&
			amount(inventory.balance) >= accepted + optionAmount(options, 'minimumRepReserveAttoRep', ONE_TOKEN) &&
			approvalStateMatches
		if (!safe) return cleanup()
		const steps = previousApproval !== undefined && !approvalConfirmed && !sufficientAllowance ? [ledgerEscalationApprovalStep(snapshot, repToken, poolAddress, accepted)] : []
		steps.push(expectedAction)
		return planBase({
			definitionId: ledgerEscalationDeposit.id,
			ecosystem: 'statoblast',
			label: ledgerEscalationDeposit.label,
			lastValidBlockNumber: (amount(snapshot.anchor.blockNumber) + 1n).toString(),
			maximumCleanupTransactionCount: previousApproval === undefined ? undefined : 1,
			metadata: context.previousPlan.metadata,
			postconditions: ['Exact wallet REP is escrowed as a canonical local escalation deposit'],
			risk: 'high',
			snapshot,
			steps,
		})
	},
	classification: 'selectable',
	contract: 'QuestionLedger',
	description: 'Deposits exactly one full start bond from a wallet into an existing escalation game through its question ledger when the anchored quote fills the canonical non-decision threshold.',
	discoveryInputs: ['canonical escalation game and non-decision threshold', 'anchored deposit preview and question ledger mutation simulation', 'wallet REP balance and question ledger allowance'],
	ecosystem: 'statoblast',
	evaluate(snapshot, options) {
		return eligible(
			options.allowHighRisk === true ? undefined : 'High-risk operations are disabled',
			ledgerEscalationCandidates(snapshot, options).length > 0 ? undefined : 'No wallet deposit into an existing game has an affordable full-start-bond quote that exactly fills the threshold and a safe approval or mutation path',
		)
	},
	id: 'statoblast.escalation.deposit-wallet-rep',
	label: 'Deposit wallet REP to an existing escalation game',
	method: 'depositWalletRepToEscalationGame',
	risk: 'high',
}
