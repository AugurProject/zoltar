// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';
import {
	EXCESS_REWARD_WINDOW_DIVISOR,
	LN2_SCALED,
	MAX_ATANH_ITERATIONS,
	MAX_EXP_ITERATIONS,
	SCALE
} from './EscalationGameTypes.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { Constants } from '../Constants.sol';

/// @dev Pure escalation math compiled into the game and its deposit delegate.
library EscalationGameMath {
	function computeIterativeAttritionCostAttoRep(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, uint256 lnRatioScaled, uint256 timeSinceStart, uint256 escalationTimeLength) internal pure returns (uint256) {
		require(timeSinceStart <= escalationTimeLength, 'Time too high');
		if (timeSinceStart == 0) return startBondAttoRep;
		if (timeSinceStart == escalationTimeLength) return nonDecisionThresholdAttoRep;
		uint256 exponent = (lnRatioScaled * timeSinceStart) / escalationTimeLength;
		uint256 exponentPow2 = exponent / LN2_SCALED;
		uint256 exponentRemainder = exponent - exponentPow2 * LN2_SCALED;
		uint256 expScaled = SCALE;
		uint256 term = exponentRemainder;
		expScaled += term;
		for (uint256 k = 2; k < MAX_EXP_ITERATIONS; ) {
			term = (term * exponentRemainder) / (k * SCALE);
			if (term == 0) break;
			expScaled += term;
			unchecked {
				++k;
			}
		}
		require(exponentPow2 < 235, 'Attrition exponent too large');
		expScaled <<= exponentPow2;
		uint256 cost = (startBondAttoRep * expScaled) / SCALE;
		return cost > nonDecisionThresholdAttoRep ? nonDecisionThresholdAttoRep : cost;
	}

	function computeAcceptedDepositAmount(uint256 outcomeIndex, uint256 requestedAmountAttoRep, uint256 nonDecisionThresholdAttoRep, uint256[3] memory balancesAttoRep) internal pure returns (uint256 acceptedAmountAttoRep, uint256 newBalanceAttoRep) {
		uint256 currentBalanceAttoRep = balancesAttoRep[outcomeIndex];
		uint256 roomAttoRep = nonDecisionThresholdAttoRep - currentBalanceAttoRep;
		acceptedAmountAttoRep = requestedAmountAttoRep > roomAttoRep ? roomAttoRep : requestedAmountAttoRep;
		newBalanceAttoRep = currentBalanceAttoRep + acceptedAmountAttoRep;
		// The caller requires the amount offered to meet the start bond, so a capped amount fills the
		// outcome. The tie trim below may then leave a start-bond report one attoREP under the bond.
		uint256 maxBalanceAttoRep = _maxOutcomeBalance(balancesAttoRep[0], balancesAttoRep[1], balancesAttoRep[2]);
		bool otherHasMax = _otherOutcomeHasBalance(outcomeIndex, balancesAttoRep[0], balancesAttoRep[1], balancesAttoRep[2], maxBalanceAttoRep);
		if (newBalanceAttoRep == maxBalanceAttoRep && otherHasMax && maxBalanceAttoRep < nonDecisionThresholdAttoRep) {
			acceptedAmountAttoRep -= 1;
			newBalanceAttoRep = currentBalanceAttoRep + acceptedAmountAttoRep;
		}
	}

	// Ordinary claims partition one immutable cumulative payout curve. The
	// differences telescope even when a reward window or haircut rounds down.
	function computeOrdinaryWinningWithdrawal(uint256 depositAmountAttoRep, uint256 cumulativeAmountAttoRep, uint256 bindingCapitalAttoRep, uint256 winningOutcomeBalanceAttoRep) internal pure returns (uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep) {
		uint256 start = cumulativeAmountAttoRep - depositAmountAttoRep;
		(uint256 payoutEnd, uint256 burnEnd) = computeAllocatedWinningWithdrawal(cumulativeAmountAttoRep, cumulativeAmountAttoRep, bindingCapitalAttoRep, winningOutcomeBalanceAttoRep);
		(uint256 payoutStart, uint256 burnStart) = computeAllocatedWinningWithdrawal(start, start, bindingCapitalAttoRep, winningOutcomeBalanceAttoRep);
		return (payoutEnd - payoutStart, burnEnd - burnStart);
	}

	function computeAllocatedWinningWithdrawal(uint256 depositAmountAttoRep, uint256 cumulativeAmountAttoRep, uint256 bindingCapitalAttoRep, uint256 winningOutcomeBalanceAttoRep) internal pure returns (uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep) {
		uint256 depositStartAttoRep = cumulativeAmountAttoRep - depositAmountAttoRep;
		uint256 rewardEligibleCapAttoRep = bindingCapitalAttoRep + bindingCapitalAttoRep / EXCESS_REWARD_WINDOW_DIVISOR;
		uint256 rewardEligiblePrincipalAttoRep =
			winningOutcomeBalanceAttoRep < rewardEligibleCapAttoRep
				? winningOutcomeBalanceAttoRep
				: rewardEligibleCapAttoRep;
		if (rewardEligiblePrincipalAttoRep == 0) {
			amountToWithdrawAttoRep = depositAmountAttoRep;
		} else {
			uint256 eligibleEndAttoRep =
				cumulativeAmountAttoRep < rewardEligibleCapAttoRep ? cumulativeAmountAttoRep : rewardEligibleCapAttoRep;
			uint256 rewardEligibleDepositAttoRep =
				eligibleEndAttoRep > depositStartAttoRep ? eligibleEndAttoRep - depositStartAttoRep : 0;
			uint256 rewardAttoRep =
				(rewardEligibleDepositAttoRep *
					((bindingCapitalAttoRep * Constants.ESCALATION_REWARD_NUMERATOR) /
						Constants.ESCALATION_PAYOUT_DENOMINATOR)) / rewardEligiblePrincipalAttoRep;
			burnAmountAttoRep =
				(rewardEligibleDepositAttoRep *
					((bindingCapitalAttoRep * Constants.ESCALATION_BURN_NUMERATOR) /
						Constants.ESCALATION_PAYOUT_DENOMINATOR)) / rewardEligiblePrincipalAttoRep;
			amountToWithdrawAttoRep = depositAmountAttoRep + rewardAttoRep;
		}
	}

	function resolveQuestion(uint256[3] memory balancesAttoRep, uint256 currentTotalCostAttoRep) internal pure returns (BinaryOutcomes.BinaryOutcome) {
		if (
			_countBalancesAtLeast(balancesAttoRep[0], balancesAttoRep[1], balancesAttoRep[2], currentTotalCostAttoRep) >= 2
		) {
			return BinaryOutcomes.BinaryOutcome.None;
		}
		if (balancesAttoRep[0] == 0 && balancesAttoRep[1] == 0 && balancesAttoRep[2] == 0) {
			return BinaryOutcomes.BinaryOutcome.Invalid;
		}
		return _getStrictLeaderOrNone(balancesAttoRep[0], balancesAttoRep[1], balancesAttoRep[2]);
	}

	function hasReachedNonDecision(uint256[3] memory balancesAttoRep, uint256 nonDecisionThresholdAttoRep) internal pure returns (bool) {
		return
			_countBalancesAtLeast(balancesAttoRep[0], balancesAttoRep[1], balancesAttoRep[2], nonDecisionThresholdAttoRep) >= 2;
	}

	function medianBalanceAttoRep(uint256[3] memory balancesAttoRep) internal pure returns (uint256 medianAttoRep) {
		uint256 invalidBalanceAttoRep = balancesAttoRep[0];
		uint256 yesBalanceAttoRep = balancesAttoRep[1];
		uint256 noBalanceAttoRep = balancesAttoRep[2];
		if (
			(invalidBalanceAttoRep >= yesBalanceAttoRep && invalidBalanceAttoRep <= noBalanceAttoRep) ||
			(invalidBalanceAttoRep >= noBalanceAttoRep && invalidBalanceAttoRep <= yesBalanceAttoRep)
		) return invalidBalanceAttoRep;
		if (
			(yesBalanceAttoRep >= invalidBalanceAttoRep && yesBalanceAttoRep <= noBalanceAttoRep) ||
			(yesBalanceAttoRep >= noBalanceAttoRep && yesBalanceAttoRep <= invalidBalanceAttoRep)
		) return yesBalanceAttoRep;
		return noBalanceAttoRep;
	}

	function computeLnRatioScaled(uint256 lowValue, uint256 highValue) internal pure returns (uint256) {
		require(lowValue != 0 && highValue >= lowValue, 'Invalid logarithm inputs');
		uint256 normalizedLow = lowValue;
		uint256 log2Count = 0;
		while (normalizedLow <= highValue / 2) {
			unchecked {
				normalizedLow *= 2;
				++log2Count;
			}
		}

		uint256 diff = highValue - normalizedLow;
		uint256 sum;
		if (highValue > type(uint256).max - normalizedLow) {
			// Scale both sides before summing a full-width ratio.
			diff /= 2;
			sum = highValue / 2 + normalizedLow / 2;
		} else sum = highValue + normalizedLow;
		uint256 z = Math.mulDiv(diff, SCALE, sum);
		if (z == 0) return log2Count * LN2_SCALED;
		return log2Count * LN2_SCALED + 2 * _computeAtanhScaled(z);
	}

	function _computeAtanhScaled(uint256 z) private pure returns (uint256 atanhScaled) {
		uint256 z2 = (z * z) / SCALE;
		uint256 term = z;
		atanhScaled = term;

		for (uint256 k = 1; k < MAX_ATANH_ITERATIONS; ) {
			term = (term * z2 * (2 * k - 1)) / ((2 * k + 1) * SCALE);
			if (term == 0) break;
			atanhScaled += term;
			unchecked {
				++k;
			}
		}
	}

	function _countBalancesAtLeast(uint256 invalidBalanceAttoRep, uint256 yesBalanceAttoRep, uint256 noBalanceAttoRep, uint256 threshold) private pure returns (uint8 count) {
		if (invalidBalanceAttoRep >= threshold) count += 1;
		if (yesBalanceAttoRep >= threshold) count += 1;
		if (noBalanceAttoRep >= threshold) count += 1;
	}

	function _maxOutcomeBalance(uint256 invalidBalanceAttoRep, uint256 yesBalanceAttoRep, uint256 noBalanceAttoRep) private pure returns (uint256 maximumBalanceAttoRep) {
		maximumBalanceAttoRep = invalidBalanceAttoRep;
		if (yesBalanceAttoRep > maximumBalanceAttoRep) maximumBalanceAttoRep = yesBalanceAttoRep;
		if (noBalanceAttoRep > maximumBalanceAttoRep) maximumBalanceAttoRep = noBalanceAttoRep;
	}

	function _otherOutcomeHasBalance(uint256 outcomeIndex, uint256 invalidBalanceAttoRep, uint256 yesBalanceAttoRep, uint256 noBalanceAttoRep, uint256 targetBalanceAttoRep) private pure returns (bool) {
		if (outcomeIndex == 0)
			return yesBalanceAttoRep == targetBalanceAttoRep || noBalanceAttoRep == targetBalanceAttoRep;
		if (outcomeIndex == 1)
			return invalidBalanceAttoRep == targetBalanceAttoRep || noBalanceAttoRep == targetBalanceAttoRep;
		return invalidBalanceAttoRep == targetBalanceAttoRep || yesBalanceAttoRep == targetBalanceAttoRep;
	}

	function _getStrictLeaderOrNone(uint256 invalidBalanceAttoRep, uint256 yesBalanceAttoRep, uint256 noBalanceAttoRep) private pure returns (BinaryOutcomes.BinaryOutcome) {
		if (invalidBalanceAttoRep > yesBalanceAttoRep && invalidBalanceAttoRep > noBalanceAttoRep)
			return BinaryOutcomes.BinaryOutcome.Invalid;
		if (yesBalanceAttoRep > invalidBalanceAttoRep && yesBalanceAttoRep > noBalanceAttoRep)
			return BinaryOutcomes.BinaryOutcome.Yes;
		if (noBalanceAttoRep > invalidBalanceAttoRep && noBalanceAttoRep > yesBalanceAttoRep)
			return BinaryOutcomes.BinaryOutcome.No;
		return BinaryOutcomes.BinaryOutcome.None;
	}
}
