// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolCapitalFeeStreamsBindings } from '../../statoblast/libraries/bindings/SecurityPoolCapitalFeeStreamsBindings.sol';

import { SecurityPoolCapitalFeeStreams } from '../../statoblast/securityPool/capital/SecurityPoolCapitalFeeStreams.sol';
import { SecurityPoolBoundClones } from '../../statoblast/libraries/SecurityPoolBoundClones.sol';

contract CapitalFeeStreamsHarness {
	SecurityPoolCapitalFeeStreams public immutable streams;
	uint256 public releasedEth;
	constructor(uint48 purchaseDuration, uint48 resolutionDuration) {
		SecurityPoolCapitalFeeStreams implementation = new SecurityPoolCapitalFeeStreams();
		streams = SecurityPoolCapitalFeeStreams(SecurityPoolBoundClones.create(address(implementation), SecurityPoolCapitalFeeStreamsBindings.encode(SecurityPoolCapitalFeeStreamsBindings.Config({capitalLedger: address(this), purchaseFeePeriod: purchaseDuration, resolutionFeePeriod: resolutionDuration}))));
		streams.initialize();
	}
	function add(uint256 ethAmount) external {
		_release(uint48(block.timestamp));
		streams.addStream(streams.PURCHASE_FEES(), ethAmount);
	}
	function addResolution(uint256 ethAmount) external {
		_release(uint48(block.timestamp));
		streams.addStream(streams.RESOLUTION_FEES(), ethAmount);
	}
	function addWithoutCheckpoint(uint256 ethAmount) external {
		streams.addStream(streams.PURCHASE_FEES(), ethAmount);
	}
	function addTwice(uint256 firstEth, uint256 secondEth) external {
		_release(uint48(block.timestamp));
		streams.addStream(streams.PURCHASE_FEES(), firstEth);
		streams.addStream(streams.PURCHASE_FEES(), secondEth);
	}
	function release(uint48 timestamp) external {
		_release(timestamp);
	}
	function _release(uint48 timestamp) private {
		releasedEth += streams.release(timestamp);
	}
}
