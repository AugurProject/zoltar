// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Math } from '../openOracle/openzeppelin/contracts/utils/math/Math.sol';

library SecurityPoolUtils {
	// fees
	uint256 constant PRICE_PRECISION = 1e18;
	uint256 constant BPS_DENOMINATOR = 10_000;
	uint256 constant MINIMUM_SECURITY_MULTIPLIER_BPS = 10_500;

	function calculateInitialEscalationDepositAttoRep(uint256 theoreticalSupplyAttoRep) internal pure returns (uint256) {
		uint256 supplyBasedDepositAttoRep = theoreticalSupplyAttoRep / 10_000_000;
		return supplyBasedDepositAttoRep < 1e18 ? 1e18 : supplyBasedDepositAttoRep;
	}

	/// @dev The escalation non-decision threshold: half of the universe's fork threshold, rounded up.
	function nonDecisionThresholdAttoRep(uint256 forkThresholdAttoRep) internal pure returns (uint256) {
		return forkThresholdAttoRep / 2 + (forkThresholdAttoRep % 2);
	}

	/// @dev The repair auction's REP price grid: the smallest REP amount per lot whose required
	/// collateral `rep * BPS_DENOMINATOR / multiplier` stays whole, i.e. `multiplier / gcd(multiplier, BPS_DENOMINATOR)`.
	function repairRepGrid(uint256 securityMultiplierBps) internal pure returns (uint256) {
		uint256 a = securityMultiplierBps;
		uint256 b = BPS_DENOMINATOR;
		while (b != 0) (a, b) = (b, a % b);
		return securityMultiplierBps / a;
	}

	/// @dev `amount`'s share of a cumulative position moving from `fromPosition` to `toPosition` out of `total`.
	/// Differences of cumulative floors conserve every unit across partial claims;
	/// flooring each claim independently would leave rounding dust unallocated.
	function cumulativeShare(uint256 amount, uint256 fromPosition, uint256 toPosition, uint256 total) internal pure returns (uint256) {
		return Math.mulDiv(amount, toPosition, total) - Math.mulDiv(amount, fromPosition, total);
	}
}
