import type { EcosystemSnapshot, OperationDefinition, OperationEvidence, PlanningOptions } from '../types.ts'
import { allowance, amount, choose, eligible, encodePreflightCall, encodeStep, erc20WalletDebit, mixSeed, ONE_TOKEN, optionAmount, planBase, tokenInventory } from '../planning.ts'
import { encodeAbiParameters, zeroAddress } from '@zoltar/bot-shared/ethereum'
import { questionForkerAbi } from '@zoltar/bot-shared/contracts/abi'
import { BINARY_OUTCOME_NONE, childRouteTopologyCapacityBlocker } from './planning.ts'

export function forkDefinition(kind: 'initiate' | 'create-child' | 'own-question'): OperationDefinition {
	const id = `statoblast.fork.${kind}`
	const method = { initiate: 'initiateQuestionLedgerFork', 'own-question': 'forkZoltarWithOwnEscalationGame', 'create-child': 'materialize' }[kind]
	const label = `Security pool question fork: ${kind}`
	function candidates(snapshot: EcosystemSnapshot, options?: PlanningOptions) {
		return snapshot.pools.flatMap(pool => {
			const universe = snapshot.universes.find(universe => universe.id === pool.universeId)
			if (universe === undefined) return []
			if (kind === 'initiate') return universe.forkTime !== '0' && pool.systemState === 0 && pool.questionOutcome === BINARY_OUTCOME_NONE ? [{ pool, outcome: '0', targetUniverse: '0' }] : []
			if (kind === 'own-question') {
				if (!pool.ownQuestionForkReady || options === undefined) return []
				const shortfall = amount(pool.ownQuestionForkShortfallAttoRep)
				const inventory = tokenInventory(snapshot, universe.repToken)
				if (shortfall > optionAmount(options, 'maxRepSpendAttoRep', ONE_TOKEN)) return []
				if (shortfall > 0n && (inventory === undefined || amount(inventory.balance) < shortfall + optionAmount(options, 'minimumRepReserveAttoRep', ONE_TOKEN) || allowance(inventory, pool.ownQuestionForkSpender) < shortfall)) return []
				return [{ pool, outcome: '0', targetUniverse: '0' }]
			}
			if (pool.systemState !== 1 || universe.forkTime === '0') return []
			return Object.entries(pool.childPoolPreparations).flatMap(([outcome, preparation]) =>
				(options === undefined || preparation.branchReady) && preparation.childPool === zeroAddress && (options === undefined || childRouteTopologyCapacityBlocker(snapshot, pool, outcome, options, 'Security pool question materialization') === undefined)
					? [{ pool, outcome, targetUniverse: preparation.childUniverseId }]
					: [],
			)
		})
	}
	const metadata = (candidate: ReturnType<typeof candidates>[number]) => ({ pool: candidate.pool.address, outcome: candidate.outcome })
	function build(snapshot: EcosystemSnapshot, candidate: ReturnType<typeof candidates>[number]) {
		const universe = snapshot.universes.find(universe => universe.id === candidate.pool.universeId)
		if (universe === undefined) throw new Error('Fork universe is missing')
		const shortfall = kind === 'own-question' ? amount(candidate.pool.ownQuestionForkShortfallAttoRep) : 0n
		const preflightCalls =
			kind === 'own-question'
				? [
						encodePreflightCall({
							abi: questionForkerAbi,
							args: [candidate.pool.address],
							caller: snapshot.wallet.address,
							expectedResult: encodeAbiParameters([{ type: 'address' }, { type: 'uint256' }], [candidate.pool.ownQuestionForkSpender, shortfall]),
							functionName: 'getOwnForkAdmissionShortfall',
							label: 'Own-question fork funding has not changed',
							to: snapshot.deployments.questionForker,
						}),
					]
				: []
		const evidence: OperationEvidence[] =
			kind === 'create-child'
				? [{ kind: 'storage-postcondition', contract: candidate.pool.securityPool, abi: 'function getQuestionLedger(uint256,uint248) view returns (address)', functionName: 'getQuestionLedger', args: [candidate.pool.questionId, candidate.targetUniverse], relation: 'greater-than', expected: '0' }]
				: [{ kind: 'storage-postcondition', contract: candidate.pool.address, abi: 'function systemState() view returns (uint8)', functionName: 'systemState', args: [], relation: 'equals', expected: '1' }]

		return planBase({
			definitionId: id,
			ecosystem: 'statoblast',
			label,
			metadata: metadata(candidate),
			postconditions: [label],
			priority: kind === 'create-child' ? 'urgent' : 'random',
			risk: 'irreversible',
			snapshot,
			steps: [
				encodeStep({
					abi: questionForkerAbi,
					evidence,
					args: kind === 'create-child' ? [candidate.pool.address, BigInt(candidate.targetUniverse), false] : [candidate.pool.address],
					functionName: method,
					id: method,
					label,
					to: snapshot.deployments.questionForker,
					gasLimit: 16_777_216n,
					preflightCalls,
					walletAssetDebits: shortfall > 0n ? [erc20WalletDebit(universe.repToken, shortfall, 'rep')] : [],
				}),
			],
		})
	}
	return {
		id,
		label,
		method,
		contract: 'QuestionForker',
		classification: kind === 'create-child' ? 'lifecycle-obligation' : 'selectable',
		ecosystem: 'statoblast',
		risk: 'irreversible',
		description: 'Advances native security pool question fork reporting and lazy child materialization, which deploys a child and activates it in one call.',
		discoveryInputs: ['native question state', 'universe fork', 'shared branch readiness'],
		evaluate: (snapshot, options) => eligible(options.allowIrreversibleOperations === true ? undefined : 'Irreversible operations disabled', candidates(snapshot, options).length > 0 ? undefined : 'No eligible question fork route'),
		buildPlan(snapshot, options) {
			const candidate = choose(candidates(snapshot, options), mixSeed(options.seed, id))
			return candidate === undefined ? undefined : build(snapshot, candidate)
		},
		buildLifecyclePlans: (snapshot, options) => (kind === 'create-child' ? candidates(snapshot, options).map(candidate => build(snapshot, candidate)) : []),
		enumerateLifecyclePresence: snapshot => (kind === 'create-child' ? candidates(snapshot).map(metadata) : []),
		enumerateLifecycleObstructingPresence: (snapshot, options) => (kind === 'create-child' ? candidates(snapshot, options).map(metadata) : []),
	}
}
