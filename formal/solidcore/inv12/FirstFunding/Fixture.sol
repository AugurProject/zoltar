// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { Constants } from 'solidity/contracts/Constants.sol';
import { SecurityPoolForkCoordinator, Zoltar } from 'solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol';
import { SecurityPoolCapitalState } from 'solidity/contracts/statoblast/SecurityPoolCapitalState.sol';
import { SecurityPoolSettlementState } from 'solidity/contracts/statoblast/SecurityPoolSettlementState.sol';

// Only the coordinator executes production code. Each dependency's response
// is explicit, and the fixture never sets or replaces coordinator storage.
contract Fixture {
	uint256 public constant forkTime = 1;
	uint256 public constant deadline = forkTime + Constants.FORK_CHOICE_TIME;
	bool public failConsumption;
	bool public failCreateChild;
	uint256 public withdrawals;
	uint256 public withdrawn;
	mapping(address => uint256) public balanceOf;

	function deploy() external returns (SecurityPoolForkCoordinator coordinator) {
		coordinator = new SecurityPoolForkCoordinator(address(this), Zoltar(address(this)));
		coordinator.activateOrigin();
	}

	function setFailConsumption(bool fail) external { failConsumption = fail; }
	function setFailCreateChild(bool fail) external { failCreateChild = fail; }
	function getRepToken(uint248) external view returns (address) { return address(this); }
	function createChild(uint248, uint256, uint256, bool) external view {
		require(!failCreateChild, 'Fixture rejects child creation');
	}
	function originUniverseId() external pure returns (uint248) { return 7; }
	function getForkTime(uint248) external pure returns (uint256) { return forkTime; }
	function getForkChoiceDeadline(uint248) external pure returns (uint256) { return deadline; }
	function getForkRecapitalizationDeadline(uint248) external pure returns (uint256) { return deadline + 1 days; }
	function getChildUniverseId(uint248 source, uint256 outcome) external pure returns (uint248) {
		return uint248(uint256(keccak256(abi.encode(source, outcome))));
	}
	function universes(uint248) external pure returns (uint256, uint256, uint256, uint256, uint256) {
		return (0, 3, 0, 0, 0);
	}

	function capitalLedger(uint248) external view returns (address) { return address(this); }
	function settlement() external view returns (address) { return address(this); }
	function reporters() external view returns (address) { return address(this); }
	function prepareForkChild(uint248, uint256) external {}
	function freeze() external {}
	function sealUniverse(uint248, uint48) external pure returns (uint256, uint256) { return (100, 10); }
	function synchronizeDemand(uint256) external {}
	function freezeFork(uint248) external {}
	function frozenBackingAttoRep() external pure returns (uint256) { return 0; }
	function frozenCommitmentAttoEth() external pure returns (uint256) { return 10; }
	function releaseForkBacking() external {}
	function exportChoice(address) external pure returns (SecurityPoolCapitalState.ChoicePosition memory, uint256) {
		return (SecurityPoolCapitalState.ChoicePosition(2, 4, 0, 4, 0), 0);
	}
	function importChoice(address, SecurityPoolCapitalState.ChoicePosition calldata, uint256) external {}

	function withdrawForkRecoveryCash(uint248, uint256 cash) external {
		withdrawals++;
		withdrawn = cash;
		balanceOf[msg.sender] += cash;
	}
	function ledger() external view returns (address) { return address(this); }
	function bookIds(uint248) external pure returns (uint64) { return 1; }
	function scaledQuestion(uint64, uint256) external pure returns (SecurityPoolSettlementState.Question memory, uint64) {
		return (SecurityPoolSettlementState.Question(10, 10, 0, false, 0, 0, 0, 0), 0);
	}
	function hasLiveForkRecoveryRight(uint64, uint256, uint48) external pure returns (bool) { return true; }
	function getQuestionLedger(uint256, uint248) external view returns (address) { return address(this); }
	function shareToken() external view returns (address) { return address(this); }
	function consumeSecurityPoolRecoveryCompleteSets(uint248, address, uint256) external view returns (uint256) {
		require(!failConsumption, 'Fixture rejects share consumption');
		return 0;
	}
	function collateralToken() external view returns (address) { return address(this); }
	function transfer(address recipient, uint256 amount) external returns (bool) {
		balanceOf[msg.sender] -= amount;
		balanceOf[recipient] += amount;
		return true;
	}
}
