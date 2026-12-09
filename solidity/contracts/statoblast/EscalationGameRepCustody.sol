// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { ISecurityPoolReporterLedger } from './interfaces/ISecurityPoolReporterLedger.sol';
import { ISecurityPool } from './interfaces/ISecurityPool.sol';

/// @dev One adapter for native game logic and security pool reporter custody. Every question
/// ledger clone is bound to its security pool at creation, so every game uses it.
library EscalationGameRepCustody {
	using SafeERC20Ops for IERC20;

	function securityPool(address questionLedger) internal view returns (address authority) {
		authority = address(IQuestionLedger(payable(questionLedger)).securityPool());
		require(authority != address(0), 'Reporter security pool required');
	}

	function ledger(address questionLedger) internal view returns (ISecurityPoolReporterLedger custody) {
		return _ledgerOf(securityPool(questionLedger));
	}

	function _ledgerOf(address authority) private view returns (ISecurityPoolReporterLedger custody) {
		address ledgerAddress = address(ISecurityPool(authority).reporters());
		require(ledgerAddress.code.length != 0, 'Security pool reporter ledger is missing');
		return ISecurityPoolReporterLedger(ledgerAddress);
	}

	function balance(address questionLedger) internal view returns (uint256) {
		return balance(ledger(questionLedger));
	}

	function balance(ISecurityPoolReporterLedger custody) internal view returns (uint256) {
		return custody.balanceOfGame(address(this));
	}

	/// @dev `authority` is the game's security pool and `finalAfter` is normalized security pool time.
	function receiveDeposit(address authority, address tokenAddress, uint256 amountAttoRep, uint48 finalAfter) internal {
		ISecurityPoolReporterLedger custody = _ledgerOf(authority);
		IERC20(tokenAddress).safeTransfer(address(custody), amountAttoRep);
		custody.depositAndScheduleFinality(address(this), amountAttoRep, finalAfter);
	}

	function transfer(address questionLedger, address recipient, uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		transfer(ledger(questionLedger), recipient, amountAttoRep);
	}

	function transfer(ISecurityPoolReporterLedger custody, address recipient, uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		custody.transferFromGame(address(this), recipient, amountAttoRep);
	}

	/// @dev `finalAfter` is security pool time.
	function scheduleFinality(address questionLedger, uint48 finalAfter) internal {
		address authority = securityPool(questionLedger);
		finalAfter = normalizeFinalAfter(questionLedger, finalAfter);
		_ledgerOf(authority).scheduleFinality(address(this), finalAfter);
		ISecurityPool(authority).onQuestionFinalityChanged(finalAfter);
	}

	/// @notice The current security pool time of `questionLedger`'s universe, the clock every game time uses.
	function securityPoolTime(address questionLedger) internal view returns (uint48) {
		return
			ISecurityPool(securityPool(questionLedger)).forkController().securityPoolTime(IQuestionLedger(payable(questionLedger)).universeId());
	}

	/// @dev A deadline already in the past schedules finality now.
	function normalizeFinalAfter(address questionLedger, uint48 finalAfter) internal view returns (uint48) {
		if (finalAfter == 0) return 0;
		uint48 current = securityPoolTime(questionLedger);
		return finalAfter < current ? current : finalAfter;
	}
}
