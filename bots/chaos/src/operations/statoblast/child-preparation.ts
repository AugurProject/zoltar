import { questionForkerAbi } from '@zoltar/bot-shared/contracts/abi'
import { zeroAddress } from '@zoltar/bot-shared/ethereum'
import { choose, eligible, encodeStep, mixSeed, planBase } from '../planning.ts'
import type { EcosystemSnapshot, OperationDefinition, OperationEvidence } from '../types.ts'

/** Registered child histories can finish after migration closes; no owner funds move. */
const initializationCandidates = (snapshot: EcosystemSnapshot, actionable = true) =>
	snapshot.pools.flatMap(pool =>
		Object.entries(pool.childPoolPreparations)
			.filter(([, preparation]) => preparation.childPool !== zeroAddress && !preparation.historyReady && (!actionable || preparation.branchReady))
			.map(([outcome, preparation]) => ({ pool, outcome, preparation })),
	)

const initializationMetadata = (candidate: ReturnType<typeof initializationCandidates>[number]) => ({ pool: candidate.pool.address, outcome: candidate.outcome })

// One materialization deploys any continuation game, installs its inherited carry and activates the child.
const operationalEvidence = (childPool: ReturnType<typeof initializationCandidates>[number]['preparation']['childPool']): OperationEvidence[] => [
	{ kind: 'storage-postcondition', contract: childPool, abi: 'function systemState() view returns (uint8)', functionName: 'systemState', args: [], relation: 'equals', expected: '0' },
]

function initializationPlan(snapshot: EcosystemSnapshot, candidate: ReturnType<typeof initializationCandidates>[number]) {
	return planBase({
		definitionId: initializeChildHistory.id,
		ecosystem: 'statoblast',
		label: initializeChildHistory.label,
		metadata: initializationMetadata(candidate),
		priority: 'urgent',
		risk: 'low',
		snapshot,
		postconditions: ['The child question is operational with any inherited carry installed, without extending any migration window'],
		steps: [
			encodeStep({
				abi: questionForkerAbi,
				functionName: 'materializeSecurityPoolQuestion',
				args: [candidate.preparation.sourcePool, BigInt(candidate.preparation.childUniverseId)],
				to: snapshot.deployments.questionForker,
				id: 'initialize-child-history',
				label: 'Materialize the child question',
				gasLimit: 16_777_216n,
				evidence: operationalEvidence(candidate.preparation.childPool),
			}),
		],
	})
}

export const initializeChildHistory: OperationDefinition = {
	id: 'statoblast.child.initialize-history',
	method: 'materializeSecurityPoolQuestion',
	label: 'Initialize child dispute history',
	classification: 'lifecycle-obligation',
	contract: 'QuestionForker',
	ecosystem: 'statoblast',
	risk: 'low',
	description: 'Permissionlessly materializes a registered child, installing any inherited carry in the same call, including after the migration deadline.',
	discoveryInputs: ['canonical child registration', 'child history progress'],
	buildPlan(snapshot, options) {
		const candidate = choose(initializationCandidates(snapshot), mixSeed(options.seed, initializeChildHistory.id))
		return candidate === undefined ? undefined : initializationPlan(snapshot, candidate)
	},
	buildLifecyclePlans: snapshot => initializationCandidates(snapshot).map(candidate => initializationPlan(snapshot, candidate)),
	enumerateLifecyclePresence: snapshot => initializationCandidates(snapshot, false).map(initializationMetadata),
	enumerateLifecycleObstructingPresence: snapshot => initializationCandidates(snapshot).map(initializationMetadata),
	evaluate: snapshot => eligible(initializationCandidates(snapshot).length > 0 ? undefined : 'No registered child has pending history initialization'),
}
