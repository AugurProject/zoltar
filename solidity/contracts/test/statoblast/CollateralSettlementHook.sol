// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev Test-only transfer callback adapter; delegatecall preserves the real token's storage.
contract CollateralTransferHook {
	address private immutable implementation;
	CollateralSettlementHook private immutable hook;
	constructor(address tokenImplementation, CollateralSettlementHook settlementHook) {
		implementation = tokenImplementation;
		hook = settlementHook;
	}
	fallback(bytes calldata data) external returns (bytes memory) {
		(bool success, bytes memory result) = implementation.delegatecall(data);
		require(success, 'Token implementation failed');
		if (msg.sig == bytes4(keccak256('transfer(address,uint256)'))) hook.attempt();
		return result;
	}
}
contract CollateralSettlementHook {
	address private target;
	bytes private data;
	bool public attempted;
	bool public succeeded;
	function arm(address destination, bytes calldata callData) external {
		target = destination;
		data = callData;
	}
	function attempt() external {
		if (target == address(0)) return;
		address destination = target;
		target = address(0);
		attempted = true;
		(succeeded, ) = destination.call(data);
	}
}
