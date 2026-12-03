// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { DecimalStrings } from './DecimalStrings.sol';

library ScalarOutcomes {
	uint256 internal constant DECIMALS = 18;

	/// @param payout The answer's second payout numerator, which positions it on the scalar range.
	function getScalarOutcomeName(uint256 payout, string memory unit, uint256 numTicks, int256 minValue, int256 maxValue) internal pure returns (string memory) {
		// Callers pass a stored scalar question (`numTicks > 0`, `maxValue > minValue`) and a
		// well-formed payout (`payout <= numTicks`), so `minValue + scalarValueU` stays within
		// `[minValue, maxValue]` and two's-complement addition is exact.
		uint256 diffU;
		unchecked {
			diffU = uint256(maxValue) - uint256(minValue);
		}
		// floor(payout * diffU / numTicks) split as diffU = q * numTicks + r. Since
		// payout <= numTicks, q * payout <= diffU and remainderProduct < numTicks ** 2 <= 2 ** 240.
		uint256 remainderProduct = (diffU % numTicks) * payout;
		uint256 scalarValueU = (diffU / numTicks) * payout + remainderProduct / numTicks;
		int256 scalarValue;
		unchecked {
			scalarValue = int256(uint256(minValue) + scalarValueU);
		}
		string memory label = intToDecimalString(scalarValue, DECIMALS);
		if (bytes(unit).length != 0) label = string.concat(label, ' ', unit);
		// Ticks closer together than one 18-decimal unit can floor to the same
		// displayed value. Name every such inexact tick by its index so distinct
		// answers never share a label; exact values are already unique.
		if (diffU < numTicks && remainderProduct % numTicks != 0) {
			label = string.concat(label, ' (tick ', DecimalStrings.toString(payout), ' of ', DecimalStrings.toString(numTicks), ')');
		}
		return label;
	}

	function absoluteInt256(int256 value) internal pure returns (uint256) {
		if (value >= 0) return uint256(value);
		unchecked {
			return uint256(-(value + 1)) + 1;
		}
	}

	function intToDecimalString(int256 value, uint256 decimals) internal pure returns (string memory) {
		bool isNegative = value < 0;
		uint256 absoluteValue = absoluteInt256(value);
		uint256 base = 10 ** decimals;
		uint256 integerPart = absoluteValue / base;
		uint256 fractionalPart = absoluteValue % base;
		string memory integerString = DecimalStrings.toString(integerPart);
		if (fractionalPart == 0) return isNegative ? string.concat('-', integerString) : integerString;
		// Strip trailing zeros before padding; fractionalPart is nonzero and below 10 ** decimals, so width stays positive.
		uint256 width = decimals;
		while (fractionalPart % 10 == 0) {
			fractionalPart /= 10;
			width--;
		}
		string memory result = string.concat(integerString, '.', zeroPadLeft(DecimalStrings.toString(fractionalPart), width));
		return isNegative ? string.concat('-', result) : result;
	}

	function zeroPadLeft(string memory value, uint256 totalLength) internal pure returns (string memory) {
		bytes memory valueBytes = bytes(value);
		if (valueBytes.length >= totalLength) return value;
		bytes memory padded = new bytes(totalLength);
		uint256 paddingLength = totalLength - valueBytes.length;
		for (uint256 index = 0; index < paddingLength; index++) {
			padded[index] = bytes1('0');
		}
		for (uint256 index = 0; index < valueBytes.length; index++) {
			padded[paddingLength + index] = valueBytes[index];
		}
		return string(padded);
	}
}
