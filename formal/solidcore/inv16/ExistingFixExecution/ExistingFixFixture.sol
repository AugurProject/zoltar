// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { Zoltar } from 'contracts/Zoltar.sol';
import { UniverseIds } from 'contracts/UniverseIds.sol';
import { SecurityPoolForkCoordinator } from 'contracts/statoblast/SecurityPoolForkCoordinator.sol';

/// @dev Boundary doubles for the configured native and pool contracts.
contract ExistingFixBoundary {
	mapping(uint248 => uint256) private forkTime;
	uint256 public preparations;
	bool public rejectSetup;

	function forkAt(uint248 universeId, uint256 timestamp) external {
		forkTime[universeId] = timestamp;
	}

	function rejectFurtherSetup() external {
		rejectSetup = true;
	}

	function getChildUniverseId(uint248 parent, uint256 outcome) external pure returns (uint248) {
		return UniverseIds.child(parent, outcome);
	}

	function universes(uint248 parent) external view returns (uint256, uint256, uint256, address, uint248) {
		require(!rejectSetup, 'Unexpected universe read');
		return (forkTime[parent], forkTime[parent] == 0 ? 43 : 42, 0, address(this), 0);
	}

	function getForkTime(uint248 parent) external view returns (uint256) {
		return forkTime[parent];
	}

	function getForkRecapitalizationDeadline(uint248) external view returns (uint256) {
		require(!rejectSetup, 'Unexpected deadline read');
		return 1;
	}

	function getForkChoiceDeadline(uint248) external pure returns (uint256) { return 1; }
	function getRepToken(uint248) external view returns (address) { return address(this); }
	function originUniverseId() external pure returns (uint248) { return 0; }
	function capitalLedger(uint248) external view returns (address) { return address(this); }
	function settlement() external view returns (address) { return address(this); }
	function reporters() external view returns (address) { return address(this); }
	function collateralToken() external view returns (address) { return address(this); }
	function frozenBackingAttoRep() external pure returns (uint256) { return 0; }
	function frozenCommitmentAttoEth() external pure returns (uint256) { return 0; }
	function sealUniverse(uint248, uint48) external pure returns (uint256, uint256) { return (0, 0); }
	function freeze() external {}
	function synchronizeDemand(uint256) external {}
	function freezeFork(uint248) external {}
	function releaseForkBacking() external {}
	function createChild(uint248, uint256, uint256, bool) external {}
	function approve(address, uint256) external pure returns (bool) { return true; }
	function createChildUniverse(uint248, uint248, uint256, uint256, uint48, uint256, uint48) external pure returns (uint64) { return 1; }
	function finishForkImport(uint256) external {}
	function activateForkChild(uint248) external {}

	function prepareForkChild(uint248, uint256) external {
		require(!rejectSetup, 'Unexpected child setup');
		preparations++;
	}

	function activateOrigin(SecurityPoolForkCoordinator coordinator) external {
		coordinator.activateOrigin();
	}
}

/// @dev Constructor assertions run on a newly deployed, unmodified coordinator.
contract ExistingFixFixture {
	constructor() {
		ExistingFixBoundary boundary = new ExistingFixBoundary();
		SecurityPoolForkCoordinator coordinator = new SecurityPoolForkCoordinator(address(boundary), Zoltar(address(boundary)));
		boundary.activateOrigin(coordinator);
		boundary.forkAt(0, 1);

		uint248 invalid = coordinator.prepareBranch(0, 0);
		uint248 sibling = coordinator.prepareBranch(0, 1);
		require(invalid == UniverseIds.child(0, 0) && sibling == UniverseIds.child(0, 1), 'Sibling return');
		check(coordinator, invalid, 42, true, 0);
		check(coordinator, sibling, 42, true, 1);
		uint64 invalidRoot = branchRoot(coordinator, invalid, 0, 0);
		uint64 siblingRoot = branchRoot(coordinator, sibling, 0, 1);
		require(invalidRoot != 0 && siblingRoot != 0 && invalidRoot != siblingRoot, 'Fresh roots');

		coordinator.finalizeBranch(invalid);
		boundary.forkAt(invalid, block.timestamp);
		uint248 descendant = coordinator.prepareBranch(invalid, 2);
		require(descendant == UniverseIds.child(invalid, 2) && descendant != sibling, 'Descendant return');
		check(coordinator, descendant, 42, true, 0);
		check(coordinator, descendant, 43, false, 0);
		require(branchRoot(coordinator, descendant, invalid, 2) == invalidRoot, 'Inherited root');

		boundary.rejectFurtherSetup();
		require(coordinator.prepareBranch(invalid, 2) == descendant, 'Prepared return');
		require(boundary.preparations() == 3, 'Repeated setup');
		require(branchRoot(coordinator, descendant, invalid, 2) == invalidRoot, 'Repeated root');
		require(branchRoot(coordinator, sibling, 0, 1) == siblingRoot, 'Retained sibling root');
		check(coordinator, descendant, 42, true, 0);
		check(coordinator, invalid, 42, true, 0);
		check(coordinator, sibling, 42, true, 1);
		check(coordinator, 0, 42, false, 0);
	}

	function branchRoot(SecurityPoolForkCoordinator coordinator, uint248 universe, uint248 parent, uint256 raw) private view returns (uint64) {
		(uint248 storedParent, uint256 storedRaw, , , , bool prepared, , , , uint64 root) = coordinator.branches(universe);
		require(prepared && storedParent == parent && storedRaw == raw, 'Packed branch');
		return root;
	}

	function check(SecurityPoolForkCoordinator coordinator, uint248 universe, uint256 question, bool fixed_, uint256 raw) private view {
		(bool found, uint256 outcome) = coordinator.inheritedFixedOutcome(universe, question);
		require(found == fixed_ && outcome == raw, 'Unexpected readback');
	}
}
