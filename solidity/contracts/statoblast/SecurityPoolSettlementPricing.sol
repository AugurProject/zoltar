// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { SecurityPoolSettlementState } from './SecurityPoolSettlementState.sol';
import { SecurityPoolSettlementMath as SettlementMath } from './SecurityPoolSettlementMath.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';

/// @notice Cash-index pricing and representable-domain checks for settlement claim weights.
abstract contract SecurityPoolSettlementPricing is SecurityPoolSettlementState {
	uint256 internal constant EXCHANGE_RATE_SCALE = 1e18;
	uint256 internal constant UNIT_SCALE = SettlementMath.SCALE;
	uint256 internal constant RECOVERY_SCALE = 1 << 128;
	uint256 public immutable minimumOutcomeExchangeRate;
	/// @notice Smallest nonzero outcome supply a question may keep while it can still mint.
	/// @dev Rounding against the entrant moves at most one share's value per mint or burn. A floor on
	/// supply bounds how fast that drift can inflate one share's value or its recovery REP.
	uint256 public immutable minimumLiveOutcomeSupply;

	constructor(uint256 minimumExchangeRate, uint256 minimumLiveSupply) {
		require(minimumExchangeRate > 0 && minimumExchangeRate <= EXCHANGE_RATE_SCALE, 'Invalid minimum exchange rate');
		require(minimumLiveSupply > 0, 'Invalid minimum outcome supply');
		minimumOutcomeExchangeRate = minimumExchangeRate;
		minimumLiveOutcomeSupply = minimumLiveSupply;
	}
	function scaledQuestion(uint64 bookId, uint256 questionId) public view virtual returns (Question memory, uint64);
	function _scaledRecovery(uint64 bookId, Book storage book, uint256 questionId, Question memory state) internal view virtual returns (uint256);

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
	/// @dev INV-04: target allocation is at most (RECOVERY_SCALE - 1) * UNIT_SCALE.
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
		creditedUnits = _mintUnits(bookId, book, cashAttoEth);
		if (state.outcomeSupplyAttoShares == 0) {
			require(state.units == 0, 'Outcome accounting mismatch');
			outcomeShares = cashAttoEth;
		} else {
			uint256 value = SettlementMath.scaledValue(state.units, _netCash(bookId, book), book.units);
			require(Math.mulDiv(value, EXCHANGE_RATE_SCALE / UNIT_SCALE, state.outcomeSupplyAttoShares) >= minimumOutcomeExchangeRate, 'Outcome exchange below minimum');
			outcomeShares = Math.mulDiv(creditedUnits, state.outcomeSupplyAttoShares, state.units);
			// outcomeShares * units / supply <= the purchased units, so the ceiling never exceeds them.
			creditedUnits = Math.mulDiv(outcomeShares, state.units, state.outcomeSupplyAttoShares, Math.Rounding.Ceil);
		}
		_requireMintFloor(state.outcomeSupplyAttoShares, outcomeShares);
	}
	/// @dev An opening mint reaches the floor. A remainder below it, left by a redemption while
	/// finality was scheduled, never reopens to mints.
	function _requireMintFloor(uint256 supply, uint256 minted) private view {
		uint256 floor = minimumLiveOutcomeSupply;
		_requireSupplyFloor(supply == 0 ? minted >= floor : supply >= floor);
	}
	/// @dev While mints remain open, a partial exit keeps the supply floor. Closed mints, or a supply
	/// already below the floor that _requireMintFloor keeps closed, leave every exit free.
	function _requireExitFloor(uint256 supply, uint256 burned, bool mintsClosed) internal view {
		uint256 floor = minimumLiveOutcomeSupply;
		uint256 remaining = supply - burned;
		_requireSupplyFloor(mintsClosed || supply < floor || remaining == 0 || remaining >= floor);
	}
	function _requireSupplyFloor(bool allowed) private pure {
		require(allowed, 'Outcome supply below minimum');
	}
	function quoteMintPrincipal(uint64 bookId, uint256 questionId, uint256 cashAttoEth) external view returns (uint256) {
		(uint256 shares, Question memory state, uint256 creditedUnits) = _quoteMint(bookId, questionId, cashAttoEth);
		Book storage book = _book(bookId);
		uint256 increment = SettlementMath.principal(state.feePrincipalAttoEth, state.outcomeSupplyAttoShares, shares, creditedUnits);
		// The minted question principal must stay below the REP precision bound.
		require(state.feePrincipalAttoEth + increment < RECOVERY_SCALE, 'Settlement principal too large');
		return
			book.units == 0
				? cashAttoEth
				: SettlementMath.rawValue(increment, _netCash(bookId, book), book.units, Math.Rounding.Ceil);
	}
	function quoteMintRecoveryRep(uint64 bookId, uint256 questionId, uint256 cashAttoEth) public view returns (uint256) {
		(uint256 addedShares, Question memory state, ) = _quoteMint(bookId, questionId, cashAttoEth);
		return _mintRecoveryRep(bookId, _book(bookId), questionId, state, addedShares);
	}
	function _mintRecoveryRep(uint64 bookId, Book storage book, uint256 questionId, Question memory state, uint256 addedShares) internal view returns (uint256) {
		if (state.outcomeSupplyAttoShares == 0) return 0;
		uint256 entitlement = _mintEntitlement(bookId, book, questionId, state);
		// A quotient of at least 2^256 would require at least 2^128 attoREP.
		(uint256 high, ) = Math.mul512(entitlement, addedShares);
		require(high < state.outcomeSupplyAttoShares, 'Recovery REP too large');
		uint256 scaled = Math.mulDiv(entitlement, addedShares, state.outcomeSupplyAttoShares);
		uint256 recoveryAttoRep = scaled / RECOVERY_SCALE;
		if (scaled % RECOVERY_SCALE != 0 || mulmod(entitlement, addedShares, state.outcomeSupplyAttoShares) != 0)
			recoveryAttoRep++;
		require(recoveryAttoRep < RECOVERY_SCALE - book.recoveryAttoRep, 'Recovery REP too large');
		return recoveryAttoRep;
	}
	function _mintEntitlement(uint64 bookId, Book storage book, uint256 questionId, Question memory state) internal view returns (uint256) {
		return
			state.units == book.units
				? book.recoveryAttoRep * RECOVERY_SCALE
				: _scaledRecovery(bookId, book, questionId, state);
	}
	function _mintUnits(uint64 bookId, Book storage book, uint256 cash) internal view returns (uint256 added) {
		require(cash < RECOVERY_SCALE - book.cashAttoEth, 'Settlement cash too large');
		added = SettlementMath.mintUnits(cash, book.units, _netCash(bookId, book));
		require(added < RECOVERY_SCALE - book.units, 'Settlement units too large');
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
}
