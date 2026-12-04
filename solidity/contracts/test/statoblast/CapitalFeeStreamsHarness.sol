// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolCapitalFeeStreams } from '../../statoblast/SecurityPoolCapitalFeeStreams.sol';
import { SecurityPoolBoundClones } from '../../statoblast/SecurityPoolBoundClones.sol';

contract CapitalFeeStreamsHarness {
	SecurityPoolCapitalFeeStreams public immutable streams;
	uint256 public releasedEth;
	constructor(uint48 vestingDuration) {
		SecurityPoolCapitalFeeStreams implementation = new SecurityPoolCapitalFeeStreams();
		streams = SecurityPoolCapitalFeeStreams(SecurityPoolBoundClones.create(address(implementation), abi.encodePacked(address(this))));
		streams.initialize(vestingDuration);
	}
	function add(uint256 ethAmount) external {
		_release(uint48(block.timestamp));
		streams.addStream(ethAmount);
	}
	function addWithoutCheckpoint(uint256 ethAmount) external {
		streams.addStream(ethAmount);
	}
	function addTwice(uint256 firstEth, uint256 secondEth) external {
		_release(uint48(block.timestamp));
		streams.addStream(firstEth);
		streams.addStream(secondEth);
	}
	function release(uint48 timestamp) external {
		_release(timestamp);
	}
	function _release(uint48 timestamp) private {
		releasedEth += streams.release(timestamp);
	}
}
