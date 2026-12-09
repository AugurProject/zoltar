// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { CheckedCast } from '../CheckedCast.sol';

import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { SecurityPoolReporterLedger } from './SecurityPoolReporterLedger.sol';
import { SecurityPoolSettlement } from './SecurityPoolSettlement.sol';
import { SecurityPoolSettlementBook } from './SecurityPoolSettlementBook.sol';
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

	/// @dev Fixed questions retain their inherited cutoff through unrelated forks,
	/// including questions with trader shares but no reporter deposits or game.
	function fixedQuestionFinalAfter(address authority, uint248 universe, uint256 questionId) internal view returns (uint48) {
		ISecurityPool root = ISecurityPool(authority);
		(SecurityPoolReporterLedger.Question memory reporter, ) = root.reporters().question(universe, questionId);
		if (reporter.finalAfter != 0) return reporter.finalAfter;
		// Every security pool has settlement custody from creation; an authority without one has no fixed claims.
		SecurityPoolSettlement settlement = root.settlement();
		if (address(settlement) == address(0)) return 0;
		uint64 bookId = settlement.bookIds(universe);
		if (bookId == 0) return 0;
		(SecurityPoolSettlementBook.Question memory claim, ) = settlement.ledger().question(bookId, questionId);
		return claim.finalAfter;
	}

	function balance(address questionLedger) internal view returns (uint256) {
		return balance(ledger(questionLedger));
	}

	function balance(ISecurityPoolReporterLedger custody) internal view returns (uint256) {
		return custody.balanceOfGame(address(this));
	}

	/// @dev `authority` is `securityPool(questionLedger)` and `finalAfter` is already normalized.
	function receiveDeposit(address authority, address questionLedger, address tokenAddress, uint256 amountAttoRep, uint48 finalAfter) internal {
		ISecurityPoolReporterLedger custody = _ledgerOf(authority);
		IERC20(tokenAddress).safeTransfer(address(custody), amountAttoRep);
		custody.depositAndScheduleFinality(address(this), amountAttoRep, _finalityInSecurityPoolTime(authority, questionLedger, finalAfter));
	}

	function transfer(address questionLedger, address recipient, uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		transfer(ledger(questionLedger), recipient, amountAttoRep);
	}

	function transfer(ISecurityPoolReporterLedger custody, address recipient, uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		custody.transferFromGame(address(this), recipient, amountAttoRep);
	}

	function scheduleFinality(address questionLedger, uint48 finalAfter) internal {
		address authority = securityPool(questionLedger);
		finalAfter = normalizeFinalAfter(finalAfter);
		_ledgerOf(authority).scheduleFinality(address(this), _finalityInSecurityPoolTime(authority, questionLedger, finalAfter));
		ISecurityPool(authority).onQuestionFinalityChanged(finalAfter);
	}

	/// @dev `finalAfter` is already normalized.
	function _finalityInSecurityPoolTime(address authority, address questionLedger, uint48 finalAfter) private view returns (uint48) {
		return
			finalAfter == 0
				? 0
				: ISecurityPool(authority).forkController().securityPoolTimeForNative(IQuestionLedger(payable(questionLedger)).universeId(), finalAfter);
	}
	function normalizeFinalAfter(uint48 finalAfter) internal view returns (uint48) {
		return finalAfter != 0 && finalAfter < block.timestamp ? CheckedCast.toUint48(block.timestamp) : finalAfter;
	}
}
