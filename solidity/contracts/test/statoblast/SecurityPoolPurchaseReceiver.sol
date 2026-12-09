// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC1155Receiver } from '../../statoblast/interfaces/IERC1155Receiver.sol';
import { IERC165 } from '../../statoblast/interfaces/IERC165.sol';

interface IObservedFeeStreams {
	function outstandingEth(uint8 kind) external view returns (uint256);
}

/// @dev Records the purchase-fee budget already vesting at the first untrusted recipient callback.
contract SecurityPoolPurchaseReceiver is IERC1155Receiver {
	IObservedFeeStreams public immutable streams;
	uint256 public observedFeeBudget;
	constructor(IObservedFeeStreams purchaseFeeStreams) {
		streams = purchaseFeeStreams;
	}
	function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
		return IERC1155Receiver.onERC1155Received.selector;
	}
	function onERC1155BatchReceived(address, address, uint256[] calldata, uint256[] calldata, bytes calldata) external returns (bytes4) {
		// Schedule 0 holds purchase fees.
		observedFeeBudget = streams.outstandingEth(0);
		return IERC1155Receiver.onERC1155BatchReceived.selector;
	}
	function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
		return interfaceId == type(IERC165).interfaceId || interfaceId == type(IERC1155Receiver).interfaceId;
	}
}
