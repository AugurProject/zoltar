// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { SecurityPoolFrozenHistory } from './SecurityPoolFrozenHistory.sol';

contract HistoryProbe {
	SecurityPoolFrozenHistory.Store private history;

	function put(uint64 head, uint48 timestamp, uint256 value) external returns (uint64) {
		return SecurityPoolFrozenHistory.append(history, head, timestamp, value);
	}

	function get(uint64 head, uint48 timestamp) external view returns (uint256) {
		return SecurityPoolFrozenHistory.ceiling(history, head, timestamp);
	}

	function row(uint64 id) external view returns (uint48, uint48, uint64, uint64, uint64, uint256) {
		SecurityPoolFrozenHistory.Node storage node = history.nodes[id];
		return (node.timestamp, node.size, node.left, node.right, node.next, node.value);
	}
}
