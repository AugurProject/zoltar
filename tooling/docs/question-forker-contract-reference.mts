import type { ContractReference } from './contract-reference-metadata.mts'
export const questionForkerContractReference: ContractReference = {
	compiledAbiFingerprint: '0a032bcd1047bd54779fd2dc3536fa3f73f78ffe4568c78a9a8c691ccc71dff3',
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
	sourcePath: 'solidity/contracts/statoblast/QuestionForker.sol',
	interactions: [
		{
			call: '`prepareSecurityPoolQuestion(source, targetUniverse)`',
			caller: 'Anyone',
			effect: 'Deploys and binds the canonical target question contract and share-token namespace separately from report-history installation. A forked target can be prepared for frozen share recovery without activating a game.',
			declarations: [
				{
					name: 'prepareSecurityPoolQuestion',
				},
			],
			preconditions:
				'Canonical bound source; its universe has forked; the target universe\u2019s REP token exists, deployed by `Zoltar.ensureChild` or by `createChildUniverse` (`Native child not deployed`); the security pool recognizes a ready target branch and the source reporter identity. Factory and share-token bindings are verified.',
			signals: 'When the target is new, in emitted order: `SharedPriceFeedRegistered` when the branch feed is new, then `DeployQuestionLedger` from the factory, then `SystemStateSet` with PoolForked from the child\u2019s settlement initialization when the target universe has already forked.',
		},
		{
			call: '`materializeSecurityPoolQuestion(source, targetUniverse)`',
			caller: 'Anyone',
			effect:
				'Prepares the target if absent. With inherited reporting, deploys the continuation game, has it copy the source game’s per-outcome carried totals and balances, activates the question, and resumes reporting from the child branch activation timestamp, all in one call. Without reporter history, activates immediately. Late installation does not postpone finality. An already-final game must agree with the inherited reporter and outstanding-share settlement deadlines, including a fixed outcome’s activation-time deadline, or activation reverts. Preparation may be a separate transaction to bound deployment gas.',
			declarations: [
				{
					name: 'materializeSecurityPoolQuestion',
				},
			],
			preconditions: 'The preparation guards apply. A target whose native universe has already forked can activate only a protected final reporter or trader claim owned by that universe. Already operational targets return without duplicate installation.',
			signals: 'Canonical deployment events when needed, then game continuation and resume events when a reporter game is installed.',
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
		{
			call: '`createChildUniverse(questionLedger, outcomeIndex)`',
			caller: 'Anyone',
			effect:
				'Deploys the native child universe when it does not exist yet, then materializes the immediate security pool child question using the shared branch and lazy carry installation. When the target universe has itself already forked and the question cannot activate there, the call stops after preparing the child ledger in fork mode, which is all that share migration through that universe needs.',
			declarations: [
				{
					name: 'createChildUniverse',
				},
			],
			preconditions: 'Canonical source in a forked universe; target universe and question identity must match; the security pool\u2019s shared branch for the target universe is ready (`Child settlement not ready`).',
			signals: 'Shared fork, question deployment and reporting continuation events as applicable.',
		},
	],
}
