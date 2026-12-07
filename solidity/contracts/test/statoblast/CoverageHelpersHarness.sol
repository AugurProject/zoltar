// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { DecimalStrings } from '../../DecimalStrings.sol';

import { DeploymentStatusOracle } from '../../DeploymentStatusOracle.sol';
import { IERC20 } from '../../IERC20.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { SafeERC20Ops } from '../../SafeERC20Ops.sol';
import { ScalarOutcomes } from '../../ScalarOutcomes.sol';
import { BinaryOutcomes } from '../../statoblast/BinaryOutcomes.sol';
import { EscalationGame } from '../../statoblast/EscalationGame.sol';
import { EscalationGameProofVerifier } from '../../statoblast/EscalationGameProofVerifier.sol';
import { EscalationGameFactory } from '../../statoblast/factories/EscalationGameFactory.sol';
import { ERC1155 } from '../../statoblast/tokens/ERC1155.sol';
import { TokenId } from '../../statoblast/tokens/TokenId.sol';

contract ERC1155CoverageHarness is ERC1155 {
	function mintOne(address to, uint256 id, uint256 value) external {
		_mint(to, id, value);
	}

	function mintMany(address to, uint256[] memory ids, uint256[] memory values) external {
		_mintBatch(to, ids, values);
	}

	function burnOne(address account, uint256 id, uint256 value) external {
		_burn(account, id, value);
	}

	function burnMany(address account, uint256[] memory ids, uint256[] memory values) external {
		_burnBatch(account, ids, values);
	}
}

contract CoverageAttributionExecuted {
	function select(bool firstBranch) external pure returns (uint256) {
		if (firstBranch) {
			uint256 executedValue = 11;
			return executedValue;
		}
		uint256 unreachableValue = 19;
		return unreachableValue;
	}
}

contract CoverageAttributionDecoy {
	function select(bool firstBranch) external pure returns (uint256) {
		if (firstBranch) {
			uint256 decoyValue = 23;
			return decoyValue;
		}
		uint256 unreachableDecoyValue = 29;
		return unreachableDecoyValue;
	}
}

contract EscalationGameFactoryCoverageQuestionLedger {
	ReputationToken public immutable repToken;

	constructor(ReputationToken configuredRepToken) {
		repToken = configuredRepToken;
	}

	function parent() external pure returns (address) {
		return address(0);
	}

	/// @dev An unbound ledger reports no security pool custody.
	function securityPoolCustody() external pure returns (address) {
		return address(0);
	}

	function deployStartedGame(EscalationGameFactory factory, uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep) external returns (EscalationGame) {
		return factory.deployEscalationGame(startBondAttoRep, nonDecisionThresholdAttoRep);
	}

	function deployForkedGame(EscalationGameFactory factory, uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, int256 elapsedAtFork) external returns (EscalationGame) {
		return
			factory.deployEscalationGameFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, elapsedAtFork, BinaryOutcomes.BinaryOutcome.None);
	}
}

contract CoverageHelpersHarness {
	using SafeERC20Ops for IERC20;

	EscalationGameProofVerifier private immutable proofVerifier;

	constructor() {
		proofVerifier = new EscalationGameProofVerifier();
	}

	function deployDeploymentStatusOracle(address[] memory deploymentAddresses) external returns (DeploymentStatusOracle) {
		return new DeploymentStatusOracle(deploymentAddresses);
	}

	function safeApproveToken(IERC20 token, address spender, uint256 amount) external {
		token.safeApprove(spender, amount);
	}

	function safeTransferToken(IERC20 token, address receiver, uint256 amount) external {
		token.safeTransfer(receiver, amount);
	}

	function safeTransferFromToken(IERC20 token, address sender, address receiver, uint256 amount) external {
		token.safeTransferFrom(sender, receiver, amount);
	}

	function getTokenId(uint248 universeId, BinaryOutcomes.BinaryOutcome outcome) external pure returns (uint256) {
		return TokenId.getTokenId(universeId, outcome);
	}

	function getTokenUniverseId(uint256 tokenId) external pure returns (uint248) {
		return TokenId.getUniverseId(tokenId);
	}

	function getChildTokenId(uint256 tokenId, uint248 childUniverseId) external pure returns (uint256) {
		return TokenId.getChildId(tokenId, childUniverseId);
	}

	function getScalarOutcomeName(uint256 payout, string memory unit, uint256 numTicks, int256 minValue, int256 maxValue) external pure returns (string memory) {
		return ScalarOutcomes.getScalarOutcomeName(payout, unit, numTicks, minValue, maxValue);
	}

	function absoluteInt256(int256 value) external pure returns (uint256) {
		return ScalarOutcomes.absoluteInt256(value);
	}

	function intToDecimalString(int256 value, uint256 decimals) external pure returns (string memory) {
		return ScalarOutcomes.intToDecimalString(value, decimals);
	}

	function zeroPadLeft(string memory value, uint256 totalLength) external pure returns (string memory) {
		return ScalarOutcomes.zeroPadLeft(value, totalLength);
	}

	function uintToString(uint256 value) external pure returns (string memory) {
		return DecimalStrings.toString(value);
	}
}
