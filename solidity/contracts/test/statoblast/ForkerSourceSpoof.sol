// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev Test-only adversary. One contract answers as the source pool, its factory,
/// its security pool, fork coordinator and reporter ledger, and names a real pool as the "child".
contract ForkerSourceSpoof {
	uint248 public immutable universeId;
	address public immutable victim;

	struct ReporterQuestion {
		uint256 balanceAttoRep;
		address sourceGame;
		uint48 finalAfter;
		bool winnerHaircutPaidByFork;
	}

	constructor(uint248 forkedUniverseId, address victimPool) {
		universeId = forkedUniverseId;
		victim = victimPool;
	}

	// Source pool surface.
	function securityPoolFactory() external view returns (address) {
		return address(this);
	}
	function questionId() external pure returns (uint256) {
		return 0;
	}
	function escalationGame() external pure returns (address) {
		return address(0);
	}
	function shareToken() external pure returns (address) {
		return address(0);
	}
	function statoblastSecurityMultiplierBps() external pure returns (uint256) {
		return 0;
	}

	// Factory surface.
	function getQuestionLedger(address, uint256, uint248 requestedUniverseId) external view returns (address) {
		return requestedUniverseId == universeId ? address(this) : address(0);
	}
	function securityPoolOf(address) external view returns (address) {
		return address(this);
	}
	function deployChildQuestionLedger(address, uint248) external view returns (address) {
		return victim;
	}

	// Security pool, fork coordinator and reporter ledger surface.
	function forkController() external view returns (address) {
		return address(this);
	}
	function ensureReady(uint248) external {}
	function registerChildQuestionLedger(address) external {}
	function originUniverseId() external view returns (uint248) {
		return universeId;
	}
	function reporters() external view returns (address) {
		return address(this);
	}
	function checkpoint(uint248) external {}
	function question(uint248, uint256) external pure returns (ReporterQuestion memory, bool) {}
}
