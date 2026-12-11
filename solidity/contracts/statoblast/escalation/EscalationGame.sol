// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import {
	NonDecisionState,
	OutcomeState,
	ESCALATION_TIME_LENGTH,
	Deposit,
	OutcomeStateView,
	depositIdOf,
	MAX_DEPOSITS_PER_OUTCOME
} from './EscalationGameTypes.sol';
import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { Constants } from '../../Constants.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { IEscalationGameEvents, IEscalationGameCarrySource } from '../interfaces/IEscalationGame.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { SecurityPoolBoundClones } from '../libraries/SecurityPoolBoundClones.sol';
import { CheckedCast } from '../../CheckedCast.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from '../interfaces/ISecurityPoolForkCoordinator.sol';
import { Pagination } from '../../Pagination.sol';
import { ISecurityPoolReporterLedger } from '../interfaces/ISecurityPoolReporterLedger.sol';

/// @dev Deployed once by the factory, which clones it for every question ledger and starts each clone at creation.
contract EscalationGame is IEscalationGameEvents {
	// Storage and accounting state
	uint256 internal constant ACTIVATION_DELAY = Constants.FORK_RESPONSE_DELAY;
	// Every time below is security pool time (`ISecurityPoolForkCoordinator.securityPoolTime`), which pauses at
	// forks; a continuation shares its source game's timeline. The curve starts at `startTime`.
	uint256 public startTime;
	uint256 public nonDecisionThresholdAttoRep;
	uint256 public startBondAttoRep;
	uint256 internal lnRatioScaled;
	uint256 public nonDecisionTime;
	bool public forkContinuation;
	// A continuation takes deposits and has a deadline only once its ledger resumes it.
	bool public forkResumed;
	// The game this fork continuation continues, fixed when it starts; always zero in an ordinary game.
	// Carried deposits are read from games along this chain.
	address public sourceGame;
	OutcomeState[3] internal outcomeState;
	// Deposit id -> consumed by a claim or settlement in this game. Holds this game's own deposits
	// and, in a continuation, deposits carried from ancestor games.
	mapping(uint256 => bool) internal consumedDeposits;
	// Depositor -> original unconsumed local principal indexed by BinaryOutcome (Invalid, Yes, No).
	mapping(address => uint256[3]) internal localUnresolvedPrincipalByDepositor;

	// The game's REP is held by the reporter ledger (`getDisputeBackingAttoRep`); the game keeps no second escrow total.
	bool public winnerHaircutPaidByFork;
	BinaryOutcomes.BinaryOutcome public fixedQuestionOutcome;
	NonDecisionState public nonDecisionState;
	bool public ordinarySettlementInitialized;
	BinaryOutcomes.BinaryOutcome internal ordinarySettlementOutcome;
	uint256 public ordinaryWinningReserveAttoRep;
	// The curve second at which the current binding capital is crossed; the deadline is `startTime` plus it.
	uint256 internal cachedBindingCapitalAttoRep;
	uint256 internal cachedFinalityElapsed;

	function _escrowedRepOfDepositor(address depositor) internal view returns (uint256 amountAttoRep) {
		uint256[3] storage principal = localUnresolvedPrincipalByDepositor[depositor];
		if (ordinarySettlementInitialized) return principal[uint8(ordinarySettlementOutcome)];
		return principal[0] + principal[1] + principal[2];
	}

	function _isRetiredOrdinaryOutcome(uint8 outcomeIndex) internal view returns (bool) {
		return ordinarySettlementInitialized && outcomeIndex != uint8(ordinarySettlementOutcome);
	}

	// Bindings, authorization, and REP custody
	/// @dev Each game is a clone of one implementation that binds its question ledger and REP token as ABI words.
	uint256 private constant BINDING_WORDS = 2;
	/// @dev The factory that created the implementation; every clone shares this immutable.
	address internal immutable owner;

	/// @notice Times are security pool time.
	event GameStarted(uint256 startTime, uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep);
	event GameContinuedFromFork(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, uint256 startTime);
	/// @notice An assessed carried haircut already funded by the native fork; no burn occurs on this claim.
	event WinningHaircutPrepaid(BinaryOutcomes.BinaryOutcome indexed outcome, uint256 indexed depositId, uint256 assessedHaircutAttoRep);
	/// @notice A winning deposit was claimed. `depositId` names the game that accepted it, its outcome and its
	/// index there. burnAmountAttoRep is the REP actually burned by this claim, excluding prepaid haircuts.
	event ClaimDeposit(address indexed depositor, BinaryOutcomes.BinaryOutcome indexed outcome, uint256 indexed depositId, uint256 originalDepositAmountAttoRep, uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep, bool transferredRep);
	/// @notice A fork continuation released the escrow of its own deposit `depositId` on a losing outcome.
	event LosingDepositSettled(uint256 indexed depositId, address indexed depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep);
	event VaultEscrowUpdated(address indexed vault, uint256 disputeStakedRepByVaultAttoRep);
	event ForkContinuationResidualRepBurned(uint256 amountAttoRep);

	modifier onlyQuestionLedger() {
		require(msg.sender == address(questionLedger()), 'Only question ledger');
		_;
	}

	constructor() {
		// The factory, the only owner, creates this implementation.
		owner = msg.sender;
	}

	/// @notice The question ledger this game resolves. The shared implementation has none, so it cannot be used.
	function questionLedger() public view returns (IQuestionLedger) {
		return IQuestionLedger(payable(SecurityPoolBoundClones.boundAddress(0, BINDING_WORDS)));
	}

	function repToken() public view returns (ReputationToken) {
		return ReputationToken(SecurityPoolBoundClones.boundAddress(1, BINDING_WORDS));
	}

	function disputeStakedRepByVaultAttoRep(address vault) public view returns (uint256 amountAttoRep) {
		return _escrowedRepOfDepositor(vault);
	}

	/// @dev Reports `depositor`'s remaining local principal after `_consumeLocalDeposit` released one deposit.
	function _emitVaultEscrowUpdated(address depositor) internal {
		emit VaultEscrowUpdated(depositor, disputeStakedRepByVaultAttoRep(depositor));
	}

	function _transferRep(address receiver, uint256 amountAttoRep) internal {
		EscalationGameRepCustody.transfer(address(questionLedger()), receiver, amountAttoRep);
	}

	/// @dev Moves `amountAttoRep` from reporter custody to the question ledger, which burns it.
	function _burnRep(uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		IQuestionLedger ledger = questionLedger();
		EscalationGameRepCustody.transfer(address(ledger), address(ledger), amountAttoRep);
		ledger.burnEscalationWinnerHaircut(amountAttoRep);
	}

	/// @notice Actual game inventory, distinct from mutually exclusive nominal reporter principal.
	function getDisputeBackingAttoRep() public view returns (uint256) {
		return EscalationGameRepCustody.balance(address(questionLedger()));
	}

	// Curve pricing and finality
	// Attrition cost = startBondAttoRep * exp( ln(ratio) * t / T ) where ratio = nonDecisionThresholdAttoRep / startBondAttoRep.
	// Uses fixed-point with SCALE=1e6. ln(ratio) is cached at start to avoid recomputing it on every read.
	// Series iterate until convergence (max iterations: atanh=MAX_ATANH_ITERATIONS, exp=MAX_EXP_ITERATIONS). Guarantees:
	// - f(0) = startBondAttoRep, f(T) = nonDecisionThresholdAttoRep
	// - f(t) monotonic increasing for t in (0,T)
	// - f(t) <= nonDecisionThresholdAttoRep
	function computeIterativeAttritionCostAttoRep(uint256 timeSinceStart) public view returns (uint256) {
		return
			EscalationGameMath.computeIterativeAttritionCostAttoRep(startBondAttoRep, nonDecisionThresholdAttoRep, lnRatioScaled, timeSinceStart, ESCALATION_TIME_LENGTH);
	}

	function computeTimeSinceStartFromAttritionCostAttoRep(uint256 attritionCostAttoRep) public view returns (uint256) {
		if (attritionCostAttoRep <= startBondAttoRep) return 0;
		if (attritionCostAttoRep >= nonDecisionThresholdAttoRep) return ESCALATION_TIME_LENGTH;
		return _firstSecondAtCost(attritionCostAttoRep);
	}

	/// @notice The security pool time after which the question is final: the game's only deadline. None exists
	/// (`type(uint256).max`) before start or before a fork continuation resumes.
	function finalAfter() public view returns (uint256) {
		return _finalAfter(ISecurityPoolForkCoordinator(address(0)), 0);
	}

	/// @notice Display only: the native time at which `finalAfter` is reached if the universe does not fork first.
	function getEscalationGameEndDate() external view returns (uint256) {
		(ISecurityPoolForkCoordinator clock, uint248 universe) = _clock();
		uint256 deadline = _finalAfter(clock, universe);
		if (deadline == type(uint256).max) return deadline;
		return clock.nativeTimeForSecurityPoolTime(universe, CheckedCast.toUint48(deadline));
	}

	/// @dev `clock` is zero when the caller has not resolved it; only a fixed continuation reads it.
	function _finalAfter(ISecurityPoolForkCoordinator clock, uint248 universe) internal view returns (uint256) {
		if (startBondAttoRep == 0) return type(uint256).max;
		if (nonDecisionState == NonDecisionState.Local) return nonDecisionTime;
		if (forkContinuation) {
			if (!forkResumed) return type(uint256).max;
			// The fork coordinator keeps the fork question's deadline; materialization must never restart it.
			if (fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None) {
				if (address(clock) == address(0)) (clock, universe) = _clock();
				return clock.fixedQuestionFinalAfter(universe, questionLedger().questionId());
			}
		}
		// The forward curve crossing binding capital is the only deadline: a leader change adds no time.
		return startTime + cachedFinalityElapsed;
	}

	/// @dev Resolves the fork coordinator once: the question ledger, its security pool and the coordinator are
	/// each an external read.
	function _clock() internal view returns (ISecurityPoolForkCoordinator clock, uint248 universe) {
		IQuestionLedger ledger = questionLedger();
		clock = ISecurityPool(EscalationGameRepCustody.securityPool(address(ledger))).forkController();
		universe = ledger.universeId();
	}

	/// @notice Exact last-open curve second for the current balances, independent of cached state.
	/// @dev `_refreshCurveCrossing` uses this when the median changes, including the threshold plateau.
	function computeCurveFinalityElapsed() public view returns (uint256) {
		uint256 bindingCapital = getBindingCapitalAttoRep();
		if (bindingCapital < startBondAttoRep) return 0;
		if (bindingCapital >= nonDecisionThresholdAttoRep) return ESCALATION_TIME_LENGTH;
		return _firstSecondAtCost(bindingCapital + 1) - 1;
	}

	function _firstSecondAtCost(uint256 target) private view returns (uint256) {
		uint256 lower;
		uint256 upper = ESCALATION_TIME_LENGTH;
		while (upper - lower > 1) {
			uint256 middle = lower + (upper - lower) / 2;
			if (computeIterativeAttritionCostAttoRep(middle) < target) lower = middle;
			else upper = middle;
		}
		return upper;
	}

	/// @dev The curve stops with the security pool clock at a fork and resumes on the child's clock, which
	/// continues the same timeline.
	function totalCostAttoRep() public view returns (uint256) {
		(ISecurityPoolForkCoordinator clock, uint248 universe) = _clock();
		return _totalCostAt(clock.securityPoolTime(universe));
	}

	/// @dev Each external reader takes the security pool clock once and passes it down: a clock read crosses the
	/// question ledger, the security pool and the fork coordinator.
	function _totalCostAt(uint256 current) private view returns (uint256) {
		if (current <= startTime) return 0;
		uint256 elapsed = current - startTime;
		if (elapsed >= ESCALATION_TIME_LENGTH) return nonDecisionThresholdAttoRep;
		return computeIterativeAttritionCostAttoRep(elapsed);
	}

	// The attrition leader is provisional until getFinalQuestionResolution is non-None.
	function getQuestionResolution() public view returns (BinaryOutcomes.BinaryOutcome outcome) {
		(ISecurityPoolForkCoordinator clock, uint248 universe) = _clock();
		uint256 current = clock.securityPoolTime(universe);
		return
			_questionResolutionAt(current, fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None && current > _finalAfter(clock, universe));
	}

	function _questionResolutionAt(uint256 current, bool finalized) private view returns (BinaryOutcomes.BinaryOutcome) {
		// A fixed outcome replaces the curve leader only once its deadline passes.
		if (fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None && finalized) return fixedQuestionOutcome;
		return EscalationGameMath.resolveQuestion(getOutcomeBalancesAttoRep(), _totalCostAt(current));
	}

	/// @dev Final once the security pool clock passes `finalAfter`, the clock the reporter and settlement ledgers
	/// seal with, so all three agree; a fork stops that clock, so it interrupts finality at the deadline.
	function getFinalQuestionResolution() public view returns (BinaryOutcomes.BinaryOutcome) {
		(ISecurityPoolForkCoordinator clock, uint248 universe) = _clock();
		uint256 current = clock.securityPoolTime(universe);
		if (current <= _finalAfter(clock, universe)) return BinaryOutcomes.BinaryOutcome.None;
		return _questionResolutionAt(current, true);
	}

	function _getUniverseForkTime() internal view returns (uint256) {
		IQuestionLedger ledger = questionLedger();
		return ledger.zoltar().getForkTime(ledger.universeId());
	}

	function _strictStakeLeader() internal view returns (BinaryOutcomes.BinaryOutcome) {
		return
			EscalationGameMath.strictLeader(outcomeState[0].balanceAttoRep, outcomeState[1].balanceAttoRep, outcomeState[2].balanceAttoRep);
	}

	function hasReachedNonDecision() public view returns (bool) {
		if (startBondAttoRep == 0) return false;
		return EscalationGameMath.hasReachedNonDecision(getOutcomeBalancesAttoRep(), nonDecisionThresholdAttoRep);
	}

	function canTriggerOwnFork() public view returns (bool) {
		if (nonDecisionState == NonDecisionState.Local) return true;
		return
			nonDecisionState == NonDecisionState.InheritedThresholdTie &&
			fixedQuestionOutcome == BinaryOutcomes.BinaryOutcome.None;
	}

	function getBindingCapitalAttoRep() public view returns (uint256) {
		return EscalationGameMath.medianBalanceAttoRep(getOutcomeBalancesAttoRep());
	}

	/// @dev Ordinary claims partition one cumulative payout curve. Continuation claims, local or
	/// carried, pay the recorded deposit's principal and reward coordinates directly.
	function _computeWinningWithdrawal(uint8 outcomeIndex, uint256 depositAmountAttoRep, uint256 cumulativeAmountAttoRep) internal view returns (uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep) {
		uint256 bindingCapitalAttoRep = getBindingCapitalAttoRep();
		uint256 winningOutcomeBalanceAttoRep = outcomeState[outcomeIndex].balanceAttoRep;
		if (ordinarySettlementInitialized)
			return
				EscalationGameMath.computeOrdinaryWinningWithdrawal(depositAmountAttoRep, cumulativeAmountAttoRep, bindingCapitalAttoRep, winningOutcomeBalanceAttoRep);
		return
			EscalationGameMath.computeAllocatedWinningWithdrawal(depositAmountAttoRep, cumulativeAmountAttoRep, bindingCapitalAttoRep, winningOutcomeBalanceAttoRep);
	}

	function getOutcomeBalancesAttoRep() public view returns (uint256[3] memory balancesAttoRep) {
		balancesAttoRep[0] = outcomeState[0].balanceAttoRep;
		balancesAttoRep[1] = outcomeState[1].balanceAttoRep;
		balancesAttoRep[2] = outcomeState[2].balanceAttoRep;
	}

	// Deposits and inherited principal
	function getOutcomeState(BinaryOutcomes.BinaryOutcome outcome) external view returns (OutcomeStateView memory stateView) {
		if (outcome == BinaryOutcomes.BinaryOutcome.None) return stateView;
		uint8 outcomeIndex = uint8(outcome);
		OutcomeState storage state = outcomeState[outcomeIndex];
		stateView.balanceAttoRep = state.balanceAttoRep;
		stateView.inheritedUnresolvedTotalAttoRep = _getEffectiveInheritedUnresolvedTotalAttoRep(outcomeIndex, getFinalQuestionResolution());
		stateView.localUnresolvedTotalAttoRep =
			_isRetiredOrdinaryOutcome(outcomeIndex) ? 0 : state.localUnresolvedTotalAttoRep;
		stateView.depositCount = state.deposits.length;
	}

	/// @notice Per-outcome principal a fork continuation of this game inherits: carried plus local, unconsumed.
	function getCarryTotalsAttoRep() public view returns (uint256[3] memory carryTotalsAttoRep) {
		BinaryOutcomes.BinaryOutcome finalResolution = getFinalQuestionResolution();
		for (uint8 outcomeIndex = 0; outcomeIndex < 3; outcomeIndex++) {
			if (_isRetiredOrdinaryOutcome(outcomeIndex)) continue;
			carryTotalsAttoRep[outcomeIndex] =
				_getEffectiveInheritedUnresolvedTotalAttoRep(outcomeIndex, finalResolution) +
				outcomeState[outcomeIndex].localUnresolvedTotalAttoRep;
		}
	}

	/// @notice This game's own deposit `depositIndex` on `outcome`, as accepted; consumption is tracked by `isConsumed`.
	function getDeposit(BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex) external view returns (Deposit memory) {
		Deposit[] storage deposits = outcomeState[uint8(outcome)].deposits;
		require(depositIndex < deposits.length, 'Bad deposit index');
		return deposits[depositIndex];
	}

	/// @notice A page of this game's own deposits on `outcome`, in arrival order, as accepted.
	function getDeposits(BinaryOutcomes.BinaryOutcome outcome, uint256 startIndex, uint256 numberOfEntries) external view returns (Deposit[] memory page) {
		if (outcome == BinaryOutcomes.BinaryOutcome.None) return new Deposit[](0);
		Deposit[] storage deposits = outcomeState[uint8(outcome)].deposits;
		uint256 endIndex = Pagination.sliceEnd(startIndex, numberOfEntries, deposits.length);
		page = new Deposit[](endIndex - startIndex);
		for (uint256 index = startIndex; index < endIndex; index++) {
			page[index - startIndex] = deposits[index];
		}
	}

	function getDepositCount(BinaryOutcomes.BinaryOutcome outcome) external view returns (uint256) {
		if (outcome == BinaryOutcomes.BinaryOutcome.None) return 0;
		return outcomeState[uint8(outcome)].deposits.length;
	}

	/// @notice Whether a claim or settlement in this game consumed `depositId`, one of its own deposits or a carried one.
	/// @dev A losing deposit of a settled ordinary game is retired without being consumed.
	function isConsumed(uint256 depositId) external view returns (bool) {
		return consumedDeposits[depositId];
	}

	/// @dev Reads `originGame`'s deposit after proving this game carries it: `originGame` must be this
	/// continuation's source or a game that source continues, transitively. Only continuations have a
	/// source, so the walk stops at the first ordinary game. Every visited address was installed by the
	/// canonical forker, and their universes have forked, so the deposit lists read here are complete
	/// and immutable. Consumption is recorded here, so sibling continuations claim independently.
	function _consumeCarriedDeposit(uint8 outcomeIndex, address originGame, uint256 depositIndex) internal returns (Deposit memory deposit, uint256 depositId) {
		address game = sourceGame;
		while (game != originGame) {
			require(game != address(0), 'Not a carried game');
			game = IEscalationGameCarrySource(game).sourceGame();
		}
		require(originGame != address(0), 'Not a carried game');
		deposit = IEscalationGameCarrySource(originGame).getDeposit(BinaryOutcomes.BinaryOutcome(outcomeIndex), depositIndex);
		depositId = depositIdOf(originGame, outcomeIndex, depositIndex);
		require(!consumedDeposits[depositId], 'Deposit settled');
		consumedDeposits[depositId] = true;
		// Callers consume only the final winning outcome, whose effective inherited total is the stored total.
		OutcomeState storage state = outcomeState[outcomeIndex];
		require(deposit.amountAttoRep <= state.inheritedUnresolvedTotalAttoRep, 'Carried source low');
		state.inheritedUnresolvedTotalAttoRep -= deposit.amountAttoRep;
	}

	/// @dev Callers settle only after finality, so live fork exports never contain spent deposits.
	function _consumeLocalDeposit(uint8 outcomeIndex, uint256 depositIndex) internal returns (Deposit memory deposit, uint256 depositId) {
		OutcomeState storage state = outcomeState[outcomeIndex];
		require(depositIndex < state.deposits.length, 'Bad deposit index');
		deposit = state.deposits[depositIndex];
		depositId = depositIdOf(address(this), outcomeIndex, depositIndex);
		require(!consumedDeposits[depositId], 'Deposit settled');
		consumedDeposits[depositId] = true;
		state.localUnresolvedTotalAttoRep -= deposit.amountAttoRep;
		localUnresolvedPrincipalByDepositor[deposit.depositor][outcomeIndex] -= deposit.amountAttoRep;
	}

	function _getEffectiveInheritedUnresolvedTotalAttoRep(uint8 outcomeIndex, BinaryOutcomes.BinaryOutcome finalResolution) private view returns (uint256) {
		OutcomeState storage state = outcomeState[outcomeIndex];
		if (finalResolution != BinaryOutcomes.BinaryOutcome.None && uint8(finalResolution) != outcomeIndex) return 0;
		return state.inheritedUnresolvedTotalAttoRep;
	}

	// Deposit recording and fork continuation
	function _settleOrdinaryGame(bool releaseSurplus) internal returns (uint256) {
		require(!forkContinuation && nonDecisionState == NonDecisionState.None, 'Not ordinary settlement');
		address ledger = address(questionLedger());
		ISecurityPoolReporterLedger custody;
		if (!ordinarySettlementInitialized) {
			BinaryOutcomes.BinaryOutcome outcome = getFinalQuestionResolution();
			require(outcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
			uint256 winningPrincipal = outcomeState[uint8(outcome)].balanceAttoRep;
			(uint256 payout, uint256 burn) = EscalationGameMath.computeOrdinaryWinningWithdrawal(winningPrincipal, winningPrincipal, getBindingCapitalAttoRep(), winningPrincipal);
			ordinaryWinningReserveAttoRep = payout + burn;
			custody = EscalationGameRepCustody.ledger(ledger);
			require(EscalationGameRepCustody.balance(custody) >= ordinaryWinningReserveAttoRep, 'Winner reserve underfunded');
			ordinarySettlementOutcome = outcome;
			ordinarySettlementInitialized = true;
			emit OrdinarySettlementInitialized(outcome, winningPrincipal, ordinaryWinningReserveAttoRep);
		}
		if (!releaseSurplus) return 0;
		if (address(custody) == address(0)) custody = EscalationGameRepCustody.ledger(ledger);
		uint256 amount = EscalationGameRepCustody.balance(custody) - ordinaryWinningReserveAttoRep;
		if (amount == 0) return 0;
		EscalationGameRepCustody.transfer(custody, ledger, amount);
		IQuestionLedger(ledger).burnEscalationWinnerHaircut(amount);
		emit OrdinaryResidualRepBurned(amount);
		return amount;
	}

	/// @dev Copies the per-outcome carried principal and resolution balances of `sourceGame`, the game this fork
	/// continuation continues. The source's universe has forked, so its deposits, and those of every game it
	/// continues, are complete; claims read them from those games. The forker names the source from the security
	/// pool reporter ledger.
	function _installForkCarry() internal {
		address source = sourceGame;
		uint256[3] memory carryTotalsAttoRep = IEscalationGameCarrySource(source).getCarryTotalsAttoRep();
		uint256[3] memory resolutionBalancesAttoRep = IEscalationGameCarrySource(source).getOutcomeBalancesAttoRep();
		for (uint8 index = 0; index < 3; index++) {
			OutcomeState storage state = outcomeState[index];
			state.balanceAttoRep = resolutionBalancesAttoRep[index];
			state.inheritedUnresolvedTotalAttoRep = carryTotalsAttoRep[index];
		}
		// The refreshed cache is the inherited median; two balances reach the threshold exactly when it does.
		_refreshCurveCrossing();
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.InheritedThresholdTie;
			emit InheritedThresholdTie(source);
		}
	}

	/// @dev Records the deposit of `amountAttoRep` the question ledger already moved into the game for `depositor`
	/// on `outcome` and returns its deposit id. The question ledger previews this exact deposit earlier in the same
	/// call; the preview enforces the open game, its start bond, the room left and the tie trim.
	function _recordDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) internal returns (uint256 depositId) {
		address ledger = address(questionLedger());
		// Indexing outcomeState panics for None.
		require(outcomeState[uint8(outcome)].balanceAttoRep < nonDecisionThresholdAttoRep, 'Outcome full');
		uint256 minimumBefore = _minimumOutcomeBalance();
		// Continuations register before resuming. Ordinary games register on their first deposit.
		bool firstOrdinaryDeposit = !forkContinuation && !_hasLocalDeposits();
		depositId = _appendDeposit(depositor, outcome, amountAttoRep, expectedCumulativeRepAmountAttoRep);
		address authority = EscalationGameRepCustody.securityPool(ledger);
		// An accepted deposit leaves the question open, so the curve has not passed the median: its crossing, the new
		// deadline, is never before now. The reporter ledger still rejects an elapsed deadline.
		uint48 reporterFinalAfter = _reporterFinalAfter(finalAfter());
		if (firstOrdinaryDeposit) ISecurityPool(authority).registerReporterGame(address(this));
		EscalationGameRepCustody.receiveDeposit(authority, address(repToken()), amountAttoRep, reporterFinalAfter);
		// No token transfer or surplus burn runs until the new principal is credited.
		_accrueOrdinarySurplus(ledger, minimumBefore);
		ISecurityPool(authority).onQuestionFinalityChanged(reporterFinalAfter);
		IQuestionLedger(ledger).refreshSecurityPoolFees();
	}

	function _refreshCurveCrossing() private {
		uint256 binding = getBindingCapitalAttoRep();
		if (binding == cachedBindingCapitalAttoRep) return;
		cachedBindingCapitalAttoRep = binding;
		cachedFinalityElapsed = computeCurveFinalityElapsed();
	}

	function _appendDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) private returns (uint256 depositId) {
		uint8 outcomeIndex = uint8(outcome);
		OutcomeState storage selectedOutcomeState = outcomeState[outcomeIndex];
		selectedOutcomeState.balanceAttoRep = expectedCumulativeRepAmountAttoRep;
		_refreshCurveCrossing();
		localUnresolvedPrincipalByDepositor[depositor][outcomeIndex] += amountAttoRep;

		uint256 depositIndex = selectedOutcomeState.deposits.length;
		require(depositIndex < MAX_DEPOSITS_PER_OUTCOME, 'Deposit index high');
		depositId = depositIdOf(address(this), outcomeIndex, depositIndex);
		selectedOutcomeState.deposits.push(Deposit({depositor: depositor, amountAttoRep: amountAttoRep, cumulativeAmountAttoRep: expectedCumulativeRepAmountAttoRep}));
		selectedOutcomeState.localUnresolvedTotalAttoRep += amountAttoRep;

		emit DepositOnOutcome(depositor, outcome, amountAttoRep, depositIndex, expectedCumulativeRepAmountAttoRep, _escrowedRepOfDepositor(depositor));
		// The cache was refreshed after this balance write, so it is the current median.
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.Local;
			nonDecisionTime = EscalationGameRepCustody.securityPoolTime(address(questionLedger()));
			emit NonDecisionReached(nonDecisionTime);
		}
	}

	/// @dev In an ordinary game the minimum outcome balance is lost whichever outcome wins, so it is
	/// burned as it grows (#1824). Ordinary balances only rise, each deposit raises one outcome and every
	/// deposit runs this burn, so the minimum before the deposit is exactly what earlier deposits already
	/// burned. Fork continuations skip it: a fork-fixed outcome can win holding the minimum balance, and
	/// the other outcomes' escrow repays the principal the parent game already burned.
	function _accrueOrdinarySurplus(address ledger, uint256 minimumBefore) private {
		if (forkContinuation) return;
		uint256 minimumBalance = _minimumOutcomeBalance();
		uint256 amount = minimumBalance - minimumBefore;
		if (amount == 0) return;
		EscalationGameRepCustody.transfer(ledger, ledger, amount);
		IQuestionLedger(ledger).burnEscalationWinnerHaircut(amount);
		emit EscalationSurplusBurned(amount, minimumBalance);
	}

	function _hasLocalDeposits() private view returns (bool) {
		return
			outcomeState[0].deposits.length != 0 ||
			outcomeState[1].deposits.length != 0 ||
			outcomeState[2].deposits.length != 0;
	}

	function _minimumOutcomeBalance() private view returns (uint256 minimumBalance) {
		minimumBalance = outcomeState[0].balanceAttoRep;
		if (outcomeState[1].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[1].balanceAttoRep;
		if (outcomeState[2].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[2].balanceAttoRep;
	}

	/// @dev Resumes a paused fork-continuation game. The forker starts the continuation, with its carry, and resumes
	/// it in one transaction, and nothing moves the question's reporter escrow in between, so the inherited backing
	/// is still in custody. The ledger resumes only in an operational branch, whose clock already runs on the
	/// continued timeline.
	function _resumeFromFork() internal {
		require(forkContinuation, 'No fork mode');
		require(!forkResumed, 'Fork resumed');
		forkResumed = true;
		address ledger = address(questionLedger());
		(ISecurityPoolForkCoordinator clock, uint248 universe) = _clock();
		uint48 current = clock.securityPoolTime(universe);
		// A forked universe activates only a question already final there, and its reporter book is sealed: only a
		// live universe schedules an open deadline.
		if (_getUniverseForkTime() == 0) {
			uint256 deadline = _finalAfter(clock, universe);
			if (deadline >= current) EscalationGameRepCustody.scheduleFinality(ledger, _reporterFinalAfter(deadline));
		}
		IQuestionLedger(ledger).refreshSecurityPoolFees();
		emit ForkContinuationResumed(current);
	}

	/// @dev The reporter deadline is the game's `finalAfter`, passed in by callers that already read it, once a
	/// fixed outcome or a strict local leader can win; otherwise none is scheduled.
	function _reporterFinalAfter(uint256 gameFinalAfter) private view returns (uint48) {
		uint256 deadline;
		if (
			fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None ||
			(nonDecisionState == NonDecisionState.None && _strictStakeLeader() != BinaryOutcomes.BinaryOutcome.None)
		) deadline = gameFinalAfter;
		require(deadline <= type(uint48).max, 'Reporter finality time too high');
		return uint48(deadline);
	}

	// Settlement and claims
	function getLocalUnresolvedPrincipalByVaultAndOutcome(address vault, BinaryOutcomes.BinaryOutcome outcome) external view returns (uint256) {
		require(outcome != BinaryOutcomes.BinaryOutcome.None, 'No outcome');
		if (_isRetiredOrdinaryOutcome(uint8(outcome))) return 0;
		return localUnresolvedPrincipalByDepositor[vault][uint8(outcome)];
	}

	/// @notice Pays a winning claim of `originGame`'s deposit `depositIndex` on `outcome`, carried into this continuation.
	function claimCarriedDeposit(address originGame, BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex)
		external
		onlyQuestionLedger
		returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep)
	{
		BinaryOutcomes.BinaryOutcome questionResolution = getFinalQuestionResolution();
		require(questionResolution != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		require(outcome == questionResolution, 'Not winning outcome');
		uint8 outcomeIndex = uint8(outcome);
		(Deposit memory deposit, uint256 depositId) = _consumeCarriedDeposit(outcomeIndex, originGame, depositIndex);
		depositor = deposit.depositor;
		originalDepositAmountAttoRep = deposit.amountAttoRep;
		uint256 burnAmountAttoRep;
		(amountToWithdrawAttoRep, burnAmountAttoRep) = _computeWinningWithdrawal(outcomeIndex, deposit.amountAttoRep, deposit.cumulativeAmountAttoRep);
		_payCarriedClaim(depositor, amountToWithdrawAttoRep, burnAmountAttoRep);
		if (winnerHaircutPaidByFork) emit WinningHaircutPrepaid(outcome, depositId, burnAmountAttoRep);
		else _burnRep(burnAmountAttoRep);
		emit ClaimDeposit(depositor, outcome, depositId, originalDepositAmountAttoRep, amountToWithdrawAttoRep, winnerHaircutPaidByFork ? 0 : burnAmountAttoRep, true);
	}

	function claimLocalDeposit(uint256 depositIndex, BinaryOutcomes.BinaryOutcome outcome)
		public
		onlyQuestionLedger
		returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep)
	{
		require(nonDecisionState == NonDecisionState.None, 'Non-decision done');
		BinaryOutcomes.BinaryOutcome questionResolution = getFinalQuestionResolution();
		require(questionResolution != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		if (!forkContinuation) {
			// Settlement fixes the final resolution, which cannot change once an ordinary game is final.
			_settleOrdinaryGame(false);
			if (outcome != questionResolution) {
				Deposit[] storage deposits = outcomeState[uint8(outcome)].deposits;
				require(depositIndex < deposits.length, 'Bad deposit index');
				return (deposits[depositIndex].depositor, 0, deposits[depositIndex].amountAttoRep);
			}
		}
		if (outcome == questionResolution) return _claimDepositForWinning(depositIndex, outcome);
		(Deposit memory deposit, uint256 depositId) = _consumeLocalDeposit(uint8(outcome), depositIndex);
		emit LosingDepositSettled(depositId, deposit.depositor, outcome, deposit.amountAttoRep);
		_emitVaultEscrowUpdated(deposit.depositor);
		return (deposit.depositor, 0, deposit.amountAttoRep);
	}

	function sweepResidualRepToQuestionLedger() external {
		BinaryOutcomes.BinaryOutcome questionResolution = getFinalQuestionResolution();
		require(questionResolution != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		if (!forkContinuation) {
			require(_settleOrdinaryGame(true) > 0, 'No sweepable REP');
			return;
		}
		// A continuation never settles as an ordinary game, and once final only the
		// resolved outcome keeps its inherited principal.
		require(outcomeState[uint8(questionResolution)].inheritedUnresolvedTotalAttoRep + outcomeState[0].localUnresolvedTotalAttoRep + outcomeState[1].localUnresolvedTotalAttoRep + outcomeState[2].localUnresolvedTotalAttoRep == 0, 'Principal remains');
		// No principal remains, so all REP still in custody is inherited backing no claim can spend.
		uint256 amountAttoRep = getDisputeBackingAttoRep();
		require(amountAttoRep > 0, 'No sweepable REP');
		// Continuation backing predates every child-local owner class. Burning its
		// terminal residual prevents both late capture and ownerless stranding.
		_burnRep(amountAttoRep);
		emit ForkContinuationResidualRepBurned(amountAttoRep);
	}

	function settleOrdinaryGame() external {
		_settleOrdinaryGame(true);
	}

	/// @dev Ordinary games were settled by the caller, so their winning outcome is already fixed.
	function _claimDepositForWinning(uint256 depositIndex, BinaryOutcomes.BinaryOutcome outcome) private returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep) {
		(Deposit memory deposit, uint256 depositId) = _consumeLocalDeposit(uint8(outcome), depositIndex);
		depositor = deposit.depositor;
		originalDepositAmountAttoRep = deposit.amountAttoRep;
		uint256 burnAmountAttoRep;
		(amountToWithdrawAttoRep, burnAmountAttoRep) = _computeWinningWithdrawal(uint8(outcome), deposit.amountAttoRep, deposit.cumulativeAmountAttoRep);
		if (ordinarySettlementInitialized) ordinaryWinningReserveAttoRep -= amountToWithdrawAttoRep + burnAmountAttoRep;
		_emitVaultEscrowUpdated(depositor);
		_burnRep(burnAmountAttoRep);
		emit ClaimDeposit(depositor, outcome, depositId, originalDepositAmountAttoRep, amountToWithdrawAttoRep, burnAmountAttoRep, true);
		_transferRep(depositor, amountToWithdrawAttoRep);
	}

	/// @dev Pays a carried claim from custody, which must hold its payout and any haircut it burns;
	/// a prepaid haircut spends nothing.
	function _payCarriedClaim(address depositor, uint256 amountAttoRep, uint256 burnAmountAttoRep) private {
		// Losing local principal may already be settled while its tokens still fund this reward.
		ISecurityPoolReporterLedger custody = EscalationGameRepCustody.ledger(address(questionLedger()));
		require(EscalationGameRepCustody.balance(custody) >= amountAttoRep + (winnerHaircutPaidByFork ? 0 : burnAmountAttoRep), 'Escrow low');
		EscalationGameRepCustody.transfer(custody, depositor, amountAttoRep);
	}

	// Initialization and deposit entrypoints
	function start(uint256 _startBondAttoRep, uint256 _nonDecisionThresholdAttoRep) external {
		_initializeStartParams(_startBondAttoRep, _nonDecisionThresholdAttoRep);
		fixedQuestionOutcome = BinaryOutcomes.BinaryOutcome.None;
		startTime = EscalationGameRepCustody.securityPoolTime(address(questionLedger())) + ACTIVATION_DELAY;
		emit GameStarted(startTime, startBondAttoRep, nonDecisionThresholdAttoRep);
	}

	/// @notice Starts a fork continuation of `source`, the game it continues, and installs that game's carry in the same call.
	/// @dev The child's clock starts where the source universe's stopped, so the continuation keeps the source's start time.
	function startFromFork(uint256 _startBondAttoRep, uint256 _nonDecisionThresholdAttoRep, BinaryOutcomes.BinaryOutcome _fixedQuestionOutcome, bool _winnerHaircutPaidByFork, address source) external {
		_initializeStartParams(_startBondAttoRep, _nonDecisionThresholdAttoRep);
		require(source != address(0) && source != address(this), 'Bad source game');
		forkContinuation = true;
		startTime = EscalationGame(source).startTime();
		fixedQuestionOutcome = _fixedQuestionOutcome;
		winnerHaircutPaidByFork = _winnerHaircutPaidByFork;
		sourceGame = source;
		emit GameContinuedFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, startTime);
		_installForkCarry();
	}

	function resumeFromFork() external onlyQuestionLedger {
		_resumeFromFork();
	}

	function previewDepositOnOutcome(BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep) public view returns (uint256 acceptedAmountAttoRep, uint256 resultingCumulativeAmountAttoRep) {
		// One reason covers every rejection: the question ledger runs this preview inside its deposit after
		// reporting its own 'Forked' and 'Pool inactive' failures.
		// Deposits close once the curve passes the median and a provisional leader exists.
		require((!forkContinuation || (forkResumed && fixedQuestionOutcome == BinaryOutcomes.BinaryOutcome.None)) && _getUniverseForkTime() == 0 && outcome != BinaryOutcomes.BinaryOutcome.None && nonDecisionState == NonDecisionState.None && getQuestionResolution() == BinaryOutcomes.BinaryOutcome.None, 'Invalid deposit preview');
		require(amountAttoRep >= startBondAttoRep, 'Invalid deposit preview');
		// A full outcome has no room, so the math accepts nothing and the check below rejects it.
		(acceptedAmountAttoRep, resultingCumulativeAmountAttoRep) = EscalationGameMath.computeAcceptedDepositAmount(uint256(outcome), amountAttoRep, nonDecisionThresholdAttoRep, getOutcomeBalancesAttoRep());
		require(acceptedAmountAttoRep != 0, 'Invalid deposit preview');
	}

	function recordDepositFromQuestionLedger(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeAttoRep) external onlyQuestionLedger returns (uint256 depositId) {
		return _recordDeposit(depositor, outcome, amountAttoRep, expectedCumulativeAttoRep);
	}

	function _initializeStartParams(uint256 _startBondAttoRep, uint256 _nonDecisionThresholdAttoRep) private {
		if (owner != msg.sender) revert('Only owner');
		// Both start paths set a positive start bond, so a zero bond marks an unstarted game; the game refuses a
		// second start of either kind. Reading the bound ledger rejects the shared implementation.
		questionLedger();
		require(startBondAttoRep == 0 && _nonDecisionThresholdAttoRep > _startBondAttoRep && _startBondAttoRep > 0, 'Invalid game start');
		startBondAttoRep = _startBondAttoRep;
		nonDecisionThresholdAttoRep = _nonDecisionThresholdAttoRep;
		lnRatioScaled = EscalationGameMath.computeLnRatioScaled(_startBondAttoRep, _nonDecisionThresholdAttoRep);
	}
}
