// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { OpenOracle } from '../openOracle/OpenOracle.sol';

interface ISharedReportReceiver {
	function settleReport(uint256 reportId, uint256 amount1, uint256 amount2) external;
}

/// @notice Stateless OpenOracle settlement callback for shared price feed reports.
/// @dev Price feeds are EIP-1167 clones. A gas guard inside a clone can burn only its
/// delegatecall frame, and the forwarder would hand the remaining gas back to OpenOracle,
/// so this directly deployed contract enforces the guard. It holds no funds and routes
/// each settlement to the feed that created the report.
contract SharedPoolReportCallback {
	OpenOracle public immutable openOracle;
	/// @dev Allowance for entering the callback before its gas check runs. It is far
	/// above today's entry cost so that a gas repricing cannot make every settlement
	/// fail, and far below the callback budget an accepted report needs.
	uint256 private constant CALLBACK_ENTRY_GAS_MARGIN = 100_000;

	constructor(OpenOracle _openOracle) {
		openOracle = _openOracle;
	}

	function openOracleCallback(uint256 reportId, uint256 amount1, uint256 amount2, uint256, address, address) external {
		uint256 entryGas = gasleft();
		require(msg.sender == address(openOracle), 'Callback not from OpenOracle');
		(, , , , , , , , , , , , , , , , , uint32 callbackGasLimit, , ) = openOracle.storedGame(reportId);
		// OpenOracle forwards less than the promised gas when its settler supplies
		// too little, and rejects the settlement only if almost none is left after
		// this call. A callback that merely reverted would hand its unused gas back
		// and let an under-funded settlement stand without accepting the price.
		// Consuming everything forwarded makes OpenOracle revert that settlement.
		if (
			callbackGasLimit > CALLBACK_ENTRY_GAS_MARGIN &&
			entryGas < uint256(callbackGasLimit) - CALLBACK_ENTRY_GAS_MARGIN
		) {
			assembly ('memory-safe') {
				invalid()
			}
		}
		// OpenOracle records the report's creator, so only the feed that submitted the
		// report receives its settlement. Each feed also rejects report ids it did not create.
		(address feed, , ) = openOracle.storedHelper(reportId);
		ISharedReportReceiver(feed).settleReport(reportId, amount1, amount2);
	}
}
