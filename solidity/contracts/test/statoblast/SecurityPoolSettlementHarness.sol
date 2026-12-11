// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolSettlement } from '../../statoblast/securityPool/settlement/SecurityPoolSettlement.sol';

/// @dev Isolated custody tests supply their own authenticated clock and funding.
contract SecurityPoolSettlementHarness is SecurityPoolSettlement {
	function mint(address pool, uint256 cash, uint48 timestamp) external onlySecurityPool returns (uint256 shares, Snapshot memory snapshot) {
		return _mint(pool, cash, timestamp);
	}
	function redeem(address pool, address recipient, uint256 shares, uint48 timestamp) external onlySecurityPool returns (uint256 cashAttoEth, Snapshot memory snapshot) {
		return _redeem(pool, recipient, shares, timestamp);
	}
	function checkpointQuestion(address pool, uint48 timestamp) external onlySecurityPool returns (Snapshot memory snapshot) {
		return _checkpointQuestion(pool, timestamp);
	}
	function replaceFeeStream(address pool, uint128 rateAttoEthPerSecond, uint48 end, uint48 timestamp) external onlySecurityPool returns (Snapshot memory snapshot) {
		return _replaceFeeStream(pool, rateAttoEthPerSecond, end, timestamp);
	}
	function scheduleFinality(address pool, uint48 finalAfter, uint48 timestamp, uint256 resolutionFeeNumerator) external onlySecurityPool returns (Snapshot memory snapshot, uint256 resolutionFeeAttoEth) {
		return _scheduleFinality(pool, finalAfter, timestamp, resolutionFeeNumerator);
	}
	function checkpointUniverse(uint248 universeId, uint48 timestamp) external onlySecurityPool returns (uint256 earnedFeesAttoEth, uint256 demandAttoEth) {
		return _checkpointUniverse(universeId, timestamp);
	}
	function setFeesEnabled(uint248 universeId, bool enabled, uint48 timestamp) external onlySecurityPool returns (uint256 earnedFeesAttoEth, uint256 demandAttoEth) {
		return _setFeesEnabled(universeId, enabled, timestamp);
	}
}
