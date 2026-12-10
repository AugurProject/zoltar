import type { ContractReference } from './contract-reference-metadata.mts'
export const forkEscalationContractReferences: ContractReference[] = [
	{
		compiledAbiFingerprint: '155a0709604c08c5871c1ffbf11c87d6a4f2f6d11588f307037893bc9253545d',
		name: 'EscalationGame',
		purpose: 'Escrows outcome REP, raises the running resolution cost, detects [non-decision](./glossary.html#non-decision-threshold), and settles local or carried deposits.',
		readAbiFingerprint: 'cb66b4eb6e0c0a475eb05239d9bd1ce2d2cbf5ad0b1d420e71042987f7dd127e',
		readSurface:
			'Every game is an EIP-1167 clone of `EscalationGameFactory.escalationGameImplementation` bound to its question ledger and REP token, and the factory starts it in the call that creates it. Every game time is security pool time, the fork coordinator’s `securityPoolTime(universe)`, which stops at the universe’s native fork; a continuation keeps its source game’s `startTime` on that shared timeline. `finalAfter()` is the deadline the game, the reporter ledger and settlement all use: the question is final once security pool time passes it. `getEscalationGameEndDate()` converts it to an estimated native time for display only. A paused fork continuation has no finite deadline: both return `uint256.max`. Base getters are `questionLedger`, `repToken`, `startTime`, `nonDecisionThresholdAttoRep`, `startBondAttoRep`, `nonDecisionTime`, `nonDecisionState`, `forkContinuation`, `forkResumed`, `fixedQuestionOutcome`, `sourceGame`, `disputeStakedRepByVaultAttoRep`, `ordinarySettlementInitialized`, `ordinaryWinningReserveAttoRep`, and `winnerHaircutPaidByFork`. Ordinary settlement fixes the winner liability; losing local principal and escrow read as zero afterward, while the deposit records stay readable. The game has no fallback, so unknown selectors revert. Every game is bound to a security pool and holds REP in its reporter custody. Each game keeps its own deposits per outcome in arrival order; records are never edited, and consumption is recorded separately by deposit id (`game address << 96 | outcome << 88 | index`). A continuation stores the game it continues in `sourceGame`; an ordinary game’s is zero. Inherited claims read the deposit from the ancestor game that accepted it and pay its unchanged principal and reward interval, independently of ancestry depth or claim order. Local deposits are consumed only after finality, so live fork exports never contain spent deposits. `disputeStakedRepByVaultAttoRep` is nominal reporter principal, not collateral value. `getDisputeBackingAttoRep` returns actual game REP, the game’s only escrow total: the game keeps no second count beside its reporter custody. Inherited carry remains aggregate state until each deposit is claimed. Use `previewDepositOnOutcome`, `computeIterativeAttritionCostAttoRep`, `computeTimeSinceStartFromAttritionCostAttoRep`, `computeCurveFinalityElapsed`, `totalCostAttoRep`, `finalAfter`, `getEscalationGameEndDate`, `getQuestionResolution`, `getFinalQuestionResolution`, `hasReachedNonDecision`, `canTriggerOwnFork`, `getBindingCapitalAttoRep`, `getOutcomeBalancesAttoRep`, `getDeposit`, `getDeposits`, `getDepositCount`, `isConsumed`, `getOutcomeState`, `getCarryTotalsAttoRep`, and `getLocalUnresolvedPrincipalByVaultAndOutcome` for calculations, lifecycle authorization, pages, carry state, and escrow. `getDeposits(outcome, start, count)` pages one outcome’s own deposits as accepted; `isConsumed(depositId)` reports consumption in this game, of its own or a carried deposit. A retired ordinary loser is not marked consumed. To claim carried deposits, page the winning outcome’s deposits in `sourceGame` and each game it continues, and skip those `isConsumed` reports for this game. Wallet reports, including every later deposit into a started game, and finalized withdrawals route through `QuestionLedger` and mint no pool backing units.',
		interactionNotes:
			'A call restricted to the owning question ledger reverts with `Only question ledger` for any other caller, and `start` and `startFromFork` revert with `Only owner` for any caller except the factory that deployed the game. See [escalation deadlines and continuations](../explanation/escalation-game.html).',
		readDeclarations: [
			{
				name: 'previewDepositOnOutcome',
			},
			{
				name: 'disputeStakedRepByVaultAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameState.sol',
			},
			{
				name: 'getDisputeBackingAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameState.sol',
			},
			{
				name: 'computeIterativeAttritionCostAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'computeTimeSinceStartFromAttritionCostAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'computeCurveFinalityElapsed',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'totalCostAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'finalAfter',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'getEscalationGameEndDate',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'getQuestionResolution',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'getFinalQuestionResolution',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'hasReachedNonDecision',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'canTriggerOwnFork',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'getBindingCapitalAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'getOutcomeBalancesAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCalculations.sol',
			},
			{
				name: 'getDeposit',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCarry.sol',
			},
			{
				name: 'getDeposits',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCarry.sol',
			},
			{
				name: 'getDepositCount',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCarry.sol',
			},
			{
				name: 'isConsumed',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCarry.sol',
			},
			{
				name: 'getOutcomeState',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCarry.sol',
			},
			{
				name: 'getCarryTotalsAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameCarry.sol',
			},
			{
				name: 'getLocalUnresolvedPrincipalByVaultAndOutcome',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameSettlement.sol',
			},
			{
				name: 'questionLedger',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameState.sol',
			},
			{
				name: 'repToken',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameState.sol',
			},
		],
		readStorageDeclarations: [
			{
				name: 'startTime',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'nonDecisionThresholdAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'startBondAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'nonDecisionTime',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'nonDecisionState',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'forkContinuation',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'forkResumed',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'sourceGame',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'fixedQuestionOutcome',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'ordinarySettlementInitialized',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'ordinaryWinningReserveAttoRep',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
			{
				name: 'winnerHaircutPaidByFork',
				sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameStorage.sol',
			},
		],
		sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGame.sol',
		interactions: [
			{
				call: '`start(startBondAttoRep, nonDecisionThresholdAttoRep)`',
				caller: 'Immutable owner, the `EscalationGameFactory`, only (`Only owner`), during the first report',
				effect: 'Initializes a local game and sets activation three days after this call. The factory deploys the game clone and starts it in the same call. For ordinary question ledger games, the factory lowers an oversized configured bond to `nonDecisionThresholdAttoRep - 1` before this call.',
				declarations: [
					{
						name: 'start',
					},
				],
				preconditions: 'Game not already started, and `nonDecisionThresholdAttoRep > startBondAttoRep > 0` (`Invalid game start`).',
				signals: '`GameStarted`',
			},
			{
				call: '`startFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, fixedQuestionOutcome, winnerHaircutPaidByFork, source)`',
				caller: 'Immutable owner, the `EscalationGameFactory`, only (`Only owner`), during continuation deployment',
				effect:
					'Initializes a continuation of `source` with its `startTime`, so the child clock, which starts where the source universe’s stopped, continues the same curve; an optional fixed matching child outcome and immutable fork-time escalation-haircut accounting, and installs the carry in the same call: it records `source` and copies its per-outcome carried principal (`getCarryTotalsAttoRep()`) and resolution balances (`getOutcomeBalancesAttoRep()`). The inherited backing stays in the question’s reporter custody, which every payout reads. Two or more threshold-full inherited balances set `nonDecisionState` to `InheritedThresholdTie` without creating a local timestamp. Deposits are not copied: claims read them from the games that accepted them.',
				declarations: [
					{
						name: 'startFromFork',
					},
				],
				preconditions: 'Game not already started, and `nonDecisionThresholdAttoRep > startBondAttoRep > 0` (`Invalid game start`); `source` is neither zero nor this game (`Bad source game`).',
				signals: '`GameContinuedFromFork`, and `InheritedThresholdTie` when the copied balances meet the non-decision threshold',
			},
			{
				call: '`resumeFromFork()`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				effect:
					'Resumes the paused continuation, which opens its deadline and deposits. The ledger resumes only in an operational branch, whose security pool clock already continues the source’s timeline, so without a fixed outcome the deadline adds only remaining curve time, and late question materialization never moves it. A fixed outcome follows its inherited security pool deadline, which is the branch’s inherited time when the current fork fixes that question. Resuming schedules that deadline with the reporter ledger unless it has already passed. Final resolution reads the same clock, which stops at a native fork, so a fork at or before the deadline interrupts finality. Activation starts a branch’s clock one second past its inherited time, so a deadline at the inherited time, such as a fixed outcome’s, still finalizes when the universe forked before its branch activated.',
				declarations: [
					{
						name: 'resumeFromFork',
					},
				],
				preconditions: 'Fork-continuation mode (`No fork mode`); not previously resumed (`Fork resumed`). The question forker starts the continuation with its carry and resumes it in one transaction, and nothing moves the question’s reporter escrow in between, so the inherited backing is still in custody.',
				signals: '`ForkContinuationResumed`',
			},
			{
				call: '`recordDepositFromQuestionLedger(depositor, outcome, amountAttoRep, expectedCumulativeAttoRep)`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				effect: 'Appends the nominal deposit and returns its deposit id. In ordinary games, it burns any increase in the minimum outcome balance through the question ledger as it accrues; only the new report\u2019s retained contribution receives collateral credit. Continuations burn no ordinary surplus.',
				declarations: [
					{
						name: 'recordDepositFromQuestionLedger',
					},
				],
				preconditions: 'The `previewDepositOnOutcome` prerequisites: the question ledger previews the same deposit earlier in the call and records exactly the quoted amount and cumulative balance. The outcome is below the threshold (`Outcome full`).',
				signals: '`DepositOnOutcome`, `EscalationSurplusBurned` when the ordinary minimum increases, and `NonDecisionReached` when the deposit reaches non-decision',
			},
			{
				call: '`claimLocalDeposit(depositIndex, outcome)`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				declarations: [
					{
						name: 'claimLocalDeposit',
						sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameSettlement.sol',
					},
				],
				effect:
					'Settles one local deposit after resolution. An ordinary first claim freezes the winning liability but leaves terminal surplus for an explicit `settleOrdinaryGame()` or `sweepResidualRepToQuestionLedger()` call; ordinary losers retire together and a valid losing index returns zero repeatedly. A winner consumes its reserved payout and burn and pays the immutable depositor. Continuation losers still consume their individual escrow.',
				preconditions:
					'Explicit non-decision state is `None`; game final; valid local deposit index, unsettled unless it is a retired ordinary loser. The calling question ledger requires a non-`None` supplied outcome (`No outcome`), which selects the deposit\u2019s side, and a final question outcome, which it reads from the game\u2019s `getFinalQuestionResolution()`.',
				signals:
					'`OrdinarySettlementInitialized` on first ordinary settlement. Winners and continuation losers emit `VaultEscrowUpdated`; continuation losers also emit `LosingDepositSettled`, and winners emit `ClaimDeposit`, whose burn amount records only REP burned by that claim, and positive payout or burn signals. Retired ordinary losers emit no per-deposit settlement event.',
			},
			{
				call: '`claimCarriedDeposit(originGame, outcome, depositIndex)`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				declarations: [
					{
						name: 'claimCarriedDeposit',
						sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameSettlement.sol',
					},
				],
				effect:
					'Walks from `sourceGame` through each game’s own `sourceGame` until it reaches `originGame`, reads that game’s deposit `depositIndex` on `outcome`, marks its deposit id consumed in this game, transfers any positive winning payout, and burns the positive escalation haircut unless the fork already paid it. Sibling continuations of one source keep separate consumption records.',
				preconditions:
					'Game final (`Question not final`); supplied outcome is the final outcome (`Not winning outcome`); `originGame` is `sourceGame` or a game reached by following `sourceGame` links, including the first game that was not carried (`Not a carried game`); the index exists there (`Bad deposit index`); the deposit is not yet consumed in this game (`Deposit settled`); its amount is within the outcome’s unclaimed inherited principal (`Carried source low`); custody holds the payout and any haircut it releases (`Escrow low`).',
				signals: '`ClaimDeposit` with `transferredRep = true` and the actual claim burn; `WinningHaircutPrepaid` records the assessed haircut when the fork already paid it. REP payout `Transfer` and escalation-haircut burn signals occur only when positive',
			},
			{
				call: '`settleOrdinaryGame()`',
				caller: 'Anyone',
				declarations: [
					{
						name: 'settleOrdinaryGame',
						sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameSettlement.sol',
					},
				],
				effect:
					'Freezes the final outcome, reserves the cumulative winning payout and burn liability, and retires all losing local escrow without visiting deposits. Each later winning claim subtracts its payout and burn from that reserve. Burns terminal REP above the reserve; the ordinary minimum-outcome surplus was already burned as deposits arrived. A repeated call with no surplus succeeds. See [reporter liability invariant](./invariants.html#escalation).',
				preconditions: 'Ordinary game, not a fork continuation, with `nonDecisionState = None` and a final outcome. Game REP must cover the initial winner reserve (`Winner reserve underfunded`).',
				signals: '`OrdinarySettlementInitialized` once; `OrdinaryResidualRepBurned` and REP `Transfer` only when surplus is positive',
			},
			{
				call: '`sweepResidualRepToQuestionLedger()`',
				caller: 'Anyone',
				effect: 'Applies ordinary winner-reserve settlement when applicable. Sends terminal surplus through the question ledger to burn it, with no credit to capital owners.',
				declarations: [
					{
						name: 'sweepResidualRepToQuestionLedger',
						sourcePath: 'solidity/contracts/statoblast/escalation/EscalationGameSettlement.sol',
					},
				],
				preconditions:
					'Final outcome and positive releasable surplus (`No sweepable REP` for an ordinary no-op), or terminal continuation escrow needing reconciliation even when custody is exactly exhausted. Ordinary settlement preserves all unclaimed winning liabilities. Continuations require no effective unresolved principal and, after retiring inherited aggregate escrow, no remaining local stake or vault escrow.',
				signals: '`OrdinarySettlementInitialized` if first ordinary settlement, then `OrdinaryResidualRepBurned`; `ForkContinuationResidualRepBurned` only for positive continuation residual REP. Zero-token continuation reconciliation emits no burn event.',
			},
		],
	},
]
