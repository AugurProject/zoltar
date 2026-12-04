// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Math } from '../statoblast/openOracle/openzeppelin/contracts/utils/math/Math.sol';

library TwoWayConstantProductMath {
	uint256 internal constant BPS_DENOMINATOR = 10_000;

	function quoteExactInput(uint256 reserveIn, uint256 reserveOut, uint256 amountIn, uint256 feeBps) internal pure returns (uint256 amountOut) {
		require(reserveIn > 0 && reserveOut > 0, 'Empty reserves');
		require(amountIn > 0, 'Input is zero');
		require(feeBps < BPS_DENOMINATOR, 'Invalid fee');
		uint256 factor = BPS_DENOMINATOR - feeBps;
		uint256 maximum = type(uint256).max;
		if (amountIn <= maximum / factor && reserveIn <= maximum / BPS_DENOMINATOR) {
			uint256 adjusted = amountIn * factor;
			uint256 scaledReserve = reserveIn * BPS_DENOMINATOR;
			if (adjusted <= maximum - scaledReserve) {
				amountOut = Math.mulDiv(reserveOut, adjusted, scaledReserve + adjusted);
				require(amountOut > 0, 'Insufficient output');
				return amountOut;
			}
		}
		uint256 low;
		uint256 high = reserveOut - 1;
		while (low < high) {
			uint256 midpoint = low + (high - low) / 2 + 1;
			if (_canBuy(reserveIn, reserveOut, amountIn, midpoint, factor)) low = midpoint;
			else high = midpoint - 1;
		}
		require(low > 0, 'Insufficient output');
		return low;
	}

	function quoteExactOutput(uint256 reserveIn, uint256 reserveOut, uint256 amountOut, uint256 feeBps) internal pure returns (uint256 amountIn) {
		require(reserveIn > 0 && reserveOut > 0, 'Empty reserves');
		require(amountOut > 0 && amountOut < reserveOut, 'Invalid output');
		require(feeBps < BPS_DENOMINATOR, 'Invalid fee');
		uint256 factor = BPS_DENOMINATOR - feeBps;
		uint256 remaining = reserveOut - amountOut;
		uint256 maximum = type(uint256).max;
		require(_canBuy(reserveIn, reserveOut, maximum, amountOut, factor), 'Swap input exceeds uint256');
		if (reserveIn <= maximum / BPS_DENOMINATOR && remaining <= maximum / factor)
			return Math.mulDiv(reserveIn * BPS_DENOMINATOR, amountOut, remaining * factor, Math.Rounding.Ceil);
		uint256 low = 1;
		uint256 high = maximum;
		while (low < high) {
			uint256 midpoint = low + (high - low) / 2;
			if (_canBuy(reserveIn, reserveOut, midpoint, amountOut, factor)) high = midpoint;
			else low = midpoint + 1;
		}
		return low;
	}

	/// @dev Compare B*x*q <= a*(B-fee)*(y-q) exactly, including full-word inputs.
	function _canBuy(uint256 x, uint256 y, uint256 a, uint256 q, uint256 factor) private pure returns (bool) {
		(uint256 leftTop, uint256 leftHigh, uint256 leftLow) = _scaledProduct(x, q, BPS_DENOMINATOR);
		(uint256 rightTop, uint256 rightHigh, uint256 rightLow) = _scaledProduct(a, y - q, factor);
		if (leftTop != rightTop) return leftTop < rightTop;
		if (leftHigh != rightHigh) return leftHigh < rightHigh;
		return leftLow <= rightLow;
	}

	/// @dev A 512-bit product times a factor <= 10,000 needs at most 526 bits.
	function _scaledProduct(uint256 a, uint256 b, uint256 factor) private pure returns (uint256 top, uint256 high, uint256 low) {
		(uint256 productHigh, uint256 productLow) = Math.mul512(a, b);
		(uint256 carry, uint256 bottom) = Math.mul512(productLow, factor);
		(top, high) = Math.mul512(productHigh, factor);
		unchecked {
			uint256 sum = high + carry;
			if (sum < high) top++;
			return (top, sum, bottom);
		}
	}

	function proportionalDeposit(uint256 yesReserve, uint256 noReserve, uint256 maxYes, uint256 maxNo) internal pure returns (uint256 yesUsed, uint256 noUsed) {
		require(yesReserve > 0 && noReserve > 0, 'Empty reserves');
		if (_productAtMost(maxYes, noReserve, maxNo, yesReserve)) {
			noUsed = Math.mulDiv(maxYes, noReserve, yesReserve);
			return (maxYes, noUsed);
		}
		yesUsed = Math.mulDiv(maxNo, yesReserve, noReserve);
		noUsed = maxNo;
	}

	function conditionalYesBps(uint256 yesReserve, uint256 noReserve) internal pure returns (uint256) {
		require(yesReserve > 0 || noReserve > 0, 'Empty reserves');
		return _ratioOfSum(BPS_DENOMINATOR, noReserve, yesReserve);
	}

	function initialLiquidityAmounts(uint256 completeSets, uint256 conditionalYesBpsValue) internal pure returns (uint256 yesAmount, uint256 noAmount) {
		require(conditionalYesBpsValue > 0 && conditionalYesBpsValue < BPS_DENOMINATOR, 'Invalid initial price');
		if (conditionalYesBpsValue >= 5_000) {
			noAmount = completeSets;
			yesAmount = Math.mulDiv(completeSets, BPS_DENOMINATOR - conditionalYesBpsValue, conditionalYesBpsValue);
		} else {
			yesAmount = completeSets;
			noAmount = Math.mulDiv(completeSets, conditionalYesBpsValue, BPS_DENOMINATOR - conditionalYesBpsValue);
		}
		require(yesAmount > 0 && noAmount > 0, 'Initial reserves round to zero');
	}

	function _ratioOfSum(uint256 scale, uint256 numeratorPart, uint256 otherPart) private pure returns (uint256) {
		if (otherPart <= type(uint256).max - numeratorPart)
			return Math.mulDiv(scale, numeratorPart, otherPart + numeratorPart);

		// The denominator has 257 bits. The quotient is bounded by `scale`, so an exact
		// binary search can compare 512-bit products without narrowing the denominator.
		uint256 low;
		uint256 high = scale;
		while (low < high) {
			uint256 midpoint = low + (high - low) / 2 + 1;
			if (_productOfSumAtMost(midpoint, otherPart, numeratorPart, scale, numeratorPart)) low = midpoint;
			else high = midpoint - 1;
		}
		return low;
	}

	function _productOfSumAtMost(uint256 multiplier, uint256 first, uint256 second, uint256 rightMultiplier, uint256 rightValue) private pure returns (bool) {
		(uint256 firstHigh, uint256 firstLow) = Math.mul512(multiplier, first);
		(uint256 secondHigh, uint256 secondLow) = Math.mul512(multiplier, second);
		(uint256 rightHigh, uint256 rightLow) = Math.mul512(rightMultiplier, rightValue);
		unchecked {
			uint256 lowSum = firstLow + secondLow;
			uint256 carry = lowSum < firstLow ? 1 : 0;
			uint256 highWithoutCarry = firstHigh + secondHigh;
			if (highWithoutCarry < firstHigh) return false;
			uint256 highSum = highWithoutCarry + carry;
			if (highSum < highWithoutCarry) return false;
			return highSum < rightHigh || (highSum == rightHigh && lowSum <= rightLow);
		}
	}

	function _productAtMost(uint256 leftA, uint256 leftB, uint256 rightA, uint256 rightB) private pure returns (bool) {
		(uint256 leftHigh, uint256 leftLow) = Math.mul512(leftA, leftB);
		(uint256 rightHigh, uint256 rightLow) = Math.mul512(rightA, rightB);
		return leftHigh < rightHigh || (leftHigh == rightHigh && leftLow <= rightLow);
	}
}
