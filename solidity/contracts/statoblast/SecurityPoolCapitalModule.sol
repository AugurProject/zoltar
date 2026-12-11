// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev Authorization shared by capital accounting modules with typed clone bindings.
abstract contract SecurityPoolCapitalModule {
	function capitalLedger() public view virtual returns (address);

	modifier onlyCapitalLedger() {
		require(msg.sender == capitalLedger(), 'Only capital ledger');
		_;
	}
}
