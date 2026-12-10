// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { CheckedCast } from '../../CheckedCast.sol';
import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { EscalationGameState } from './EscalationGameState.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { ISecurityPoolForkCoordinator } from '../interfaces/ISecurityPoolForkCoordinator.sol';
import { ESCALATION_TIME_LENGTH, NonDecisionState } from './EscalationGameTypes.sol';

abstract contract EscalationGameCalculations is EscalationGameState {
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
	/// @dev `EscalationGameDeposits._refreshCurveCrossing` uses this when the median changes, including the threshold plateau.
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
}
