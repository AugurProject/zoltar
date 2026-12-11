// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from '../../statoblast/libraries/BinaryOutcomes.sol';
import { EscalationGameMath } from '../../statoblast/escalation/EscalationGameMath.sol';

/// @dev Exposes the internal escalation math library so tests can call it directly.
contract EscalationGameMathHarness {
	function strictLeader(uint256[3] memory balances) external pure returns (BinaryOutcomes.BinaryOutcome) {
		return EscalationGameMath.strictLeader(balances[0], balances[1], balances[2]);
	}

	function computeIterativeAttritionCostAttoRep(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, uint256 lnRatioScaled, uint256 timeSinceStart, uint256 escalationTimeLength) external pure returns (uint256) {
		return
			EscalationGameMath.computeIterativeAttritionCostAttoRep(startBondAttoRep, nonDecisionThresholdAttoRep, lnRatioScaled, timeSinceStart, escalationTimeLength);
	}

	function computeAcceptedDepositAmount(uint256 outcomeIndex, uint256 requestedAmountAttoRep, uint256 nonDecisionThresholdAttoRep, uint256[3] memory balancesAttoRep) external pure returns (uint256 acceptedAmountAttoRep, uint256 newBalanceAttoRep) {
		return
			EscalationGameMath.computeAcceptedDepositAmount(outcomeIndex, requestedAmountAttoRep, nonDecisionThresholdAttoRep, balancesAttoRep);
	}

	function computeOrdinaryWinningWithdrawal(uint256 depositAmountAttoRep, uint256 cumulativeAmountAttoRep, uint256 bindingCapitalAttoRep, uint256 winningOutcomeBalanceAttoRep) external pure returns (uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep) {
		return
			EscalationGameMath.computeOrdinaryWinningWithdrawal(depositAmountAttoRep, cumulativeAmountAttoRep, bindingCapitalAttoRep, winningOutcomeBalanceAttoRep);
	}

	function computeAllocatedWinningWithdrawal(uint256 depositAmountAttoRep, uint256 cumulativeAmountAttoRep, uint256 bindingCapitalAttoRep, uint256 winningOutcomeBalanceAttoRep) external pure returns (uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep) {
		return
			EscalationGameMath.computeAllocatedWinningWithdrawal(depositAmountAttoRep, cumulativeAmountAttoRep, bindingCapitalAttoRep, winningOutcomeBalanceAttoRep);
	}

	function resolveQuestion(uint256[3] memory balancesAttoRep, uint256 currentTotalCostAttoRep) external pure returns (BinaryOutcomes.BinaryOutcome) {
		return EscalationGameMath.resolveQuestion(balancesAttoRep, currentTotalCostAttoRep);
	}

	function hasReachedNonDecision(uint256[3] memory balancesAttoRep, uint256 nonDecisionThresholdAttoRep) external pure returns (bool) {
		return EscalationGameMath.hasReachedNonDecision(balancesAttoRep, nonDecisionThresholdAttoRep);
	}

	function medianBalanceAttoRep(uint256[3] memory balancesAttoRep) external pure returns (uint256) {
		return EscalationGameMath.medianBalanceAttoRep(balancesAttoRep);
	}

	function computeLnRatioScaled(uint256 lowValue, uint256 highValue) external pure returns (uint256) {
		return EscalationGameMath.computeLnRatioScaled(lowValue, highValue);
	}
}
