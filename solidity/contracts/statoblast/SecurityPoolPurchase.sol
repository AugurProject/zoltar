// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { SecurityPoolSettlement } from './SecurityPoolSettlement.sol';
import { SecurityPoolSettlementBook } from './SecurityPoolSettlementBook.sol';
import { SecurityPoolUtils } from './SecurityPoolUtils.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';

interface ISecurityPoolPurchaseRoot {
	function capitalLedger(uint248 universeId) external view returns (SecurityPoolCapitalLedger);
	function settlement() external view returns (SecurityPoolSettlement);
	function forkController() external view returns (address);
	function annualFeeBps() external view returns (uint256);
	function minimumPurchaseFeeAttoEth() external view returns (uint256);
	function purchaseFeePeriod() external view returns (uint48);
	function resolutionFeePeriod() external view returns (uint48);
	function sourceGame(uint248 universeId, uint256 questionId) external view returns (address);
}
interface IPurchaseForkReadiness {
	function isReady(uint248 universeId) external view returns (bool);
}

/// @notice Read-only purchase, capacity, and linear fee quotes.
contract SecurityPoolPurchase {
	address public immutable securityPool;
	constructor(address authority) {
		securityPool = authority;
	}
	/// @notice The purchase fee is `purchaseFeePeriod` of holding fee on the cash a purchase adds, or on
	/// its principal when that is smaller, at least the minimum purchase fee. It vests over that period.
	/// @dev A decayed question's principal increment exceeds the cash added; the cash is the risk
	/// providers newly underwrite, so it caps the basis.
	/// @dev Quotes use the current central checkpoint. The transaction checkpoints
	/// again before enforcing the caller's total raw-collateral budget.
	function purchaseQuote(uint248 universeId, uint256 questionId, uint256 cash) external view returns (uint256 fee) {
		ISecurityPoolPurchaseRoot root = ISecurityPoolPurchaseRoot(securityPool);
		SecurityPoolSettlement engine = root.settlement();
		uint256 principal = engine.ledger().quoteMintPrincipal(engine.bookIds(universeId), questionId, cash);
		fee = Math.max(root.minimumPurchaseFeeAttoEth(), _periodFee(Math.min(cash, principal), root.annualFeeBps(), root.purchaseFeePeriod()));
	}
	function _periodFee(uint256 principal, uint256 annualFeeBps, uint48 period) private pure returns (uint256) {
		return
			Math.mulDiv(principal, annualFeeBps * period, SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil);
	}
	function quoteMintRecoveryRep(uint248 universeId, uint256 questionId, uint256 cash) external view returns (uint256) {
		SecurityPoolSettlement engine = ISecurityPoolPurchaseRoot(securityPool).settlement();
		return engine.ledger().quoteMintRecoveryRep(engine.bookIds(universeId), questionId, cash);
	}
	function availableMintCapacity(uint248 universeId) external view returns (uint256) {
		ISecurityPoolPurchaseRoot root = ISecurityPoolPurchaseRoot(securityPool);
		address coordinator = root.forkController();
		if (coordinator == address(0) || !IPurchaseForkReadiness(coordinator).isReady(universeId)) return 0;
		SecurityPoolCapitalLedger capital = root.capitalLedger(universeId);
		if (capital.zoltar().getForkTime(universeId) != 0 || !capital.isPriceValid()) return 0;
		SecurityPoolSettlement engine = root.settlement();
		SecurityPoolSettlementBook book = engine.ledger();
		uint64 bookId = engine.bookIds(universeId);
		if (!book.isCashFunded(bookId)) return 0;
		uint256 active = capital.commitmentIndex().eligibleActiveCommitment(capital.conservativePrice());
		uint256 demand = capital.demandAttoEth();
		return active > demand ? active - demand : 0;
	}
	function feeStream(IQuestionLedger pool) external view returns (uint96 rate, uint48 stop) {
		ISecurityPoolPurchaseRoot root = ISecurityPoolPurchaseRoot(securityPool);
		SecurityPoolSettlement engine = root.settlement();
		uint248 universeId = pool.universeId();
		uint256 questionId = pool.questionId();
		if (address(pool.escalationGame()) != address(0)) return (0, 0);
		if (root.sourceGame(universeId, questionId) != address(0)) return (0, 0);
		uint48 nativeTime = engine.feeTimestamp(universeId);
		SecurityPoolSettlementBook book = engine.ledger();
		uint64 bookId = engine.bookIds(universeId);
		(SecurityPoolSettlementBook.Question memory question, ) = book.scaledQuestion(bookId, questionId);
		if (question.finalAfter != 0) return (0, 0);
		// Round the stream up so truncation never undercharges the underwriters.
		uint256 calculated = Math.mulDiv(question.feePrincipalAttoEth, root.annualFeeBps(), SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil);
		require(calculated <= type(uint96).max, 'Question fee domain exceeded');
		// The budget keeps the question's resolution fee in reserve, so reporting can always charge it.
		uint256 budget = book.scaledAvailableFeeBudget(bookId, questionId);
		uint256 reserve = _periodFee(question.feePrincipalAttoEth, root.annualFeeBps(), root.resolutionFeePeriod());
		// Normalization stops a zero rate and bounds the end by the budget and fee horizon.
		return
			book.normalizeFeeStream(uint96(calculated), type(uint48).max, nativeTime, budget > reserve ? budget - reserve : 0);
	}
}
