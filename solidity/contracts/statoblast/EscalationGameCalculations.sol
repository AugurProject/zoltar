// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { EscalationGameState } from './EscalationGameState.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { ISecurityPool } from './interfaces/ISecurityPool.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { ISecurityPoolForkCoordinator } from './interfaces/ISecurityPoolForkCoordinator.sol';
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

	/// @notice No finite deadline exists before start or while a fork continuation is paused.
	function getEscalationGameEndDate() public view returns (uint256 endTime) {
		if (startBondAttoRep == 0) return type(uint256).max;
		if (nonDecisionState == NonDecisionState.Local) return nonDecisionTimestamp;
		if (forkContinuation) {
			if (forkResumedAt == 0) return type(uint256).max;
			if (fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None) return _fixedQuestionEndDate();
			// A resumed continuation installed its inherited carry first, so its cache is current.
			int256 requiredElapsed = int256(cachedFinalityElapsed);
			uint256 curveEnd =
				requiredElapsed <= forkElapsedAtStart
					? forkResumedAt
					: forkResumedAt + uint256(requiredElapsed - forkElapsedAtStart);
			return curveEnd;
		}
		// The forward curve crossing binding capital is the only deadline: a leader change adds no time.
		return activationTime + cachedFinalityElapsed;
	}

	/// @dev Custody keeps the fork question's deadline; materialization must never restart it.
	function _fixedQuestionEndDate() private view returns (uint256) {
		(ISecurityPoolForkCoordinator clock, uint248 universe, uint48 finalAfter) = _fixedQuestionDeadline();
		return clock.nativeTimeForSecurityPoolTime(universe, finalAfter);
	}
	/// @dev Without a reporter or settlement deadline, the fork question is final after the branch anchor.
	function _fixedQuestionDeadline()
		private
		view
		returns (ISecurityPoolForkCoordinator clock, uint248 universe, uint48 finalAfter)
	{
		IQuestionLedger ledger = questionLedger();
		address authority = EscalationGameRepCustody.securityPool(address(ledger));
		clock = ISecurityPool(authority).forkController();
		universe = ledger.universeId();
		finalAfter = EscalationGameRepCustody.fixedQuestionFinalAfter(authority, universe, ledger.questionId());
		if (finalAfter == 0) finalAfter = clock.securityPoolTimeForNative(universe, 0);
	}

	/// @notice Exact last-open curve second for the current balances, independent of cached state.
	/// @dev Deposit delegates use this when the median changes, including the threshold plateau.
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

	function totalCostAttoRep() public view returns (uint256) {
		// Freeze the forward curve at the fork, read on the security pool clock that carries elapsed
		// time to child games, including before continuation resume. That clock counts a branch's
		// activation as its first second even when the universe forked before activating.
		uint256 timestamp = block.timestamp;
		if (_getUniverseForkTime() != 0) {
			IQuestionLedger ledger = questionLedger();
			ISecurityPoolForkCoordinator clock = ISecurityPool(EscalationGameRepCustody.securityPool(address(ledger))).forkController();
			uint248 universe = ledger.universeId();
			timestamp = clock.nativeTimeForSecurityPoolTime(universe, clock.securityPoolTime(universe));
		}
		int256 elapsed;
		if (forkContinuation) {
			elapsed = forkElapsedAtStart;
			if (forkResumedAt != 0 && timestamp > forkResumedAt) elapsed += int256(timestamp - forkResumedAt);
		} else elapsed = int256(timestamp) - int256(activationTime);
		if (elapsed <= 0) return 0;
		if (elapsed >= int256(ESCALATION_TIME_LENGTH)) return nonDecisionThresholdAttoRep;
		return computeIterativeAttritionCostAttoRep(uint256(elapsed));
	}

	// The attrition leader is provisional until getFinalQuestionResolution is non-None.
	function getQuestionResolution() public view returns (BinaryOutcomes.BinaryOutcome outcome) {
		outcome = EscalationGameMath.resolveQuestion(getOutcomeBalancesAttoRep(), totalCostAttoRep());
		if (fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None && block.timestamp > getEscalationGameEndDate())
			outcome = fixedQuestionOutcome;
		return outcome;
	}

	function getFinalQuestionResolution() public view returns (BinaryOutcomes.BinaryOutcome) {
		uint256 endDate = getEscalationGameEndDate();
		if (block.timestamp <= endDate) return BinaryOutcomes.BinaryOutcome.None;
		// A fork at the deadline interrupts finality, even when migration is initialized later.
		if (_getUniverseForkTime() != 0 && !_isFinalOnSecurityPoolClock(endDate))
			return BinaryOutcomes.BinaryOutcome.None;
		if (fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None) return fixedQuestionOutcome;
		return getQuestionResolution();
	}

	/// @dev Forked universes decide finality on the security pool clock the reporter and settlement
	/// ledgers seal with, so all three agree. A branch's activation is its first second of that clock,
	/// so a fork before activation still lets a deadline at the branch anchor (a fork question) finalize.
	function _isFinalOnSecurityPoolClock(uint256 endDate) private view returns (bool) {
		IQuestionLedger ledger = questionLedger();
		ISecurityPoolForkCoordinator clock = ISecurityPool(EscalationGameRepCustody.securityPool(address(ledger))).forkController();
		uint248 universe = ledger.universeId();
		return clock.securityPoolTime(universe) > clock.securityPoolTimeForNative(universe, uint48(endDate));
	}

	function _getUniverseForkTime() internal view returns (uint256) {
		IQuestionLedger ledger = questionLedger();
		return ledger.zoltar().getForkTime(ledger.universeId());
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
