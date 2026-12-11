// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

/// @dev The static ABI schema shared by this module's deployers and readers.
library SecurityPoolCapitalBindings {
	struct Config {
		uint248 universeId;
		address repToken;
		address securityPool;
		address zoltar;
		uint256 securityMultiplierBps;
		uint256 minimumCommitmentAttoEth;
		address lifecycleDelegate;
		address repairAuctionDelegate;
		address settlement;
		address forkAuthority;
	}

	function encode(Config memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function encodedLength() internal pure returns (uint256) {
		return 10 * 32;
	}

	function read() internal view returns (Config memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(encodedLength()), (Config));
	}
}
