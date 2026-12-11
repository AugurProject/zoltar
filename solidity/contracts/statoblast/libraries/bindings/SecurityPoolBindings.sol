// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';
import { IERC20 } from '../../../IERC20.sol';
import { ISecurityPoolQuestionAdmissionPolicy } from '../../interfaces/ISecurityPoolQuestionAdmissionPolicy.sol';

/// @dev The pool's static configuration schema, shared by factory validation and clone readers.
library SecurityPoolBindings {
	struct OriginConfig {
		IERC20 collateralToken;
		uint256 minimumReportCollateral;
		uint248 universeId;
		uint256 securityMultiplierBps;
		uint256 reportPriorityFeeAttoEthPerGas;
	}
	/// @dev Each fee charges `annualFeeBps` on question principal: the holding fee while the
	/// question waits for reporting, `purchaseFeePeriod` of it at each purchase and
	/// `resolutionFeePeriod` of it once when reporting starts. Each period is also the time
	/// its fee vests over. Before rounding and the purchase-fee minimum, each stream vests at the
	/// holding rate for its charged principal; overlapping streams add their rates.
	struct EconomicsConfig {
		uint256 annualFeeBps;
		uint256 minimumPurchaseFeeAttoEth;
		uint256 minimumCommitmentAttoEth;
		uint256 minimumOutcomeRate;
		uint48 purchaseFeePeriod;
		uint48 resolutionFeePeriod;
	}
	struct Config {
		OriginConfig origin;
		ISecurityPoolQuestionAdmissionPolicy admissionPolicy;
		EconomicsConfig economics;
	}

	function encode(Config memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function encodedLength() internal pure returns (uint256) {
		return 12 * 32;
	}

	function decode(bytes memory bindings) internal pure returns (Config memory) {
		require(bindings.length == encodedLength(), 'Security pool configuration length invalid');
		return abi.decode(bindings, (Config));
	}

	function read() internal view returns (Config memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(encodedLength()), (Config));
	}
}
