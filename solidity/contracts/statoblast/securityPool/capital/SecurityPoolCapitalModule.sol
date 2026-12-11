// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../../libraries/SecurityPoolBoundClones.sol';

/// @dev Storage-free authorization shared by clone-bound capital accounting modules. Each module's first
/// bound word is its capital ledger; `_bindingWords` is the module's total number of bound words.
abstract contract SecurityPoolCapitalModule {
	uint256 private constant CAPITAL_LEDGER_BINDING_INDEX = 0;

	function _bindingWords() internal pure virtual returns (uint256);

	/// @dev The capital ledger authorizes mutations and holds tokens; the module only accounts for them.
	function capitalLedger() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress(CAPITAL_LEDGER_BINDING_INDEX, _bindingWords());
	}

	modifier onlyCapitalLedger() {
		require(msg.sender == capitalLedger(), 'Only capital ledger');
		_;
	}
}
