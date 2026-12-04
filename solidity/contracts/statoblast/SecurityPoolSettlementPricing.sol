// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolSettlementState } from './SecurityPoolSettlementState.sol';
import { SecurityPoolSettlementMath as SettlementMath } from './SecurityPoolSettlementMath.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';

/// @notice Cash-index pricing and representable-domain checks for settlement claim weights.
abstract contract SecurityPoolSettlementPricing is SecurityPoolSettlementState {
	uint256 internal constant EXCHANGE_RATE_SCALE = 1e18;
	uint256 internal constant UNIT_SCALE = SettlementMath.SCALE;
	/// @dev Exclusive bound of book cash, claim units and fee principal.
	uint256 internal constant AMOUNT_BOUND = 1 << 128;
	uint256 public immutable minimumOutcomeExchangeRate;

	event AggregateFeesAccrued(uint64 indexed bookId, uint48 securityPoolTimestamp, uint256 cashAttoEth);

	constructor(uint256 minimumExchangeRate) {
		require(minimumExchangeRate > 0 && minimumExchangeRate <= EXCHANGE_RATE_SCALE, 'Invalid minimum exchange rate');
		minimumOutcomeExchangeRate = minimumExchangeRate;
	}
	function scaledQuestion(uint64 bookId, uint256 questionId) public view virtual returns (Question memory, uint64);

	/// @notice Units remain claim weights; principal and scaled rates are cash equivalents.
	function question(uint64 bookId, uint256 questionId) external view returns (Question memory state, uint64 frozenBookId) {
		(state, frozenBookId) = scaledQuestion(bookId, questionId);
		Book storage book = _book(bookId);
		uint256 units = frozenBookId == 0 ? book.units : frozenBooks[frozenBookId].units;
		uint256 net = frozenBookId == 0 ? _netCash(bookId, book) : frozenBooks[frozenBookId].cashAttoEth * UNIT_SCALE;
		state.units = _descaled(state.units);
		state.feePrincipalAttoEth = SettlementMath.rawValue(state.feePrincipalAttoEth, net, units, Math.Rounding.Ceil);
		state.feeRateAttoEthPerSecond = SettlementMath.scaledValue(state.feeRateAttoEthPerSecond, net, units);
	}
	/// @dev INV-04: target allocation is at most (AMOUNT_BOUND - 1) * UNIT_SCALE.
	/// Targets start at 1:1 or snapshot funded cash/units. Underfunded forks inherit them.
	/// Funded mints round units down and cap cash; all other unit changes decrease units.
	/// Fee remainders stay below UNIT_SCALE, so the helper's scaled intermediate fits.
	function requiredCash(uint64 bookId) public view returns (uint256) {
		Book storage book = _book(bookId);
		FundingTarget storage target = fundingTargets[bookId];
		return SettlementMath.requiredCash(book.units, target.numerator, target.denominator, feeRemainders[bookId]);
	}
	function isCashFunded(uint64 bookId) public view returns (bool) {
		return _book(bookId).cashAttoEth >= requiredCash(bookId);
	}
	function requiredForkCash(uint64 bookId) public view returns (uint256) {
		Book storage book = _book(bookId);
		FundingTarget memory target = _childTarget(bookId, book);
		return SettlementMath.requiredCash(book.units, target.numerator, target.denominator, 0);
	}
	function _childTarget(uint64 bookId, Book storage book) internal view returns (FundingTarget memory) {
		return
			book.units != 0 && isCashFunded(bookId)
				? FundingTarget(book.cashAttoEth * UNIT_SCALE, book.units)
				: fundingTargets[bookId];
	}
	function quoteMint(uint64 bookId, uint256 questionId, uint256 cashAttoEth) public view returns (uint256 outcomeShares) {
		(outcomeShares, , ) = _quoteMint(bookId, questionId, cashAttoEth);
	}
	/// @dev The minted shares with the question state and the claim units the mint credits.
	/// An existing question credits only the units its whole minted shares are worth, rounded up for the
	/// incumbents. The purchased fraction of a share is not a gift to them: if it were, a sole holder could
	/// ratchet one share's value without bound by buying just under two shares and redeeming one (#1832).
	function _quoteMint(uint64 bookId, uint256 questionId, uint256 cashAttoEth) internal view returns (uint256 outcomeShares, Question memory state, uint256 creditedUnits) {
		Book storage book = _activeBook(bookId);
		require(isCashFunded(bookId), 'Settlement in runoff');
		uint64 frozenBookId;
		(state, frozenBookId) = scaledQuestion(bookId, questionId);
		require(frozenBookId == 0 && state.finalAfter == 0, 'Settlement mint closed');
		uint256 addedUnits = _mintUnits(bookId, book, cashAttoEth);
		if (state.outcomeSupplyAttoShares == 0) {
			require(state.units == 0, 'Outcome accounting mismatch');
			return (cashAttoEth, state, addedUnits);
		}
		uint256 value = SettlementMath.scaledValue(state.units, _netCash(bookId, book), book.units);
		require(Math.mulDiv(value, EXCHANGE_RATE_SCALE / UNIT_SCALE, state.outcomeSupplyAttoShares) >= minimumOutcomeExchangeRate, 'Outcome exchange below minimum');
		outcomeShares = Math.mulDiv(addedUnits, state.outcomeSupplyAttoShares, state.units);
		// outcomeShares * units / supply <= addedUnits, so the ceiling never exceeds the purchased units.
		creditedUnits = Math.mulDiv(outcomeShares, state.units, state.outcomeSupplyAttoShares, Math.Rounding.Ceil);
	}
	function quoteMintPrincipal(uint64 bookId, uint256 questionId, uint256 cashAttoEth) external view returns (uint256) {
		(uint256 shares, Question memory state, uint256 creditedUnits) = _quoteMint(bookId, questionId, cashAttoEth);
		Book storage book = _book(bookId);
		uint256 increment = SettlementMath.principal(state.feePrincipalAttoEth, state.outcomeSupplyAttoShares, shares, creditedUnits);
		require(state.feePrincipalAttoEth + increment < AMOUNT_BOUND, 'Settlement principal too large');
		return
			book.units == 0
				? cashAttoEth
				: SettlementMath.rawValue(increment, _netCash(bookId, book), book.units, Math.Rounding.Ceil);
	}
	function _mintUnits(uint64 bookId, Book storage book, uint256 cash) internal view returns (uint256 added) {
		require(cash < AMOUNT_BOUND - book.cashAttoEth, 'Settlement cash too large');
		added = SettlementMath.mintUnits(cash, book.units, _netCash(bookId, book));
		require(added < AMOUNT_BOUND - book.units, 'Settlement units too large');
	}
	/// @dev Reported units: full-precision claim weights rounded up to whole units.
	function _descaled(uint256 scaledUnits) internal pure returns (uint256) {
		return Math.ceilDiv(scaledUnits, UNIT_SCALE);
	}
	function _netCash(uint64 bookId, Book storage book) internal view returns (uint256) {
		return SettlementMath.netCash(book.cashAttoEth, feeRemainders[bookId]);
	}
	function _feeBudget(uint64 bookId, Book storage book, Question memory state) internal view returns (uint256) {
		return
			SettlementMath.feeBudget(state.units, state.outcomeSupplyAttoShares, minimumOutcomeExchangeRate, _netCash(bookId, book), book.units);
	}
	function _book(uint64 bookId) internal view returns (Book storage book) {
		require(bookId != 0 && bookId <= lastBookId, 'Unknown settlement book');
		return books[bookId];
	}
	function _activeBook(uint64 bookId) internal view returns (Book storage book) {
		book = _book(bookId);
		require(!book.isSealed, 'Settlement book sealed');
	}

	/// @dev Move `units` of claim weight to the fee escrow at the net cash index.
	function _chargeFees(uint64 bookId, Book storage book, uint256 units) internal returns (uint256 cashAttoEth) {
		uint256 remainder;
		(cashAttoEth, remainder) = SettlementMath.feeCash(units, _netCash(bookId, book), book.units, feeRemainders[bookId]);
		book.units -= units;
		feeRemainders[bookId] = remainder;
		_escrowFees(bookId, book, cashAttoEth);
	}

	/// @dev Rounding dust is scaled cash that backs no unit. It joins the fee carry, which moves every
	/// whole raw unit to fee escrow. Without this, repeated dust could compound a dust-only book's
	/// cash index until purchases lose unit precision. A mint's dust also holds the purchased fraction
	/// of a share, so it can exceed one raw unit.
	/// The escrow arises even while fee accrual is disabled, and only Services can collect it: every
	/// caller that reaches this on a funded book must collect through Services in the same transaction,
	/// or the next fork seal reverts on uncollected fees.
	function _carryDust(uint64 bookId, Book storage book, uint256 dust) internal {
		uint256 carry = feeRemainders[bookId] + dust;
		// Every caller accrues fees first, so the book clock is the current one.
		_escrowFees(bookId, book, carry / UNIT_SCALE);
		feeRemainders[bookId] = carry % UNIT_SCALE;
	}

	/// @dev Move raw cash from the book to fee escrow and report it at the book clock.
	function _escrowFees(uint64 bookId, Book storage book, uint256 cashAttoEth) internal {
		if (cashAttoEth == 0) return;
		book.cashAttoEth -= cashAttoEth;
		book.feeCashAttoEth += cashAttoEth;
		emit AggregateFeesAccrued(bookId, book.securityPoolTimestamp, cashAttoEth);
	}
}
