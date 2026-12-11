// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolReporterLedger } from '../reporting/SecurityPoolReporterLedger.sol';
import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { IQuestionLedger } from '../../interfaces/IQuestionLedger.sol';
import { Collateral } from '../../../Collateral.sol';
import { SecurityPoolCapitalLedger } from '../capital/SecurityPoolCapitalLedger.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from '../../interfaces/ISecurityPoolForkCoordinator.sol';
import { SecurityPoolSettlementBook } from './SecurityPoolSettlementBook.sol';
import { IERC20 } from '../../../IERC20.sol';
import { Math } from '../../openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { SecurityPoolBoundClones } from '../../libraries/SecurityPoolBoundClones.sol';

/// @notice Actual ERC20 custody for the security pool's virtual question and branch settlement books.
/// @dev The bound security pool authenticates native callbacks, decides fee policy and supplies
/// its monotonic security pool clock. Every earned fee it collects stays here, owed to the
/// collecting universe's capital ledger, which withdraws it when a payout needs cash; Settlement
/// credits old underwriting weights before changing commitments or accepted prices.
contract SecurityPoolSettlement {
	/// @dev The basis-point denominator over one year in seconds.
	uint256 private constant RESOLUTION_FEE_DENOMINATOR = 10_000 * 365 days;
	/// @dev Each settlement clone binds its security pool and that pool's collateral token as ABI words.
	uint256 private constant BINDING_WORDS = 2;
	uint256 private constant SECURITY_POOL_BINDING_INDEX = 0;
	uint256 private constant COLLATERAL_TOKEN_BINDING_INDEX = 1;
	bool private operationEntered;
	struct Purchase {
		address pool;
		uint256 cash;
		uint256 fee;
	}
	Purchase private currentPurchase;
	event ResolutionFeeCharged(uint248 indexed universeId, uint256 indexed questionId, uint256 amountAttoEth);
	modifier nonReentrantOperation() {
		require(!operationEntered, 'Settlement operation active');
		operationEntered = true;
		_;
		operationEntered = false;
	}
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
		uint256 demandAttoEth;
		uint256 earnedFeesAttoEth;
		uint48 timestamp;
	}

	mapping(address => QuestionSource) public questions;

	/// @dev `owedCapitalFeesAttoEth` is earned fee cash, including resolution fees, collected from the
	/// universe's book and not yet withdrawn by that universe's capital ledger.
	struct UniverseSettlement {
		uint64 bookId;
		uint256 availableForkCashAttoEth;
		uint256 owedCapitalFeesAttoEth;
	}
	mapping(uint248 => UniverseSettlement) public universes;

	function bookIds(uint248 universeId) external view returns (uint64) {
		return universes[universeId].bookId;
	}

	event SettlementRepaired(uint248 indexed universeId, address indexed sponsor, uint256 cashAttoEth);

	/// @notice The security pool that created this custody and authenticates its callbacks.
	function securityPool() public view returns (ISecurityPool) {
		return ISecurityPool(SecurityPoolBoundClones.boundAddress(SECURITY_POOL_BINDING_INDEX, BINDING_WORDS));
	}

	function collateralToken() public view returns (IERC20) {
		return IERC20(SecurityPoolBoundClones.boundAddress(COLLATERAL_TOKEN_BINDING_INDEX, BINDING_WORDS));
	}

	modifier onlySecurityPool() {
		require(msg.sender == address(securityPool()), 'Only security pool');
		_;
	}

	modifier onlyForkAuthority() {
		require(msg.sender == address(securityPool()) || msg.sender == address(securityPool().forkController()), 'Only security pool fork authority');
		_;
	}

	modifier nonReentrant() {
		require(!entered, 'Settlement reentry');
		entered = true;
		_;
		entered = false;
	}

	/// @notice Installs the book, then opens the origin universe's book with fee accrual disabled.
	/// @dev The security pool creates `book` with this settlement as its authority.
	function initialize(SecurityPoolSettlementBook book, uint248 originUniverseId, uint48 timestamp) external {
		require(msg.sender == address(securityPool()), 'Only security pool');
		require(address(ledger) == address(0) && address(book) != address(0), 'Settlement ledger initialized');
		ledger = book;
		universes[originUniverseId].bookId = book.createBook(timestamp);
	}

	function registerQuestion(address pool, uint248 universeId, uint256 questionId) external onlySecurityPool {
		require(pool != address(0) && !questions[pool].registered, 'Settlement question registered');
		_bookId(universeId);
		questions[pool] = QuestionSource({universeId: universeId, questionId: questionId, registered: true});
	}

	/// @notice Purchase funds `cash` collateral to this custody before the native pool callback;
	/// the native question ledger enforces the buyer's share slippage bound.

	function _mint(address pool, uint256 cash, uint48 timestamp) internal nonReentrant returns (uint256 shares, Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		shares = ledger.mint(bookId, source.questionId, cash, timestamp);
		snapshot = _collectQuestionSnapshot(source, bookId);
	}

	function _redeem(address pool, address recipient, uint256 shares, uint48 timestamp) internal nonReentrant returns (uint256 cashAttoEth, Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		(cashAttoEth, ) = ledger.redeem(bookId, source.questionId, shares, timestamp);
		snapshot = _collectQuestionSnapshot(source, bookId);
		Collateral.send(collateralToken(), recipient, cashAttoEth);
	}

	/// @notice Reserve a mature ledger claim even if its native child pool has not been deployed.
	function finalizeQuestion(uint248 universeId, uint256 questionId) external {
		SecurityPoolCapitalLedger capital = _unforkedCapital(universeId);
		uint64 bookId = _bookId(universeId);
		capital.checkpoint();
		ledger.finalizeQuestion(bookId, questionId, securityPool().forkController().securityPoolTime(universeId));
		capital.checkpoint();
	}

	function _checkpointQuestion(address pool, uint48 timestamp) internal nonReentrant returns (Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		// A sealed book ignores the finalization.
		ledger.finalizeQuestion(bookId, source.questionId, timestamp);
		return _collectQuestionSnapshot(source, bookId);
	}

	function _replaceFeeStream(address pool, uint128 rateAttoEthPerSecond, uint48 end, uint48 timestamp) internal nonReentrant returns (Snapshot memory snapshot) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		ledger.replaceFeeStream(bookId, source.questionId, rateAttoEthPerSecond, end, timestamp);
		return _collectQuestionSnapshot(source, bookId);
	}

	/// @notice Reporting stops its time fee, charges its one resolution fee and installs a bound irreversible deadline.
	/// @return snapshot Its earned fees include `resolutionFeeAttoEth`.
	/// @param resolutionFeeNumerator The annual fee in basis points times the resolution-fee period in seconds.
	function _scheduleFinality(address pool, uint48 finalAfter, uint48 timestamp, uint256 resolutionFeeNumerator) internal nonReentrant returns (Snapshot memory snapshot, uint256 resolutionFeeAttoEth) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		(SecurityPoolSettlementBook.Question memory state, ) = ledger.scaledQuestion(bookId, source.questionId);
		uint256 units = Math.mulDiv(state.feePrincipalAttoEth, resolutionFeeNumerator, RESOLUTION_FEE_DENOMINATOR, Math.Rounding.Ceil);
		resolutionFeeAttoEth = ledger.scheduleFinality(bookId, source.questionId, finalAfter, timestamp, units);
		snapshot = _collectQuestionSnapshot(source, bookId);
	}

	function _checkpointUniverse(uint248 universeId, uint48 timestamp) internal nonReentrant returns (uint256 earnedFeesAttoEth, uint256 demandAttoEth) {
		uint64 bookId = _bookId(universeId);
		// A sealed book ignores the checkpoint.
		ledger.checkpointFees(bookId, timestamp);
		Snapshot memory collected = _collectFees(universeId, bookId);
		return (collected.earnedFeesAttoEth, collected.demandAttoEth);
	}

	function _setFeesEnabled(uint248 universeId, bool enabled, uint48 timestamp) internal nonReentrant returns (uint256 earnedFeesAttoEth, uint256 demandAttoEth) {
		uint64 bookId = _bookId(universeId);
		ledger.setFeeAccrualEnabled(bookId, enabled, timestamp);
		Snapshot memory collected = _collectFees(universeId, bookId);
		return (collected.earnedFeesAttoEth, collected.demandAttoEth);
	}

	function feeTimestamp(uint248 universeId) external view returns (uint48) {
		return ledger.feeTimestamp(_bookId(universeId));
	}

	/// @dev Capital.freeze checkpoints every fee through the fork time before sealing, so none remain.
	function sealUniverse(uint248 universeId, uint48 timestamp) external onlyForkAuthority nonReentrant returns (uint256 cashAttoEth, uint256 units) {
		uint64 bookId = _bookId(universeId);
		ledger.sealForFork(bookId, timestamp);
		// Collecting fees changes only the fee escrow, never the book's cash.
		Snapshot memory snapshot = _collectFees(universeId, bookId);
		require(snapshot.earnedFeesAttoEth == 0, 'Uncollected settlement fees');
		cashAttoEth = snapshot.demandAttoEth;
		units = ledger.scaledUnits(bookId);
		universes[universeId].availableForkCashAttoEth = cashAttoEth;
	}

	/// @notice Fund one child's claim basket with assigned collateral and repair-auction cash,
	/// start its fee clock at `nativeTimestamp` and, when `finalAfter` is nonzero, fix the fork's
	/// triggering question `fixedQuestionId` even before a native child pool exists.
	/// @dev Pull repairAuctionCash collateral tokens from the fork authority. Only assigned source
	/// cash consumes the parent's balance. Claims are backed by collateral only.
	function createChildUniverse(uint248 sourceUniverseId, uint248 childUniverseId, uint256 parentContributionAttoEth, uint256 repairAuctionCash, uint48 nativeTimestamp, uint256 fixedQuestionId, uint48 finalAfter) external onlyForkAuthority nonReentrant returns (uint64 bookId) {
		require(universes[childUniverseId].bookId == 0, 'Settlement universe registered');
		uint256 available = universes[sourceUniverseId].availableForkCashAttoEth;
		require(parentContributionAttoEth <= available, 'Fork settlement cash insufficient');
		universes[sourceUniverseId].availableForkCashAttoEth = available - parentContributionAttoEth;
		Collateral.pull(collateralToken(), msg.sender, address(this), repairAuctionCash);
		bookId = ledger.createChildBook(_bookId(sourceUniverseId), parentContributionAttoEth + repairAuctionCash);
		universes[childUniverseId].bookId = bookId;
		// A source forked at or before its own activation seals one second after its native fork,
		// so a child forked in that same second must not move the inherited fee clock backwards.
		uint48 inheritedFeeTimestamp = ledger.feeTimestamp(bookId);
		ledger.setFeeClock(bookId, nativeTimestamp > inheritedFeeTimestamp ? nativeTimestamp : inheritedFeeTimestamp);
		if (finalAfter != 0) {
			(, uint64 frozenBookId) = ledger.scaledQuestion(bookId, fixedQuestionId);
			if (frozenBookId == 0) {
				(, , , uint48 timestamp, , ) = ledger.totals(bookId);
				ledger.scheduleFinality(bookId, fixedQuestionId, finalAfter, timestamp, 0);
			}
		}
	}

	/// @notice Transfer an explicit part of unassigned source cash to the security pool's recovery book.
	function withdrawForkRecoveryCash(uint248 universeId, uint256 cashAttoEth) external onlyForkAuthority nonReentrant {
		require(cashAttoEth <= universes[universeId].availableForkCashAttoEth, 'Fork settlement cash insufficient');
		universes[universeId].availableForkCashAttoEth -= cashAttoEth;
		Collateral.send(collateralToken(), msg.sender, cashAttoEth);
	}

	function snapshotQuestion(address pool) external view returns (Snapshot memory) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		Snapshot memory snapshot;
		(snapshot.demandAttoEth, , , snapshot.timestamp, , ) = ledger.totals(bookId);
		return _snapshot(source, bookId, snapshot);
	}

	/// @notice Scheduled claims have already stopped their holding-fee stream.
	function isQuestionScheduled(address pool) public view returns (bool) {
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
		ISecurityPoolForkCoordinator clock = securityPool().forkController();
		uint48 securityPoolTimestamp = clock.securityPoolTime(source.universeId);
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(source.universeId);
		uint48 through =
			capital.importing()
				? securityPoolTimestamp
				: clock.securityPoolTimeForNative(source.universeId, uint48(Math.min(capital.effectiveTime(), capital.priceValidUntil())));
		(cashAttoEth, ) = ledger.quoteRedemptionThrough(bookId, source.questionId, shares, securityPoolTimestamp, through);
	}

	/// @notice Restore an impaired branch by replacing its entire active cash deficit.
	/// This is a donation: no shares, commitments or REP are paid to the sponsor.
	/// The deficit is read after the checkpoint, so redemptions and finality that
	/// move it before inclusion do not invalidate a donor's bounded transaction.
	/// @param maximumCashAttoEth Largest deficit the sponsor agrees to supply.
	/// @return cashAttoEth The live deficit pulled from the sponsor.
	function topUp(uint248 universeId, uint256 maximumCashAttoEth) external returns (uint256 cashAttoEth) {
		// Checkpoint before taking the custody lock: capital's normal callback
		// enters this settlement to pause stale time and protect finalized claims.
		SecurityPoolCapitalLedger capital = _unforkedCapital(universeId);
		capital.checkpoint();
		uint64 bookId = _bookId(universeId);
		(, , , uint48 timestamp, , ) = ledger.totals(bookId);
		// Protect already-final claims at the old exchange rate, then release
		// their capital demand before the donation reprices the live basket.
		if (ledger.freezeMatured(bookId, timestamp) != 0) capital.checkpoint();
		cashAttoEth = _repair(universeId, bookId, capital, maximumCashAttoEth);
		// The custody lock is released before capital synchronizes the repaired
		// cash demand through its ordinary settlement callback.
		capital.checkpoint();
	}

	/// @dev Shared prologue of the permissionless entry points that checkpoint unforked capital.
	function _unforkedCapital(uint248 universeId) private view returns (SecurityPoolCapitalLedger capital) {
		require(!entered, 'Settlement reentry');
		require(securityPool().zoltar().getForkTime(universeId) == 0, 'Settlement universe forked');
		capital = securityPool().capitalLedger(universeId);
	}

	function _repair(uint248 universeId, uint64 bookId, SecurityPoolCapitalLedger capital, uint256 maximumCashAttoEth) private nonReentrant returns (uint256 cashAttoEth) {
		(uint256 demand, , , , , ) = ledger.totals(bookId);
		uint256 required = ledger.requiredCash(bookId);
		require(required > demand, 'No settlement deficit');
		cashAttoEth = required - demand;
		require(cashAttoEth <= maximumCashAttoEth, 'Settlement deficit exceeds maximum');
		Collateral.pull(collateralToken(), msg.sender, address(this), cashAttoEth);
		ledger.topUp(bookId, cashAttoEth);
		capital.recordSettlementRepair(required);
		emit SettlementRepaired(universeId, msg.sender, cashAttoEth);
	}

	function quoteMint(address pool, uint256 cashAttoEth) external view returns (uint256) {
		(QuestionSource memory source, uint64 bookId) = _question(pool);
		return ledger.quoteMint(bookId, source.questionId, cashAttoEth);
	}

	/// @dev Collects earned book fees before completing the question snapshot.
	function _collectQuestionSnapshot(QuestionSource memory source, uint64 bookId) private returns (Snapshot memory) {
		return _snapshot(source, bookId, _collectFees(source.universeId, bookId));
	}

	/// @dev Completes `snapshot`, which already holds the book's fees, cash and clock, with the question's claim.
	function _snapshot(QuestionSource memory source, uint64 bookId, Snapshot memory snapshot) private view returns (Snapshot memory) {
		(SecurityPoolSettlementBook.Question memory state, uint64 frozenBookId) = ledger.scaledQuestion(bookId, source.questionId);
		if (frozenBookId != 0) {
			(, , uint64 sourceBookId) = ledger.frozenBooks(frozenBookId);
			if (sourceBookId != bookId) return snapshot;
		}
		snapshot.outcomeSupplyAttoShares = state.outcomeSupplyAttoShares;
		if (state.outcomeSupplyAttoShares != 0)
			(snapshot.questionCashAttoEth, ) = ledger.quoteRedemption(bookId, source.questionId, state.outcomeSupplyAttoShares);
		return snapshot;
	}

	/// @dev Collects the book's earned fees into a snapshot that also holds the book's cash and clock,
	/// which fee collection leaves unchanged, and owes them to `universeId`'s capital ledger.
	function _collectFees(uint248 universeId, uint64 bookId) private returns (Snapshot memory snapshot) {
		uint256 feesAttoEth;
		(snapshot.demandAttoEth, , feesAttoEth, snapshot.timestamp, , ) = ledger.totals(bookId);
		if (feesAttoEth == 0) return snapshot;

		ledger.collectFees(bookId, feesAttoEth);
		universes[universeId].owedCapitalFeesAttoEth += feesAttoEth;
		snapshot.earnedFeesAttoEth = feesAttoEth;
	}

	/// @notice Pay the calling capital ledger the fees collected for its universe; a capital
	/// ledger calls this only when a payout needs cash. Nothing owed is a no-op.
	/// @dev Fees owed to a universe that later forks stay owed to that universe's frozen ledger.
	function withdrawCapitalFees(uint248 universeId) external {
		uint256 amount = universes[universeId].owedCapitalFeesAttoEth;
		if (amount == 0) return;
		require(msg.sender == address(securityPool().capitalLedger(universeId)), 'Only universe capital ledger');
		_payCapitalFees(universeId, amount);
	}

	function _payCapitalFees(uint248 universeId, uint256 amount) private nonReentrant {
		universes[universeId].owedCapitalFeesAttoEth = 0;
		Collateral.send(collateralToken(), msg.sender, amount);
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
	/// @notice The purchase fee is `purchaseFeePeriod` of holding fee on the cash a purchase adds, or on
	/// its principal when that is smaller, at least the minimum purchase fee. It vests over that period.
	/// @dev A decayed question's principal increment exceeds the cash added; the cash is the risk
	/// providers newly underwrite, so it caps the basis.
	/// @dev Quotes use the current central checkpoint. The transaction checkpoints
	/// again before enforcing the caller's total raw-collateral budget.
	function purchaseQuote(uint248 universeId, uint256 questionId, uint256 cash) public view returns (uint256 fee) {
		ISecurityPool poolRoot = securityPool();
		uint256 principal = ledger.quoteMintPrincipal(_bookId(universeId), questionId, cash);
		fee = Math.max(poolRoot.minimumPurchaseFeeAttoEth(), _periodFee(Math.min(cash, principal), poolRoot.annualFeeBps(), poolRoot.purchaseFeePeriod()));
	}
	function _periodFee(uint256 principal, uint256 annualFeeBps, uint48 period) private pure returns (uint256) {
		return
			Math.mulDiv(principal, annualFeeBps * period, SecurityPoolUtils.BPS_DENOMINATOR * 365 days, Math.Rounding.Ceil);
	}
	function availableMintCapacity(uint248 universeId) public view returns (uint256) {
		ISecurityPoolForkCoordinator coordinator = securityPool().forkController();
		if (address(coordinator) == address(0) || !coordinator.isReady(universeId)) return 0;
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		if (capital.zoltar().getForkTime(universeId) != 0 || !capital.isPriceValid()) return 0;
		SecurityPoolSettlementBook book = ledger;
		uint64 bookId = _bookId(universeId);
		if (!book.isCashFunded(bookId)) return 0;
		uint256 active = capital.commitmentIndex().eligibleActiveCommitment(capital.conservativePrice());
		uint256 demand = capital.demandAttoEth();
		return active > demand ? active - demand : 0;
	}
	function feeStream(IQuestionLedger pool) public view returns (uint128 rate, uint48 stop) {
		ISecurityPool poolRoot = securityPool();
		uint248 universeId = pool.universeId();
		uint256 questionId = pool.questionId();
		if (address(pool.escalationGame()) != address(0)) return (0, 0);
		(SecurityPoolReporterLedger.Question memory reporter, ) = poolRoot.reporters().question(universeId, questionId);
		if (reporter.sourceGame != address(0)) return (0, 0);
		uint48 nativeTime = ledger.feeTimestamp(_bookId(universeId));
		SecurityPoolSettlementBook book = ledger;
		uint64 bookId = _bookId(universeId);
		(SecurityPoolSettlementBook.Question memory question, ) = book.scaledQuestion(bookId, questionId);
		if (question.finalAfter != 0) return (0, 0);
		// Round the stream up so truncation never undercharges the underwriters.
		// Principal stays below 2^128 and the annual fee is at most 100%, so the per-second rate fits uint128.
		uint256 annualFeeBps = poolRoot.annualFeeBps();
		uint256 calculated = _periodFee(question.feePrincipalAttoEth, annualFeeBps, 1);
		// The budget keeps the question's resolution fee in reserve, so reporting can always charge it.
		uint256 budget = book.scaledAvailableFeeBudget(bookId, questionId);
		uint256 reserve = _periodFee(question.feePrincipalAttoEth, annualFeeBps, poolRoot.resolutionFeePeriod());
		// Normalization stops a zero rate and bounds the end by the budget and fee horizon.
		return
			book.normalizeFeeStream(uint128(calculated), type(uint48).max, nativeTime, budget > reserve ? budget - reserve : 0);
	}
	function purchase(address trader, uint248 universeId, uint256 questionId, uint256 cash, address recipient, uint256 minimumShares, uint256 maximumFee) external onlySecurityPool nonReentrantOperation returns (uint256 minted, uint256 fee) {
		require(cash != 0, 'Purchase amount zero');
		IQuestionLedger pool = securityPool().prepareSettlementPurchase(universeId, questionId);
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.checkpoint();
		fee = purchaseQuote(universeId, questionId, cash);
		require(fee <= maximumFee, 'Purchase fee exceeds budget');
		IERC20 collateral = securityPool().collateralToken();
		Collateral.pull(collateral, trader, address(this), cash);
		Collateral.pull(collateral, trader, address(capital), fee);
		require(cash <= availableMintCapacity(universeId), 'Purchase exceeds healthy capacity');
		require(recipient != address(0) && recipient != address(this), 'Invalid share recipient');
		currentPurchase = Purchase(address(pool), cash, fee);
		minted = pool.createCompleteSet(cash, recipient, minimumShares);
		require(currentPurchase.pool == address(0), 'Purchase funding incomplete');
	}
	/// @dev The canonical ledger calls back after its accounting and fee stream are complete,
	/// but before minting shares to an untrusted recipient. `purchase` already paid the fee to capital,
	/// and the stored amount, not anything the caller supplies, is what capital vests.
	function completePurchaseFunding() external {
		require(msg.sender == currentPurchase.pool && currentPurchase.cash == 0, 'No prepared purchase');
		uint256 fee = currentPurchase.fee;
		delete currentPurchase;
		if (fee == 0) return;
		securityPool().capitalLedger(IQuestionLedger(payable(msg.sender)).universeId()).fundVestedFees(fee);
	}

	/// @notice The calling question ledger's share of a purchase this contract is funding.
	function mintQuestionSettlement(uint256 cash) external returns (uint256, uint256, uint256) {
		uint248 universeId = _registeredLedger();
		Purchase memory active = currentPurchase;
		require(msg.sender == active.pool && cash != 0 && cash == active.cash, 'No authorized security pool purchase');
		// Consume mint authorization before calling custody or capital accounting.
		currentPurchase.cash = 0;
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.setDemand(capital.demandAttoEth() + cash);
		(uint256 minted, Snapshot memory snapshot) = _mint(msg.sender, cash, _clock().securityPoolTime(universeId));
		_creditSnapshot(universeId, snapshot);
		return (minted, snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth);
	}
	/// @notice Pay `recipient` for `shares` the calling question ledger has already burned.
	function redeemQuestionSettlement(address recipient, uint256 shares) external nonReentrantOperation returns (uint256, uint256, uint256) {
		uint248 universeId = _registeredLedger();
		securityPool().capitalLedger(universeId).checkpoint();
		(uint256 paid, Snapshot memory snapshot) = _redeem(msg.sender, recipient, shares, _clock().securityPoolTime(universeId));
		_creditSnapshot(universeId, snapshot);
		return (paid, snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth);
	}
	/// @notice Checkpoint the calling question ledger's claim; `refresh` also restarts its holding-fee stream.
	function checkpointQuestionSettlement(bool refresh) external returns (uint256, uint256, uint48) {
		uint248 universeId = _registeredLedger();
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.checkpoint();
		uint48 timestamp = _clock().securityPoolTime(universeId);
		Snapshot memory snapshot;
		if (!refresh || capital.zoltar().getForkTime(universeId) != 0 || isQuestionScheduled(msg.sender))
			snapshot = _checkpointQuestion(msg.sender, timestamp);
		else {
			(uint128 rate, uint48 end) = feeStream(IQuestionLedger(payable(msg.sender)));
			snapshot = _replaceFeeStream(msg.sender, rate, end, timestamp);
		}
		_creditSnapshot(universeId, snapshot);
		return (snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth, snapshot.timestamp);
	}
	/// @dev Authenticates the caller as a question ledger the security pool registered: settlement's
	/// registry holds exactly those ledgers, each with the universe it was registered in.
	function _registeredLedger() private view returns (uint248 universeId) {
		QuestionSource memory source = questions[msg.sender];
		require(source.registered, 'Unknown question callback');
		return source.universeId;
	}
	function _clock() private view returns (ISecurityPoolForkCoordinator) {
		return securityPool().forkController();
	}
	/// @dev The security pool activates a fork child once it is ready; the universe's capital
	/// ledger asks each time it accepts a price, which counts only once the universe is ready.
	function activateFees(uint248 universeId) external {
		require(msg.sender == address(securityPool()) || msg.sender == address(securityPool().capitalLedger(universeId)), 'Only security pool or universe capital');
		if (!_clock().isReady(universeId)) return;
		(uint256 fees, uint256 demand) = _setFeesEnabled(universeId, true, _clock().securityPoolTime(universeId));
		_creditUniverse(universeId, fees, demand);
	}
	/// @dev Capital owns checkpoint recursion and calls settlement before changing weights.
	function checkpointCapitalFees(uint248 universeId, uint48 through) external {
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		require(msg.sender == address(capital), 'Only universe capital ledger');
		(, , , uint48 previous, bool isSealed, bool feesEnabled) = ledger.totals(_bookId(universeId));
		ISecurityPoolForkCoordinator clock = _clock();
		uint48 nowTime = clock.securityPoolTime(universeId);
		uint48 earnedThrough = uint48(Math.min(nowTime, clock.securityPoolTimeForNative(universeId, through)));
		if (!isSealed) {
			if (through < capital.effectiveTime() && feesEnabled) {
				(uint256 stoppedFees, uint256 stoppedDemand) = _setFeesEnabled(universeId, false, uint48(Math.max(previous, earnedThrough)));
				_creditUniverse(universeId, stoppedFees, stoppedDemand);
			}
			(uint256 fees, uint256 demand) = _checkpointUniverse(universeId, nowTime);
			_creditUniverse(universeId, fees, demand);
		}
	}
	/// @dev The first schedule while the book is funded charges the question's resolution fee, even while a stale or
	/// missing price pauses holding fees; income no accepted price can assign is burned as it
	/// vests. It vests over the resolution-fee period, so the reporter who starts reporting
	/// cannot pick the block that earns it, and a later schedule never charges again. Questions
	/// only reach reporting once their universe's capital ledger has finished importing.
	/// `finalAfter` is security pool time, zero when the question has no deadline.
	function onQuestionFinalityChanged(IQuestionLedger pool, uint48 finalAfter) external onlySecurityPool {
		uint248 universeId = pool.universeId();
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.checkpoint();
		(Snapshot memory snapshot, uint256 resolutionFee) = _scheduleFinality(address(pool), finalAfter, _clock().securityPoolTime(universeId), securityPool().annualFeeBps() * securityPool().resolutionFeePeriod());
		snapshot.earnedFeesAttoEth -= resolutionFee;
		_creditSnapshot(universeId, snapshot);
		if (resolutionFee == 0) return;
		emit ResolutionFeeCharged(universeId, pool.questionId(), resolutionFee);
		capital.fundDeferredResolutionFees(resolutionFee);
	}

	function _creditSnapshot(uint248 universeId, Snapshot memory snapshot) private {
		_creditUniverse(universeId, snapshot.earnedFeesAttoEth, snapshot.demandAttoEth);
	}
	/// @dev Settlement collected `fees` into the universe capital ledger's owed balance.
	function _creditUniverse(uint248 universeId, uint256 fees, uint256 demand) private {
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		if (fees != 0) capital.creditDeferredTimedFees(fees);
		capital.synchronizeDemand(demand);
	}
}
