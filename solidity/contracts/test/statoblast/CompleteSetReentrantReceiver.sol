// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import '../../statoblast/interfaces/IERC1155Receiver.sol';
import { IWeth9 } from '../../statoblast/interfaces/IWeth9.sol';
import { IERC20 } from '../../IERC20.sol';
import { SafeERC20Ops } from '../../SafeERC20Ops.sol';
import { SecurityPool } from '../../statoblast/securityPool/SecurityPool.sol';

contract CompleteSetReentrantReceiver is IERC1155Receiver {
	using SafeERC20Ops for IERC20;
	SecurityPool public immutable securityPool;
	uint248 public immutable universeId;
	uint256 public immutable questionId;
	uint256 public reentrantValue;
	uint256 public reentryCount;
	string public reentryRevertReason;

	constructor(SecurityPool root, uint248 universe, uint256 question) {
		securityPool = root;
		universeId = universe;
		questionId = question;
	}

	function attack(uint256 initialValue, uint256 nestedValue) external payable {
		reentrantValue = nestedValue;
		uint256 fee = securityPool.settlement().purchaseQuote(universeId, questionId, initialValue);
		IERC20 collateral = securityPool.collateralToken();
		uint256 nestedFee = securityPool.settlement().purchaseQuote(universeId, questionId, nestedValue);
		uint256 total = initialValue + fee + nestedValue + nestedFee;
		IWeth9(address(collateral)).deposit{value: total}();
		collateral.safeApprove(address(securityPool.settlement()), total);
		securityPool.createCompleteSet(universeId, questionId, initialValue, address(this), 0, fee);
	}

	function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
		return interfaceId == type(IERC165).interfaceId || interfaceId == type(IERC1155Receiver).interfaceId;
	}

	function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
		return IERC1155Receiver.onERC1155Received.selector;
	}

	function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata) external returns (bytes4) {
		if (reentryCount == 0 && reentrantValue > 0) {
			reentryCount = 1;
			uint256 fee = securityPool.settlement().purchaseQuote(universeId, questionId, reentrantValue);
			try
				securityPool.createCompleteSet(universeId, questionId, reentrantValue, address(this), 0, fee)
			{} catch Error(string memory reason) {
				reentryRevertReason = reason;
			}
		}
		return IERC1155Receiver.onERC1155BatchReceived.selector;
	}

	receive() external payable {}
}
