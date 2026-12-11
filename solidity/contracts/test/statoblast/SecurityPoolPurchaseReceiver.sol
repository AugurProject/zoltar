// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC1155Receiver } from '../../statoblast/interfaces/IERC1155Receiver.sol';
import { QuestionLedger } from '../../statoblast/questions/QuestionLedger.sol';
import { SecurityPoolSettlement } from '../../statoblast/securityPool/settlement/SecurityPoolSettlement.sol';
import { IERC1155 } from '../../statoblast/interfaces/IERC1155.sol';
import { IERC165 } from '../../statoblast/interfaces/IERC165.sol';

interface IObservedFeeStreams {
	function outstandingEth(uint8 kind) external view returns (uint256);
}

/// @dev Records the purchase-fee budget already vesting at the first untrusted recipient callback.
contract SecurityPoolPurchaseReceiver is IERC1155Receiver {
	IObservedFeeStreams public immutable streams;
	uint256 public observedFeeBudget;
	bool public observedCompleteAccounting;
	bool public rejectPurchase;
	function setRejectPurchase(bool reject) external {
		rejectPurchase = reject;
	}
	constructor(IObservedFeeStreams purchaseFeeStreams) {
		streams = purchaseFeeStreams;
	}
	function onERC1155Received(address, address, uint256, uint256, bytes calldata) external pure returns (bytes4) {
		return IERC1155Receiver.onERC1155Received.selector;
	}
	function onERC1155BatchReceived(address operator, address, uint256[] calldata ids, uint256[] calldata values, bytes calldata) external returns (bytes4) {
		// Schedule 0 holds purchase fees.
		observedFeeBudget = streams.outstandingEth(0);
		QuestionLedger pool = QuestionLedger(payable(operator));
		SecurityPoolSettlement.Snapshot memory snapshot = pool.securityPool().settlement().snapshotQuestion(operator);
		require(pool.shareTokenSupplyAttoShares() == snapshot.outcomeSupplyAttoShares, 'Purchase supply incomplete');
		require(pool.settlementCollateralAttoEth() == snapshot.questionCashAttoEth, 'Purchase collateral incomplete');
		require(pool.lastSettlementSecurityPoolTime() == snapshot.timestamp, 'Purchase timestamp incomplete');
		require(pool.securityPool().capitalLedger(pool.universeId()).demandAttoEth() == snapshot.demandAttoEth, 'Purchase demand incomplete');
		for (uint256 i = 0; i < ids.length; ++i) {
			require(IERC1155(address(pool.shareToken())).balanceOf(address(this), ids[i]) >= values[i], 'Purchase shares incomplete');
		}
		observedCompleteAccounting = true;
		require(!rejectPurchase, 'Purchase recipient rejected');
		return IERC1155Receiver.onERC1155BatchReceived.selector;
	}
	function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
		return interfaceId == type(IERC165).interfaceId || interfaceId == type(IERC1155Receiver).interfaceId;
	}
}
