// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev Plays the security pool a settlement clone binds: tests impersonate this address for the
/// pool's callbacks, and it names each universe's canonical capital ledger.
contract SettlementSecurityPoolStub {
	mapping(uint248 => address) public capitalLedger;
	function setCapitalLedger(uint248 universeId, address ledger) external {
		capitalLedger[universeId] = ledger;
	}
}
