// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Constants } from '../Constants.sol';
import { ESCALATION_TIME_LENGTH } from '../statoblast/escalation/EscalationGameTypes.sol';
import { EscalationGameStorage } from '../statoblast/escalation/EscalationGameStorage.sol';

/// @dev Exposes the library and internal constants whose agreement or ordering several safety properties depend on (#1479).
contract ConstantsCouplingHarness is EscalationGameStorage {
	struct Coupling {
		uint256 forkResponseDelay;
		uint256 activationDelay;
		uint256 escalationTimeLength;
		uint256 minimumForkBurnDivisor;
		uint256 rewardNumerator;
		uint256 burnNumerator;
		uint256 payoutDenominator;
	}

	function coupling() external pure returns (Coupling memory) {
		return
			Coupling(Constants.FORK_RESPONSE_DELAY, ACTIVATION_DELAY, ESCALATION_TIME_LENGTH, Constants.MINIMUM_FORK_BURN_DIVISOR, Constants.ESCALATION_REWARD_NUMERATOR, Constants.ESCALATION_BURN_NUMERATOR, Constants.ESCALATION_PAYOUT_DENOMINATOR);
	}
}
