import type { ContractReference } from './contract-reference-metadata.mts'
export const questionLedgerContractReference: ContractReference = {
	compiledAbiFingerprint: 'b27889e28bc3887a96922bddc70aabe8c71cdbbd7af46c025be0da961e8e6689',
	name: 'QuestionLedger',
	interactionNotes: 'See the [security pool module boundaries](./contract-inventory.html#security-pool-boundary) for capital, settlement, and reporter custody.',
	purpose: 'Question ledger for one shared security pool, question and universe. Shares and reporting are question-specific; provider capital, settlement cash and fees are accounted centrally.',
	readAbiFingerprint: '5b61f26412293ca62047c21184970f93a5dd367815596708d46c10a2eec0a981',
	readSurface:
		'Read security pool owner positions from the capital ledger and question fee streams from the settlement book. Amounts named `AttoEth` use raw units of the security pool collateral token; no token metadata is required. Each question ledger is a clone of one shared implementation; its code binds its canonical security pool, parent, share token, price feed, REP token, universe, question and security multiplier, and exposes the security pool as `securityPool`. After the security pool registers the ledger, question storage mirrors settlement cash, share supply and `lastSettlementSecurityPoolTime`, the security pool time of its last checkpoint. Fee stream deadlines use native time; question storage does not enumerate owners. `requireCompleteSetMintOpen` reverts unless the ledger is operational and unforked, reporting has not started, no inherited fork outcome exists and the question has not ended; the security pool calls it before complete-set mint accounting. `additionalMintCapacityAttoEth` is zero once the question ends, reporting starts or its admission policy rejects it; otherwise it returns available shared capacity, excluding existing question collateral. `attoSharesToAttoEth` and `attoEthToAttoShares` quote central settlement including fork recovery rights. The collateral quote projects holding fees through the effective price checkpoint. After the source book seals, active source claims quote zero current collateral; protected claims finalized in that source retain their ordinary quotes. `isEscalationResolved` recognizes inherited final outcomes and locally finalized reports. The settlement book tracks each question’s fee stream. An unreported question can continue paying fees after its calendar end until reporting starts. `initialReportingResponseWindow` returns the seconds between the first report and ordinary escalation game activation, and can be read before a game exists. Additional validated configuration and accounting getters: `questionId`, `universeId`, `initialEscalationGameDepositAttoRep`, `zoltar`, `parent`, `shareToken`, `repToken`, `priceFeed`, `openOracle`, `escalationGameFactory`, `escalationGame`, `questionData`, `questionForker`, `securityPoolFactory`, `settlementCollateralAttoEth`, `statoblastSecurityMultiplierBps`, `shareTokenSupplyAttoShares`, `lastSettlementSecurityPoolTime`, `systemState`, `securityPool`.',
	securityBoundary:
		'Price-sensitive withdrawal, commitment-increase, and liquidation calls depend on [A16 timely inclusion](./security-model.html#assumption-a16), [A21 REP and selected collateral behavior](./security-model.html#assumption-a21), [A19 observable correctable price](./security-model.html#assumption-a19), and [A06 lifecycle executors](./security-model.html#assumption-a06). User-initiated question ledger calls additionally depend on [A28 account authority](./security-model.html#assumption-a28).',
	readDeclarations: [
		{ name: 'requireCompleteSetMintOpen' },
		{
			name: 'attoSharesToAttoEth',
		},
		{
			name: 'attoEthToAttoShares',
		},
		{
			name: 'additionalMintCapacityAttoEth',
		},
		{
			name: 'isEscalationResolved',
		},
		{
			name: 'questionId',
		},
		{
			name: 'universeId',
		},
		{
			name: 'parent',
		},
		{
			name: 'shareToken',
		},
		{
			name: 'repToken',
		},
		{
			name: 'priceFeed',
		},
		{
			name: 'statoblastSecurityMultiplierBps',
		},
		{
			name: 'securityPool',
		},
	],
	readStorageDeclarations: [
		{
			name: 'initialReportingResponseWindow',
		},
		{
			name: 'initialEscalationGameDepositAttoRep',
		},
		{
			name: 'zoltar',
		},
		{
			name: 'openOracle',
		},
		{
			name: 'escalationGameFactory',
		},
		{
			name: 'escalationGame',
			sourcePath: 'solidity/contracts/statoblast/questions/QuestionLedger.sol',
		},
		{
			name: 'questionData',
		},
		{
			name: 'questionForker',
		},
		{
			name: 'securityPoolFactory',
		},
		{
			name: 'settlementCollateralAttoEth',
			sourcePath: 'solidity/contracts/statoblast/questions/QuestionLedger.sol',
		},
		{
			name: 'shareTokenSupplyAttoShares',
			sourcePath: 'solidity/contracts/statoblast/questions/QuestionLedger.sol',
		},
		{
			name: 'lastSettlementSecurityPoolTime',
			sourcePath: 'solidity/contracts/statoblast/questions/QuestionLedger.sol',
		},
		{
			name: 'systemState',
			sourcePath: 'solidity/contracts/statoblast/questions/QuestionLedger.sol',
		},
	],
	sourcePath: 'solidity/contracts/statoblast/questions/QuestionLedger.sol',
	interactions: [
		{
			call: '`initialize()`',
			caller: 'The SecurityPoolFactory only',
			effect: 'Fixes the opening escalation deposit from the universe REP supply; a fork child enters fork migration and records whether its security pool carries a fixed outcome for the question. Sets `lastSettlementSecurityPoolTime` to the security pool time of the ledger universe.',
			declarations: [
				{
					name: 'initialize',
				},
			],
			preconditions:
				'Called once, in the transaction that creates the clone and before the factory registers it; the shared implementation is already initialized and every clone binding read rejects it. A clone the factory did not create stays uninitialized and rejects minting, redemption, escalation deposits and every forker call (`Not initialized`).',
			signals: '`QuestionAccountingCheckpoint` with reason PoolInitialization, zero settlement collateral and share supply, before the factory emits `DeployQuestionLedger`.',
		},
		{
			call: '`initializeSettlement()`',
			caller: 'The canonical security pool',
			effect: 'Runs the first settlement synchronization after the security pool registers the ledger, in the transaction that creates it, and registers the question fee stream. A fork child whose universe has already forked then enters PoolForked.',
			declarations: [
				{
					name: 'initializeSettlement',
				},
			],
			preconditions: 'Caller is the security pool bound into this ledger clone, which has registered the ledger with settlement.',
			signals:
				'Usually none. `QuestionAccountingCheckpoint` with reason CollateralReconciliation only when the synchronized settlement differs from the PoolInitialization figures, as for a fork child whose universe already holds settlement for the question. Then `SystemStateSet` with PoolForked for a fork child whose universe has already forked, after the factory\u2019s `DeployQuestionLedger`.',
		},
		{
			call: '`refreshSecurityPoolFees()`',
			caller: 'Anyone',
			effect: 'Refreshes the question linear stream and settlement mirrors.',
			declarations: [
				{
					name: 'refreshSecurityPoolFees',
				},
			],
			preconditions: 'The security pool has registered the ledger.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`burnEscalationWinnerHaircut(amountAttoRep)`',
			caller: 'The active escalation game',
			effect: 'Burns the winning settlement haircut, ordinary surplus and terminal residual REP through Zoltar.',
			declarations: [
				{
					name: 'burnEscalationWinnerHaircut',
				},
			],
			preconditions: 'Caller matches the configured game; REP has already been transferred.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`applyCompleteSetMint(cash, minted, supply, collateral, timestamp)`',
			caller: 'The bound settlement module',
			effect: 'Applies the funded complete-set mint’s final supply, collateral and settlement-time snapshot and emits the complete-set mint accounting events.',
			declarations: [{ name: 'applyCompleteSetMint' }],
			preconditions: 'Operational unforked universe, reporting not started, question not ended and no inherited fork outcome. Settlement has updated backing and refreshed holding fees.',
			signals: 'CompleteSetCreated and QuestionAccountingCheckpoint.',
		},
		{
			call: '`mintCompleteSetShares(recipient, minted)`',
			caller: 'The bound settlement module',
			effect: 'Mints complete sets directly to the recipient, invoking its ERC-1155 callback after settlement has applied question accounting and funded complete-set mint fees.',
			declarations: [{ name: 'mintCompleteSetShares' }],
			preconditions: 'Settlement invokes this final step of its funded complete-set mint; the share token requires a positive mint amount and a valid recipient.',
			signals: 'Share-token mint events and recipient acceptance callback.',
		},
		{
			call: '`redeemCompleteSet(amountAttoShares)`',
			caller: 'A complete-set holder',
			effect: 'Burns complete sets and pays their current collateral entitlement. Released exposure becomes available to the security pool.',
			declarations: [
				{
					name: 'redeemCompleteSet',
				},
			],
			preconditions: 'Operational unforked universe; holder has all outcome shares. Collateral is paid at its execution-time value without a caller-supplied floor; worthless shares can be disposed of.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`redeemShares()`',
			caller: 'A winning-share holder',
			effect: 'Burns winning shares and pays their central collateral entitlement.',
			declarations: [
				{
					name: 'redeemShares',
				},
			],
			preconditions: 'Operational question with a final outcome; finalized claims retain their protected settlement path. Collateral is paid at its execution-time value without a caller-supplied floor.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`depositWalletRepToEscalationGame(outcome, maximumDepositAttoRep)`',
			caller: 'Any reporter',
			effect:
				'Transfers the accepted wallet REP from the caller into the escalation game, which moves it into separate reporter custody and appends its nominal deposit on the chosen outcome without minting reporter backing units; deploys and starts the game on the first deposit. This is the only wallet entry point into a game. Ordinary games burn each increase in the minimum outcome balance as it accrues; continuations do not.',
			declarations: [
				{
					name: 'depositWalletRepToEscalationGame',
				},
			],
			preconditions:
				'No inherited fixed outcome and universe unforked (`Forked`); question ledger operational (`Pool inactive`); without a game, the question has ended (`Question active`); the game is ordinary or a resumed continuation without a fixed outcome, its provisional resolution is `None`, the outcome is not `None`, the requested amount is at least the start bond, and the preview accepts a positive amount within the remaining threshold room, which may be one attoREP short to avoid a tie or below the start bond when it fills the threshold (`Invalid deposit preview`); the caller balance and allowance to this question ledger cover the accepted REP.',
			signals: '`EscalationGameSet` when the game is created, then REP `Transfer`, `DepositOnOutcome`, `EscalationSurplusBurned` when the ordinary minimum increases, and `NonDecisionReached` when the deposit reaches non-decision.',
		},
		{
			call: '`withdrawFromEscalationGame(outcome, depositIndexes)`',
			caller: 'Anyone, for one recorded depositor',
			effect: 'Settles the supplied local deposit indexes. Payout goes to the recorded owner; losing claims receive no REP.',
			declarations: [
				{
					name: 'withdrawFromEscalationGame',
				},
			],
			preconditions: 'Operational question and final outcome; unresolved parent claims follow the child settlement path.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`withdrawForkedEscalationDeposits(outcome, deposits)`',
			caller: 'Anyone, for one recorded depositor',
			effect:
				'Claims winning deposits the continuation carries from ancestor games without migrating every reporter. Each entry is a `CarriedDeposit { originGame, depositIndex }` naming the ancestor game that accepted the deposit and its index there on `outcome`; the game checks that `originGame` is in its `sourceGame` chain. Payouts go to the recorded owner.',
			declarations: [
				{
					name: 'withdrawForkedEscalationDeposits',
				},
			],
			preconditions: 'Operational finalized question; every entry names a carried, unconsumed deposit on the final outcome; one depositor per batch.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`updateSettlementCollateral()`',
			caller: 'Anyone',
			effect: 'Checkpoints central question fees and updates the local settlement mirror.',
			declarations: [
				{
					name: 'updateSettlementCollateral',
				},
			],
			preconditions: 'The security pool has registered the ledger.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`activateForkMode()`',
			caller: 'QuestionForker only',
			declarations: [
				{
					name: 'activateForkMode',
				},
			],
			effect: 'Freezes shared security pool accounting and marks the question forked.',
			preconditions: 'The central fork checks apply; its `QuestionForker` callers require that the question was not final before the fork; an inherited fixed outcome is final from its branch activation, so it does not enter fork mode.',
			signals: '`SystemStateSet` on the transition to forked, and none for a repeated call; relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`initializeForkedEscalationGame(startBondAttoRep, nonDecisionThresholdAttoRep, fixedQuestionOutcome, sourceGame)`',
			caller: 'QuestionForker only',
			declarations: [
				{
					name: 'initializeForkedEscalationGame',
				},
			],
			effect: 'Deploys a continuation of `sourceGame` with the inherited bond, threshold, start time and outcome, started with that game’s per-outcome carried totals and resolution balances. Sources export only live carry, which never contains spent deposits.',
			preconditions: 'No existing game.',
			signals: 'Relevant share, reporting or central accounting events; no standalone vault accounting.',
		},
		{
			call: '`activate()`',
			caller: '`QuestionForker` only',
			declarations: [
				{
					name: 'activate',
				},
			],
			effect:
				'Makes a prepared child ledger operational and, when it has a continuation game, resumes that game from the shared child branch activation timestamp, then refreshes security pool fee accounting. Until then, a child with a continuation game is not operational, which blocks complete-set minting and wallet reporting.',
			preconditions:
				'The forker activates only a prepared child ledger that has never been operational, once, after its inherited carry is installed and its game is registered as the reporter source; an origin ledger or an activated child, even after its universe forks, reverts with `Ledger already activated`. Resumption requires funded central reporter custody.',
			signals: '`SystemStateSet` with Operational; `ForkContinuationResumed` from a resumed game; central checkpoints and stream replacement when applicable',
		},
	],
}
