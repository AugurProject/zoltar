// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

// Named code-bound configuration schemas for this domain.
library OracleBindings {
	struct FeedConfig {
		address securityPool;
		uint248 universeId;
		address reputationToken;
	}

	function encodeFeed(FeedConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function feedEncodedLength() internal pure returns (uint256) {
		return 3 * 32;
	}

	function readFeed() internal view returns (FeedConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(feedEncodedLength()), (FeedConfig));
	}
}
