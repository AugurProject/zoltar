// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

// Named code-bound configuration schemas for this domain.
library QuestionBindings {
	struct GameConfig {
		address questionLedger;
		address repToken;
	}

	function encodeGame(GameConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function gameEncodedLength() internal pure returns (uint256) {
		return 2 * 32;
	}

	function readGame() internal view returns (GameConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(gameEncodedLength()), (GameConfig));
	}

	struct LedgerConfig {
		address securityPool;
		address parent;
		address shareToken;
		address priceFeed;
		address repToken;
		uint248 universeId;
		uint256 questionId;
		uint256 statoblastSecurityMultiplierBps;
	}

	function encodeLedger(LedgerConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function ledgerEncodedLength() internal pure returns (uint256) {
		return 8 * 32;
	}

	function readLedger() internal view returns (LedgerConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(ledgerEncodedLength()), (LedgerConfig));
	}
}
