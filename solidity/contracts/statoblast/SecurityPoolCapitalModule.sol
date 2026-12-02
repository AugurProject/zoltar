// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { SecurityPoolBoundClones } from './SecurityPoolBoundClones.sol';

/// @dev Storage-free authorization shared by clone-bound capital accounting modules.
abstract contract SecurityPoolCapitalModule {
	/// @dev The capital ledger authorizes mutations and holds tokens; the module only accounts for them.
	function capitalLedger() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress();
	}

	modifier onlyCapitalLedger() {
		require(msg.sender == capitalLedger(), 'Only capital ledger');
		_;
	}
}
