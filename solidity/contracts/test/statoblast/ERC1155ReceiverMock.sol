// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import '../../statoblast/interfaces/IERC1155Receiver.sol';
import { IERC1155 } from '../../statoblast/interfaces/IERC1155.sol';
import '../../statoblast/interfaces/IQuestionLedger.sol';
import '../../statoblast/interfaces/IShareToken.sol';

contract ERC1155ReceiverMock is IERC1155Receiver {
	bytes4 private constant ERC1155_RECEIVED_SELECTOR = IERC1155Receiver.onERC1155Received.selector;
	bytes4 private constant ERC1155_BATCH_RECEIVED_SELECTOR = IERC1155Receiver.onERC1155BatchReceived.selector;

	bool public acceptSingle = true;
	bool public acceptBatch = true;
	bool public revertOnReceive;
	bool public panicOnReceive;
	address public lastOperator;
	address public lastFrom;
	uint256 public lastId;
	uint256 public lastValue;
	bytes public lastData;
	uint256 public singleReceiveCount;
	uint256 public batchReceiveCount;

	function standardTokenInterfaceId() external pure returns (bytes4) {
		return type(IERC1155).interfaceId;
	}

	function setBehavior(bool _acceptSingle, bool _acceptBatch, bool _revertOnReceive) external {
		acceptSingle = _acceptSingle;
		acceptBatch = _acceptBatch;
		revertOnReceive = _revertOnReceive;
	}

	function setPanicOnReceive(bool _panicOnReceive) external {
		panicOnReceive = _panicOnReceive;
	}

	function supportsInterface(bytes4 interfaceId) external pure returns (bool) {
		return interfaceId == type(IERC165).interfaceId || interfaceId == type(IERC1155Receiver).interfaceId;
	}

	function onERC1155Received(address operator, address from, uint256 id, uint256 value, bytes calldata data) external returns (bytes4) {
		if (panicOnReceive) assert(false);
		if (revertOnReceive) revert('ERC1155 receiver mock configured to revert on single receive');
		lastOperator = operator;
		lastFrom = from;
		lastId = id;
		lastValue = value;
		lastData = data;
		singleReceiveCount += 1;
		return acceptSingle ? ERC1155_RECEIVED_SELECTOR : bytes4(0);
	}

	function onERC1155BatchReceived(address operator, address from, uint256[] calldata, uint256[] calldata, bytes calldata data) external returns (bytes4) {
		if (panicOnReceive) assert(false);
		if (revertOnReceive) revert('ERC1155 receiver mock configured to revert on batch receive');
		lastOperator = operator;
		lastFrom = from;
		lastData = data;
		batchReceiveCount += 1;
		return acceptBatch ? ERC1155_BATCH_RECEIVED_SELECTOR : bytes4(0);
	}
}

contract ERC1155NonReceiver {}

contract ShareTokenAuthorizationPoolMock {
	IShareToken public immutable shareToken;
	uint248 public immutable universeId;
	SystemState public systemState = SystemState.ForkMigration;
	address public questionForker;

	constructor(IShareToken _shareToken, uint248 _universeId) {
		shareToken = _shareToken;
		universeId = _universeId;
	}

	/// @dev Mints as this universe's canonical ledger once the share token registered it.
	function mintCompleteSets(address account, uint256 amountAttoShares) external {
		shareToken.mintCompleteSets(universeId, account, amountAttoShares);
	}
}
