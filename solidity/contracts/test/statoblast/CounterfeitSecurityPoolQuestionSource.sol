// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolReporterLedger } from '../../statoblast/securityPool/reporting/SecurityPoolReporterLedger.sol';

/// @dev Attacker-controlled source pool, factory, security pool, fork coordinator and reporter ledger in one
/// contract. It reports itself canonical and returns a real pool as its new child.
contract CounterfeitSecurityPoolQuestionSource {
	uint248 public immutable universeId;
	address private immutable victim;
	constructor(uint248 sourceUniverse, address victimPool) {
		universeId = sourceUniverse;
		victim = victimPool;
	}
	function securityPoolFactory() external view returns (address) {
		return address(this);
	}
	/// @dev It is the question's ledger in its own universe and has none in the target.
	function getQuestionLedger(address, uint256, uint248 requestedUniverseId) external view returns (address) {
		return requestedUniverseId == universeId ? address(this) : address(0);
	}
	function originUniverseId() external view returns (uint248) {
		return universeId;
	}
	function securityPoolOf(address) external view returns (address) {
		return address(this);
	}
	function forkController() external view returns (address) {
		return address(this);
	}
	function ensureReady(uint248) external {}
	function reporters() external view returns (address) {
		return address(this);
	}
	function checkpoint(uint248) external {}
	function question(uint248, uint256) external pure returns (SecurityPoolReporterLedger.Question memory, bool) {}
	function questionId() external pure returns (uint256) {
		return 0;
	}
	function shareToken() external view returns (address) {
		return address(this);
	}
	function statoblastSecurityMultiplierBps() external pure returns (uint256) {
		return 0;
	}
	function deployChildQuestionLedger(address, uint248) external view returns (address) {
		return victim;
	}
	function registerChildQuestionLedger(address) external {}
}
