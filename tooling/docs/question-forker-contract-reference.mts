import type { ContractReference } from './contract-reference-metadata.mts'
export const questionForkerContractReference: ContractReference = {
	compiledAbiFingerprint: '54ce8dde77ebaebc58e81a5d3e2175af549892950fa54abe96cd63e8cb8cab67',
	name: 'QuestionForker',
	purpose: 'Executes question forks and lazy child question preparation using shared security pool state.',
	readAbiFingerprint: 'b0388985e5969ec691cc6174c3f6deb67b8426d52c250afffa733716cd4a2938',
	readSurface:
		'`zoltar` identifies the protocol root. `getQuestionOutcome` returns the fixed or finalized question outcome, or None while unresolved; the shared security pool clock protects pre-fork final claims. `getOwnForkAdmissionShortfall` returns the reporter ledger and the REP an own-question fork pulls from its caller.',
	readDeclarations: [
		{
			name: 'getQuestionOutcome',
		},
		{
			name: 'getOwnForkAdmissionShortfall',
		},
	],
	readStorageDeclarations: [
		{
			name: 'zoltar',
		},
	],
	interactionNotes: 'Child question ledgers and their fixed-size reporter snapshots are prepared lazily. See [shared fork accounting](./contract-inventory.html#security-pool-shared-fork-processing) for capital and reporter migration.',
	securityBoundaryHeading: 'Child-game trust boundary',
	securityBoundary: 'The forker binds Zoltar immutably at deployment. Security pool paths authenticate the source question through its factory namespace and central books before changing capital or installing claims. Fork preparation executes in the forker itself without delegate dispatch.',
	sourcePath: 'solidity/contracts/statoblast/questions/QuestionForker.sol',
	interactions: [
		{
			call: '`materialize(questionLedger, targetUniverse, requireActivation)`',
			caller: 'Anyone',
			effect:
				'Deploys the canonical target question contract when it is absent and activates it. `questionLedger` is any canonical ledger of the question and only names the security pool and question; the target’s parent is derived, never supplied: the ledger of the game the target’s reporter book continues, otherwise the ledger in the nearest ancestor universe. With inherited reporting, deploys the continuation game started with the source game’s per-outcome carried totals and balances, activates the question, and resumes reporting from the child branch activation timestamp, all in one call. Without reporter history, activates immediately. Late installation does not postpone finality: the continuation keeps its source game’s start, so its deadline is the inherited reporter and outstanding-share settlement deadline.',
			declarations: [
				{
					name: 'materialize',
				},
			],
			preconditions:
				'Canonical question ledger (`Question ledger is not canonical`); the target universe\u2019s REP token exists, deployed by `Zoltar.ensureChild` (`Native child not deployed`); the security pool readies the target branch, which must descend from its origin; the question was not final in the source universe (`Question finalized in source universe`); a child the call deploys or finds must come from the same factory (`Child pool is not from the source factory`). A target whose native universe has already forked can activate only a protected final reporter or trader claim owned by that universe; otherwise the call leaves the prepared, forked ledger for share migration, or reverts when `requireActivation` is set. Already operational targets return without duplicate installation.',
			signals:
				'When the target is new, in emitted order: `SharedPriceFeedRegistered` when the branch feed is new, then `DeployQuestionLedger` from the factory, then `SystemStateSet` with PoolForked from the child\u2019s settlement initialization when the target universe has already forked. Game continuation and resume events follow when a reporter game is installed.',
		},
		{
			call: '`prepare(questionLedger, targetUniverse)`',
			caller: 'Anyone',
			effect: 'Deploys the canonical target question contract in an already forked universe without activating it or installing a continuation game, so holders can recover unchosen collateral there. Repeating the call returns the existing contract.',
			declarations: [
				{
					name: 'prepare',
				},
			],
			preconditions: 'The target universe has forked (`Only a forked universe prepares without activation`); otherwise the same canonical-ledger, target-branch, source-finality and factory checks as `materialize`. A live universe has no prepare-only state: `materialize` activates the question there in the same call.',
			signals: 'When the target is new, in emitted order: `SharedPriceFeedRegistered` when the branch feed is new, then `DeployQuestionLedger` from the factory, then `SystemStateSet` with PoolForked from the child\u2019s settlement initialization.',
		},
		{
			call: '`initiateQuestionLedgerFork(questionLedger)`',
			caller: 'Anyone',
			effect: 'Marks the unresolved question forked and freezes its shared books.',
			declarations: [
				{
					name: 'initiateQuestionLedgerFork',
				},
			],
			preconditions: 'The universe has forked and the question was not final before that fork.',
			signals: 'Shared fork, question deployment and reporting continuation events as applicable.',
		},
		{
			call: '`forkZoltarWithOwnEscalationGame(questionLedger)`',
			caller: 'Anyone',
			effect:
				'Uses this question\u2019s reporter custody to pay native fork admission and freezes its security pool. A game fixes its non-decision threshold when it opens, but the genesis fork threshold follows the live external supply until the first fork, so the escrow can fall short. The caller then pays the shortfall from REP approved to the reporter ledger. That REP joins the question\u2019s escrow with no separate claim.',
			declarations: [
				{
					name: 'forkZoltarWithOwnEscalationGame',
				},
			],
			preconditions: 'Canonical reporter question has non-decision and no inherited fixed outcome (`Forked`); the caller has approved the reporter ledger for any shortfall `getOwnForkAdmissionShortfall` reports; universe is not already forked.',
			signals: 'Shared fork, question deployment and reporting continuation events as applicable.',
		},
	],
}
