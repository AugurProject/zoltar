// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { Collateral } from '../Collateral.sol';
import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { Zoltar } from '../Zoltar.sol';
import { SecurityPoolSettlementBook } from './SecurityPoolSettlementBook.sol';
import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';

interface ISecurityPoolForkAuthority {
	function forkController() external view returns (address);
	function capitalLedger(uint248 universeId) external view returns (SecurityPoolCapitalLedger);
	function zoltar() external view returns (Zoltar);
	function securityPoolTime(uint248 universeId) external view returns (uint48);
	function securityPoolTimeForNative(uint248 universeId, uint48 nativeTimestamp) external view returns (uint48);
}

/// @notice Actual ERC20 custody for the security pool's virtual question and branch settlement books.
/// @dev The immutable security pool authenticates native callbacks, decides fee policy and supplies
/// its monotonic security pool clock. Every returned earned fee is transferred to that authority;
/// it must credit old underwriting weights before changing commitments or accepted prices.
contract SecurityPoolSettlement {
	using SafeERC20Ops for IERC20;
	/// @dev The basis-point denominator over one year in seconds.
	uint256 private constant RESOLUTION_FEE_DENOMINATOR = 10_000 * 365 days;
	address public immutable securityPool;
	IERC20 public immutable collateralToken;
	address public services;
	SecurityPoolSettlementBook public ledger;
	bool private entered;

	struct QuestionSource {
		uint248 universeId;
		uint256 questionId;
		bool registered;
	}

	struct Snapshot {
		uint256 outcomeSupplyAttoShares;
		uint256 questionCashAttoEth;
		uint256 questionRecoveryAttoRep;
		uint256 demandAttoEth;
		uint256 earnedFeesAttoEth;
		uint48 timestamp;
	}

	uint256 public pendingServiceFees;
	mapping(address => QuestionSource) public questions;

	struct UniverseSettlement {
		uint64 bookId;
		IERC20 recoveryToken;
		uint256 availableForkCashAttoEth;
		uint256 availableForkRecoveryAttoRep;
	}
	mapping(uint248 => UniverseSettlement) public universes;

	function bookIds(uint248 universeId) external view returns (uint64) {
		return universes[universeId].bookId;
	}

	event SettlementRepaired(uint248 indexed universeId, address indexed sponsor, uint256 cashAttoEth);
	event RecoveryRepFunded(uint248 indexed universeId, uint256 indexed questionId, address indexed payer, uint256 amountAttoRep);
	event RecoveryRepPaid(uint248 indexed universeId, uint256 indexed questionId, address indexed recipient, uint256 amountAttoRep);

	constructor(address authority, IERC20 token) {
		require(address(token).code.length != 0, 'Collateral token missing');
		collateralToken = token;
		require(authority != address(0), 'Invalid settlement authority');
		securityPool = authority;
	}

	modifier onlySecurityPool() {
		require(msg.sender == securityPool || msg.sender == services, 'Only security pool');
		_;
	}

	modifier onlyForkAuthority() {
		require(msg.sender == securityPool || (securityPool.code.length != 0 && msg.sender == ISecurityPoolForkAuthority(securityPool).forkController()), 'Only security pool fork authority');
		_;
	}

	modifier nonReentrant() {
		require(!entered, 'Settlement reentry');
		entered = true;
		_;
		entered = false;
	}

	function authorizeServices(address serviceAuthority) external {
		require(msg.sender == securityPool, 'Only security pool');
		require(services == address(0) && serviceAuthority != address(0), 'Settlement services initialized');
		services = serviceAuthority;
	}

	function initialize(SecurityPoolSettlementBook book) external onlySecurityPool {
		require(address(ledger) == address(0) && address(book) != address(0), 'Settlement ledger initialized');
		require(book.securityPool() == address(this), 'Incorrect settlement ledger authority');
		ledger = book;
	}

	/// @dev The new book starts with fee accrual disabled.
	function registerUniverse(uint248 universeId, uint48 timestamp) external onlySecurityPool {
		require(universes[universeId].bookId == 0, 'Settlement universe registered');
		universes[universeId].bookId = ledger.createBook(timestamp);
	}

	function registerQuestion(address pool, uint248 universeId, uint256 questionId) external onlySecurityPool {
		require(pool != address(0) && !questions[pool].registered, 'Settlement question registered');
		_bookId(universeId);
		questions[pool] = QuestionSource({universeId: universeId, questionId: questionId, registered: true});
	}

	/// @notice Services funds `cash` collateral to this custody before the native pool callback;
	/// the native question ledger enforces the buyer's share slippage bound.
	function mintWithRecoveryRep(address pool, address payer, uint256 cash, uint256 maximumRecoveryAttoRep, uint48 timestamp) external onlySecurityPool nonReentrant returns (uint256 shares, Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		uint256 recoveryAttoRep;
		(shares, recoveryAttoRep) = ledger.mintWithRecoveryRep(bookId, source.questionId, cash, timestamp);
		require(recoveryAttoRep <= maximumRecoveryAttoRep, 'Recovery REP exceeds budget');
		if (recoveryAttoRep != 0) {
			Collateral.pull(universes[source.universeId].recoveryToken, payer, address(this), recoveryAttoRep);
			emit RecoveryRepFunded(source.universeId, source.questionId, payer, recoveryAttoRep);
		}
		snapshot = _snapshot(source, bookId, _collectFees(bookId));
	}

	function redeem(address pool, address recipient, uint256 shares, uint48 timestamp) external onlySecurityPool nonReentrant returns (uint256 cashAttoEth, Snapshot memory snapshot) {
		require(recipient != address(0), 'Invalid settlement recipient');
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		uint256 recoveryAttoRep;
		(cashAttoEth, , recoveryAttoRep) = ledger.redeem(bookId, source.questionId, shares, timestamp);
		snapshot = _snapshot(source, bookId, _collectFees(bookId));
		_payRecoveryRep(source, recipient, recoveryAttoRep);
		Collateral.send(collateralToken, recipient, cashAttoEth);
	}

	/// @notice Reserve a mature ledger claim even if its native child pool has not been deployed.
	function finalizeQuestion(uint248 universeId, uint256 questionId) external {
		(ISecurityPoolForkAuthority root, SecurityPoolCapitalLedger capital) = _unforkedCapital(universeId);
		uint64 bookId = _bookId(universeId);
		capital.checkpoint();
		ledger.finalizeQuestion(bookId, questionId, root.securityPoolTime(universeId));
		capital.checkpoint();
	}

	function checkpointQuestion(address pool, uint48 timestamp) external onlySecurityPool nonReentrant returns (Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		// A sealed book ignores the finalization.
		ledger.finalizeQuestion(bookId, source.questionId, timestamp);
		return _snapshot(source, bookId, _collectFees(bookId));
	}

	function replaceFeeStream(address pool, uint96 rateAttoEthPerSecond, uint48 end, uint48 timestamp) external onlySecurityPool nonReentrant returns (Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		ledger.replaceFeeStream(bookId, source.questionId, rateAttoEthPerSecond, end, timestamp);
		return _snapshot(source, bookId, _collectFees(bookId));
	}

	/// @notice Reporting stops its time fee, charges its one resolution fee and installs a bound irreversible deadline.
	/// @return snapshot Its earned fees include `resolutionFeeAttoEth`.
	/// @param resolutionFeeNumerator The annual fee in basis points times the resolution-fee period in seconds.
	function scheduleFinality(address pool, uint48 finalAfter, uint48 timestamp, uint256 resolutionFeeNumerator) external onlySecurityPool nonReentrant returns (Snapshot memory snapshot, uint256 resolutionFeeAttoEth) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		(SecurityPoolSettlementBook.Question memory state, ) = ledger.scaledQuestion(bookId, source.questionId);
		uint256 units = Math.mulDiv(state.feePrincipalAttoEth, resolutionFeeNumerator, RESOLUTION_FEE_DENOMINATOR, Math.Rounding.Ceil);
		resolutionFeeAttoEth = ledger.scheduleFinality(bookId, source.questionId, finalAfter, timestamp, units);
		snapshot = _snapshot(source, bookId, _collectFees(bookId));
	}

	function checkpointUniverse(uint248 universeId, uint48 timestamp) external onlySecurityPool nonReentrant returns (uint256 earnedFeesAttoEth, uint256 demandAttoEth) {
		uint64 bookId = _bookId(universeId);
		// A sealed book ignores the checkpoint.
		ledger.checkpointFees(bookId, timestamp);
		Snapshot memory collected = _collectFees(bookId);
		return (collected.earnedFeesAttoEth, collected.demandAttoEth);
	}

	function setFeesEnabled(uint248 universeId, bool enabled, uint48 timestamp) external onlySecurityPool nonReentrant returns (uint256 earnedFeesAttoEth, uint256 demandAttoEth) {
		uint64 bookId = _bookId(universeId);
		ledger.setFeeAccrualEnabled(bookId, enabled, timestamp);
		Snapshot memory collected = _collectFees(bookId);
		return (collected.earnedFeesAttoEth, collected.demandAttoEth);
	}

	function feeTimestamp(uint248 universeId) external view returns (uint48) {
		return ledger.feeTimestamp(_bookId(universeId));
	}

	function setFeeClock(uint248 universeId, uint48 nativeTimestamp) external onlyForkAuthority nonReentrant {
		ledger.setFeeClock(_bookId(universeId), nativeTimestamp);
	}

	/// @dev Capital.freeze checkpoints every fee through the fork time before sealing, so none remain.
	function sealUniverse(uint248 universeId, uint48 timestamp) external onlyForkAuthority nonReentrant returns (uint256 cashAttoEth, uint256 units, uint256 recoveryAttoRep) {
		uint64 bookId = _bookId(universeId);
		ledger.sealForFork(bookId, timestamp);
		// Collecting fees changes only the fee escrow, never the book's cash.
		cashAttoEth = _collectFees(bookId).demandAttoEth;
		units = ledger.scaledUnits(bookId);
		recoveryAttoRep = ledger.recoveryRep(bookId);
		universes[universeId].availableForkCashAttoEth = cashAttoEth;
		universes[universeId].availableForkRecoveryAttoRep = recoveryAttoRep;
	}

	/// @notice Fund one child's claim basket with assigned collateral and forfeited child REP.
	/// @dev Pull repairAuctionCash collateral tokens from the fork authority. Only assigned source
	/// cash consumes the parent's balance; old recovery REP, and unsold auction REP when the
	/// sale did not raise the whole shortfall, stay claims.
	function createChildUniverse(uint248 sourceUniverseId, uint248 childUniverseId, uint256 parentContributionAttoEth, IERC20 recoveryToken, uint256 recoveryAttoRep, uint256 repairAuctionCash) external onlyForkAuthority nonReentrant returns (uint64 bookId) {
		require(universes[childUniverseId].bookId == 0, 'Settlement universe registered');
		uint256 available = universes[sourceUniverseId].availableForkCashAttoEth;
		require(parentContributionAttoEth <= available, 'Fork settlement cash insufficient');
		universes[sourceUniverseId].availableForkCashAttoEth = available - parentContributionAttoEth;
		Collateral.pull(collateralToken, msg.sender, address(this), repairAuctionCash);
		bookId = ledger.createChildBook(_bookId(sourceUniverseId), parentContributionAttoEth + repairAuctionCash, recoveryAttoRep);
		universes[childUniverseId].bookId = bookId;
		universes[childUniverseId].recoveryToken = recoveryToken;
		if (recoveryAttoRep != 0) recoveryToken.safeTransferFrom(msg.sender, address(this), recoveryAttoRep);
	}

	/// @notice A fork fixes its triggering question even before a native child pool exists.
	function fixInheritedQuestionFinality(uint248 universeId, uint256 questionId, uint48 finalAfter) external onlyForkAuthority nonReentrant {
		uint64 bookId = _bookId(universeId);
		(, uint64 frozenBookId) = ledger.scaledQuestion(bookId, questionId);
		if (frozenBookId != 0) return;
		(, , , uint48 timestamp, ) = ledger.totals(bookId);
		ledger.scheduleFinality(bookId, questionId, finalAfter, timestamp, 0);
	}

	/// @notice Transfer an explicit part of unassigned source cash to the security pool's recovery book.
	function withdrawForkRecoveryCash(uint248 universeId, uint256 cashAttoEth) external onlyForkAuthority nonReentrant {
		require(cashAttoEth <= universes[universeId].availableForkCashAttoEth, 'Fork settlement cash insufficient');
		universes[universeId].availableForkCashAttoEth -= cashAttoEth;
		Collateral.send(collateralToken, msg.sender, cashAttoEth);
	}

	/// @notice Migrate only live claim REP once; finalized source REP stays payable.
	function withdrawForkRecoveryRep(uint248 universeId) external onlyForkAuthority nonReentrant {
		uint256 recoveryAttoRep = universes[universeId].availableForkRecoveryAttoRep;
		universes[universeId].availableForkRecoveryAttoRep = 0;
		if (recoveryAttoRep != 0) universes[universeId].recoveryToken.safeTransfer(msg.sender, recoveryAttoRep);
	}

	function snapshotQuestion(address pool) external view returns (Snapshot memory) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		Snapshot memory snapshot;
		(snapshot.demandAttoEth, , , snapshot.timestamp, ) = ledger.totals(bookId);
		return _snapshot(source, bookId, snapshot);
	}

	/// @notice Scheduled claims have already stopped their holding-fee stream.
	function isQuestionScheduled(address pool) external view returns (bool) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		(SecurityPoolSettlementBook.Question memory state, ) = ledger.scaledQuestion(bookId, source.questionId);
		return state.finalAfter != 0;
	}

	function quoteRedemption(address pool, uint256 shares) external view returns (uint256 cashAttoEth) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		(cashAttoEth, ) = ledger.quoteRedemption(bookId, source.questionId, shares);
	}

	/// @notice Quote a redemption at the question's current security pool clock.
	function quoteRedemptionAt(address pool, uint256 shares) external view returns (uint256 cashAttoEth) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		ISecurityPoolForkAuthority root = ISecurityPoolForkAuthority(securityPool);
		uint48 securityPoolTimestamp = root.securityPoolTime(source.universeId);
		SecurityPoolCapitalLedger capital = root.capitalLedger(source.universeId);
		uint48 through =
			capital.importing()
				? securityPoolTimestamp
				: root.securityPoolTimeForNative(source.universeId, uint48(Math.min(capital.effectiveTime(), capital.priceValidUntil())));
		(cashAttoEth, ) = ledger.quoteRedemptionThrough(bookId, source.questionId, shares, securityPoolTimestamp, through);
	}

	function quoteRecoveryRep(address pool, uint256 shares) external view returns (uint256) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		return ledger.quoteRecoveryRep(bookId, source.questionId, shares);
	}

	/// @notice Restore an impaired branch by replacing its entire active cash
	/// deficit while preserving every inherited recovery REP entitlement.
	/// This is a donation: no shares, commitments or REP are paid to the sponsor.
	/// The deficit is read after the checkpoint, so redemptions and finality that
	/// move it before inclusion do not invalidate a donor's bounded transaction.
	/// @param maximumCashAttoEth Largest deficit the sponsor agrees to supply.
	/// @return cashAttoEth The live deficit pulled from the sponsor.
	function topUp(uint248 universeId, uint256 maximumCashAttoEth) external returns (uint256 cashAttoEth) {
		// Checkpoint before taking the custody lock: capital's normal callback
		// enters this settlement to pause stale time and protect finalized claims.
		(, SecurityPoolCapitalLedger capital) = _unforkedCapital(universeId);
		capital.checkpoint();
		uint64 bookId = _bookId(universeId);
		(, , , uint48 timestamp, ) = ledger.totals(bookId);
		// Protect already-final claims at the old exchange rate, then release
		// their capital demand before the donation reprices the live basket.
		if (ledger.freezeMatured(bookId, timestamp) != 0) capital.checkpoint();
		cashAttoEth = _repair(universeId, maximumCashAttoEth);
		// The custody lock is released before capital synchronizes the repaired
		// cash demand through its ordinary settlement callback.
		capital.checkpoint();
	}

	/// @dev Shared prologue of the permissionless entry points that checkpoint unforked capital.
	function _unforkedCapital(uint248 universeId) private view returns (ISecurityPoolForkAuthority root, SecurityPoolCapitalLedger capital) {
		require(!entered, 'Settlement reentry');
		root = ISecurityPoolForkAuthority(securityPool);
		require(root.zoltar().getForkTime(universeId) == 0, 'Settlement universe forked');
		capital = root.capitalLedger(universeId);
	}

	function _repair(uint248 universeId, uint256 maximumCashAttoEth) private nonReentrant returns (uint256 cashAttoEth) {
		uint64 bookId = _bookId(universeId);
		(uint256 demand, , , , ) = ledger.totals(bookId);
		uint256 required = ledger.requiredCash(bookId);
		require(required > demand, 'No settlement deficit');
		cashAttoEth = required - demand;
		require(cashAttoEth <= maximumCashAttoEth, 'Settlement deficit exceeds maximum');
		Collateral.pull(collateralToken, msg.sender, address(this), cashAttoEth);
		ledger.topUp(bookId, cashAttoEth);
		ISecurityPoolForkAuthority(securityPool).capitalLedger(universeId).recordSettlementRepair(required);
		emit SettlementRepaired(universeId, msg.sender, cashAttoEth);
	}

	function quoteMint(address pool, uint256 cashAttoEth) external view returns (uint256) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		return ledger.quoteMint(bookId, source.questionId, cashAttoEth);
	}

	/// @dev Completes `snapshot`, which already holds the book's fees, cash and clock, with the question's claim.
	function _snapshot(QuestionSource memory source, uint64 bookId, Snapshot memory snapshot) private view returns (Snapshot memory) {
		(SecurityPoolSettlementBook.Question memory state, uint64 frozenBookId) = ledger.scaledQuestion(bookId, source.questionId);
		if (frozenBookId != 0) {
			(, , uint64 sourceBookId, ) = ledger.frozenBooks(frozenBookId);
			if (sourceBookId != bookId) return snapshot;
		}
		snapshot.outcomeSupplyAttoShares = state.outcomeSupplyAttoShares;
		if (state.outcomeSupplyAttoShares != 0) {
			(snapshot.questionCashAttoEth, ) = ledger.quoteRedemption(bookId, source.questionId, state.outcomeSupplyAttoShares);
			snapshot.questionRecoveryAttoRep = ledger.historicalRecoveryRep(bookId, source.questionId, state.outcomeSupplyAttoShares);
		}
		return snapshot;
	}

	/// @dev Collects the book's earned fees into a snapshot that also holds the book's cash and clock,
	/// which fee collection leaves unchanged.
	function _collectFees(uint64 bookId) private returns (Snapshot memory snapshot) {
		uint256 feesAttoEth;
		(snapshot.demandAttoEth, , feesAttoEth, snapshot.timestamp, ) = ledger.totals(bookId);
		if (feesAttoEth == 0) return snapshot;
		// Only Services can credit earned fees to capital; every other caller
		// (fork sealing) runs after a checkpoint that collected them.
		require(msg.sender == services, 'Uncollected settlement fees');
		ledger.collectFees(bookId, feesAttoEth);
		pendingServiceFees += feesAttoEth;
		snapshot.earnedFeesAttoEth = feesAttoEth;
	}

	/// @notice Move already accounted service income only when a payout needs it.
	function withdrawServiceFees() external nonReentrant {
		require(msg.sender == services, 'Only settlement services');
		uint256 amount = pendingServiceFees;
		pendingServiceFees = 0;
		Collateral.send(collateralToken, services, amount);
	}

	/// @dev A registered question's universe has a book: registration requires one and a
	/// nonzero book id is never replaced.
	function _question(address pool) private view returns (QuestionSource memory source, uint64 bookId) {
		source = questions[pool];
		require(source.registered, 'Unknown settlement question');
		bookId = universes[source.universeId].bookId;
	}

	function _bookId(uint248 universeId) private view returns (uint64 bookId) {
		bookId = universes[universeId].bookId;
		require(bookId != 0, 'Unknown settlement universe');
	}

	function _payRecoveryRep(QuestionSource memory source, address recipient, uint256 amount) private {
		if (amount == 0) return;
		universes[source.universeId].recoveryToken.safeTransfer(recipient, amount);
		emit RecoveryRepPaid(source.universeId, source.questionId, recipient, amount);
	}
}
