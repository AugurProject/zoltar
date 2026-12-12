// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC20 } from '../../../IERC20.sol';
import { ISecurityPoolQuestionAdmissionPolicy } from '../../interfaces/ISecurityPoolQuestionAdmissionPolicy.sol';
import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

/// @dev Canonical static ABI layout appended to each security pool clone.
/// Getters read individual words; initialization decodes all fields with their exact types.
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
		ISecurityPoolQuestionAdmissionPolicy questionAdmissionPolicy;
		EconomicsConfig economics;
	}

	// Field order mirrors Config. Compiler-ABI-derived tests verify every accessor.
	enum Field {
		CollateralToken,
		MinimumReportCollateral,
		UniverseId,
		SecurityMultiplierBps,
		ReportPriorityFeeAttoEthPerGas,
		QuestionAdmissionPolicy,
		AnnualFeeBps,
		MinimumPurchaseFeeAttoEth,
		MinimumCommitmentAttoEth,
		MinimumOutcomeRate,
		PurchaseFeePeriod,
		ResolutionFeePeriod
	}
	uint256 internal constant WORDS = uint256(Field.ResolutionFeePeriod) + 1;

	function word(Field field) internal view returns (uint256) {
		return SecurityPoolBoundClones.word(uint256(field), WORDS);
	}
	function boundAddress(Field field) internal view returns (address) {
		return SecurityPoolBoundClones.boundAddress(uint256(field), WORDS);
	}
	function configuration() internal view returns (Config memory) {
		return abi.decode(SecurityPoolBoundClones.words(WORDS), (Config));
	}
}
