// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

// Named code-bound configuration schemas for this domain.
library SettlementBindings {
	struct CustodyConfig {
		address securityPool;
		address collateralToken;
	}

	function encodeCustody(CustodyConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function custodyEncodedLength() internal pure returns (uint256) {
		return 2 * 32;
	}

	function readCustody() internal view returns (CustodyConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(custodyEncodedLength()), (CustodyConfig));
	}

	struct BookConfig {
		address securityPool;
		uint256 minimumOutcomeExchangeRate;
	}

	function encodeBook(BookConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function bookEncodedLength() internal pure returns (uint256) {
		return 2 * 32;
	}

	function readBook() internal view returns (BookConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(bookEncodedLength()), (BookConfig));
	}
}
