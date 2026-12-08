import type { ContractReference } from './contract-reference-metadata.mts'
export const forkEscalationContractReferences: ContractReference[] = [
	{
		compiledAbiFingerprint: 'f8a0d86d00a51faf0b1a17877070aa0448a2e6adf68173a53a9eba0e15a2bbc3',
		name: 'EscalationGame',
		purpose: 'Escrows outcome REP, raises the running resolution cost, detects [non-decision](./glossary.html#non-decision-threshold), and settles local or carried deposits.',
		readAbiFingerprint: 'db4fda0ac6703402290129dd378e0da58da0829c95f005158f65409bfdace5df',
		readSurface:
			'Before start, `hasReachedNonDecision()` is false and `getEscalationGameEndDate()` returns `uint256.max` to indicate no finite deadline. A paused fork continuation uses the same deadline sentinel. Base getters are `questionLedger`, `repToken`, `activationTime`, `nonDecisionThresholdAttoRep`, `startBondAttoRep`, `nonDecisionTimestamp`, `nonDecisionState`, `forkContinuation`, `forkElapsedAtStart`, `forkResumedAt`, `fixedQuestionOutcome`, `sourceGame`, `disputeStakedRepByVaultAttoRep`, `totalDisputeStakedAttoRep`, `ordinarySettlementInitialized`, `ordinaryWinningReserveAttoRep`, and `winnerHaircutPaidByFork`. Ordinary settlement fixes the winner liability; losing local principal and escrow read as zero afterward, while the deposit records stay readable. The fallback accepts only the two signed deposit selectors delegated to `EscalationGameDepositDelegate`; other unknown selectors revert. Every game is bound to a security pool and holds REP in its reporter custody. Each game keeps its own deposits per outcome in arrival order; records are never edited, and consumption is recorded separately by deposit id (`game address << 96 | outcome << 88 | index`). A continuation stores the game it continues in `sourceGame`; an ordinary game’s is zero. Inherited claims read the deposit from the ancestor game that accepted it and pay its unchanged principal and reward interval, independently of ancestry depth or claim order. Local deposits are consumed only after finality, so live fork exports never contain spent deposits. `disputeStakedRepByVaultAttoRep` is nominal reporter principal, not collateral value. `getDisputeBackingAttoRep` returns actual game REP; inherited carry remains aggregate state until each deposit is claimed. Use `previewDepositOnOutcome`, `computeIterativeAttritionCostAttoRep`, `computeTimeSinceStartFromAttritionCostAttoRep`, `computeCurveFinalityElapsed`, `totalCostAttoRep`, `getEscalationGameEndDate`, `getQuestionResolution`, `getFinalQuestionResolution`, `hasReachedNonDecision`, `canTriggerOwnFork`, `getBindingCapitalAttoRep`, `getOutcomeBalancesAttoRep`, `getDeposit`, `getDeposits`, `getDepositCount`, `isConsumed`, `forkCarryInitialized`, `getOutcomeState`, `getCarryTotalsAttoRep`, `isForkCarryFundingComplete`, and `getLocalUnresolvedPrincipalByVaultAndOutcome` for calculations, lifecycle authorization, pages, carry state, and escrow. `getDeposits(outcome, start, count)` pages one outcome’s own deposits as accepted; `isConsumed(depositId)` reports consumption in this game, of its own or a carried deposit. A retired ordinary loser is not marked consumed. To claim carried deposits, page the winning outcome’s deposits in `sourceGame` and each game it continues, and skip those `isConsumed` reports for this game. Wallet reports and finalized withdrawals route through `QuestionLedger`; after an ordinary game starts, wallet-funded deposits use `depositRepOnOutcome`, `depositRepOnOutcomeWithPermit`, or `depositRepOnOutcomeWithAuthorization` and mint no pool backing units.',
		interactionNotes:
			'Rows marked "through `fallback()`" are not in the compiled ABI: the fallback forwards the signed deposit selectors to `EscalationGameDepositDelegate` by `delegatecall`, returning or reverting with the delegate output. Every other unknown selector reverts. A call restricted to the owning question ledger reverts with `Only question ledger` for any other caller, and `start` and `startFromFork` revert with `Only owner` for any caller except the factory that deployed the game. See [escalation deadlines and continuations](../explanation/escalation-game.html).',
		readDeclarations: [
			{
				name: 'previewDepositOnOutcome',
			},
			{
				name: 'disputeStakedRepByVaultAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameState.sol',
			},
			{
				name: 'getDisputeBackingAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameState.sol',
			},
			{
				name: 'computeIterativeAttritionCostAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'computeTimeSinceStartFromAttritionCostAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'computeCurveFinalityElapsed',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'totalCostAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'getEscalationGameEndDate',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'getQuestionResolution',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'getFinalQuestionResolution',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'hasReachedNonDecision',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'canTriggerOwnFork',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'getBindingCapitalAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'getOutcomeBalancesAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCalculations.sol',
			},
			{
				name: 'getDeposit',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'getDeposits',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'getDepositCount',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'isConsumed',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'forkCarryInitialized',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'getOutcomeState',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'getCarryTotalsAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'isForkCarryFundingComplete',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
			},
			{
				name: 'getLocalUnresolvedPrincipalByVaultAndOutcome',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameSettlement.sol',
			},
		],
		readStorageDeclarations: [
			{
				name: 'questionLedger',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameState.sol',
			},
			{
				name: 'repToken',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameState.sol',
			},
			{
				name: 'activationTime',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'nonDecisionThresholdAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'startBondAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'nonDecisionTimestamp',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'nonDecisionState',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'forkContinuation',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'forkElapsedAtStart',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'forkResumedAt',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'sourceGame',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'totalDisputeStakedAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'fixedQuestionOutcome',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'ordinarySettlementInitialized',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'ordinaryWinningReserveAttoRep',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
			{
				name: 'winnerHaircutPaidByFork',
				sourcePath: 'solidity/contracts/statoblast/EscalationGameStorage.sol',
			},
		],
		sourcePath: 'solidity/contracts/statoblast/EscalationGame.sol',
		interactions: [
			{
				call: '`start(startBondAttoRep, nonDecisionThresholdAttoRep)`',
				caller: 'Immutable owner, the `EscalationGameFactory`, only (`Only owner`), during the first report',
				effect:
					'Initializes a local game and sets activation three days after this call. The factory deploys the game in the same transaction, or starts the unstarted game that the permissionless `EscalationGameFactory.prepareEscalationGame(questionLedger)` deployed earlier at the same address; preparation never starts the clock. For ordinary question ledger games, the factory lowers an oversized configured bond to `nonDecisionThresholdAttoRep - 1` before this call.',
				declarations: [
					{
						name: 'start',
					},
				],
				preconditions: 'Game not already started, and `nonDecisionThresholdAttoRep > startBondAttoRep > 0` (`Invalid game start`).',
				signals: '`GameStarted`',
			},
			{
				call: '`startFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, elapsedAtFork, fixedQuestionOutcome, winnerHaircutPaidByFork, forkCarryInitialBackingAttoRep)`',
				caller: 'Immutable owner, the `EscalationGameFactory`, only (`Only owner`), during continuation deployment, including a game prepared earlier',
				effect: 'Initializes a continuation with inherited elapsed time, an optional fixed matching child outcome, and immutable fork-time escalation-haircut and backing accounting.',
				declarations: [
					{
						name: 'startFromFork',
					},
				],
				preconditions: 'Game not already started, and `nonDecisionThresholdAttoRep > startBondAttoRep > 0` (`Invalid game start`); `elapsedAtFork` is a signed number of seconds between minus three days and seven weeks, inclusive (`Invalid fork elapsed time`).',
				signals: '`GameContinuedFromFork`',
			},
			{
				call: '`resumeFromFork()`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				effect:
					'Resumes once carry funding is complete, anchored at the child branch activation timestamp shared by every inherited game. Without a fixed outcome, the deadline adds only remaining curve time; a fixed outcome follows its inherited security pool deadline, which is the branch activation itself when the current fork fixes that question. Late question materialization never moves the anchor. If the game is final and its universe has already forked again, resuming records the non-decision threshold as its settlement threshold so later migration cannot reduce payouts. Final resolution also checks whether a native fork stopped the universe’s security pool clock at or before that deadline. That clock counts a branch’s activation as its first second, so a deadline at the branch anchor, such as a fixed outcome’s, still finalizes when the universe forked before its branch activated.',
				declarations: [
					{
						name: 'resumeFromFork',
					},
				],
				preconditions:
					'Fork-continuation mode; not previously resumed; aggregate REP funding complete (`isForkCarryFundingComplete`). Funding stays incomplete until the inherited carry is initialized, even for empty history. When the canonical factory records nonzero initial backing, the live reporter balance must cover that actual escrow after source surplus and native fork burn. Without recorded initial backing, it must cover effective inherited unresolved principal plus local unresolved principal across all three outcomes.',
				signals: '`ForkContinuationResumed`',
			},
			{
				call: '`depositRepOnOutcome(outcome, maximumDepositAttoRep)`',
				caller: 'Any REP holder',
				effect: 'Transfers accepted REP from the caller into dispute escrow and appends its nominal deposit, without minting reporter backing units. Ordinary games burn each increase in the minimum outcome balance through the question ledger as it accrues. Continuations do not burn this ordinary surplus.',
				declarations: [
					{
						name: 'depositRepOnOutcome',
					},
				],
				preconditions:
					'Current game is ordinary or a resumed security pool continuation without a fixed outcome; provisional resolution `None`; question ledger operational; universe unforked; outcome non-`None`; caller allowance to this game covers the accepted REP; the requested amount is at least the start bond, and preview accepts a positive amount within the remaining threshold room, which may be one attoREP short to avoid a tie or below the start bond when it fills the threshold (`Invalid deposit preview`).',
				signals: 'REP `Transfer`, `DepositOnOutcome`, `EscalationSurplusBurned` when the ordinary minimum increases, and `NonDecisionReached` when the deposit reaches non-decision',
			},
			{
				call: '`depositRepOnOutcomeWithPermit(outcome, maximumDepositAttoRep, deadline, v, r, s)` through `fallback()`',
				caller: 'Any child-universe REP holder',
				effect: 'Calls the REP token `permit` for the previewed amount from the caller to this game, ignores a failed permit when the existing allowance already covers that amount, then performs the `depositRepOnOutcome` deposit.',
				declarations: [
					{
						kind: 'fallback-routed',
						name: 'depositRepOnOutcomeWithPermit',
						sourcePath: 'solidity/contracts/statoblast/EscalationGameDepositDelegate.sol',
					},
				],
				preconditions: 'The `depositRepOnOutcome` game, question ledger, and preview prerequisites; the question ledger universe is not genesis (`Genesis REP does not support permit`); the permit succeeds or the caller allowance to this game covers the previewed amount (`Game permit and allowance insufficient`).',
				signals: 'REP `Approval` when the permit succeeds, then the `depositRepOnOutcome` signals',
			},
			{
				call: '`depositRepOnOutcomeWithAuthorization(owner, outcome, maximumDepositAttoRep, validAfter, validBefore, nonce, v, r, s)` through `fallback()`',
				caller: "Anyone relaying the owner's ERC-3009 signature",
				effect: 'Pulls the previewed amount from `owner` to this game through the REP token `receiveWithAuthorization` and records the deposit for `owner`.',
				declarations: [
					{
						kind: 'fallback-routed',
						name: 'depositRepOnOutcomeWithAuthorization',
						sourcePath: 'solidity/contracts/statoblast/EscalationGameDepositDelegate.sol',
					},
				],
				preconditions:
					'The `depositRepOnOutcome` game, question ledger, and preview prerequisites; the question ledger universe is not genesis (`Genesis REP does not support authorization`); the signature authorizes the token nonce `keccak256(abi.encode(nonce, operationHash, owner))`, where `operationHash` is `keccak256(abi.encode(depositRepOnOutcomeWithAuthorization.selector, owner, questionLedger, universeId, questionId, outcome, maximumDepositAttoRep, previewedAmount))`.',
				signals: 'REP `AuthorizationUsed` and `Transfer`, `DepositOnOutcome`, `EscalationSurplusBurned` when the ordinary minimum increases, and `NonDecisionReached` when the deposit reaches non-decision',
			},
			{
				call: '`recordDepositFromQuestionLedger(depositor, outcome, amountAttoRep, expectedCumulativeAttoRep)`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				effect: 'Appends the nominal deposit and returns its deposit id. In ordinary games, it burns any increase in the minimum outcome balance the same way as `depositRepOnOutcome`; only the new report\u2019s retained contribution receives collateral credit. Continuations burn no ordinary surplus.',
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
						sourcePath: 'solidity/contracts/statoblast/EscalationGameSettlement.sol',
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
				call: '`initializeForkCarry(sourceGame)`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				declarations: [
					{
						name: 'initializeForkCarry',
						sourcePath: 'solidity/contracts/statoblast/EscalationGameCarry.sol',
					},
				],
				effect:
					'Records `sourceGame` and copies its per-outcome carried principal (`getCarryTotalsAttoRep()`) and resolution balances (`getOutcomeBalancesAttoRep()`) in one call. The inherited backing becomes the whole dispute escrow. Two or more threshold-full inherited balances set `nonDecisionState` to `InheritedThresholdTie` without creating a local timestamp. Deposits are not copied: claims read them from the games that accepted them.',
				preconditions: 'Fork-continuation mode (`No fork mode`); carry not yet initialized (`Carry initialized`); `sourceGame` is neither zero nor this game (`Bad source game`).',
				signals: '`InheritedThresholdTie` when the copied balances meet the non-decision threshold',
			},
			{
				call: '`claimCarriedDeposit(originGame, outcome, depositIndex)`',
				caller: 'Owning `QuestionLedger` only (`Only question ledger`)',
				declarations: [
					{
						name: 'claimCarriedDeposit',
						sourcePath: 'solidity/contracts/statoblast/EscalationGameSettlement.sol',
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
						sourcePath: 'solidity/contracts/statoblast/EscalationGameSettlement.sol',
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
						sourcePath: 'solidity/contracts/statoblast/EscalationGameSettlement.sol',
					},
				],
				preconditions:
					'Final outcome and positive releasable surplus (`No sweepable REP` for an ordinary no-op), or terminal continuation escrow needing reconciliation even when custody is exactly exhausted. Ordinary settlement preserves all unclaimed winning liabilities. Continuations require no effective unresolved principal and, after retiring inherited aggregate escrow, no remaining local stake or vault escrow.',
				signals: '`OrdinarySettlementInitialized` if first ordinary settlement, then `OrdinaryResidualRepBurned`; `ForkContinuationResidualRepBurned` only for positive continuation residual REP. Zero-token continuation reconciliation emits no burn event.',
			},
		],
	},
]
