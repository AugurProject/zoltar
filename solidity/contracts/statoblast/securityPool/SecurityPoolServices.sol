// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolSettlement } from './settlement/SecurityPoolSettlement.sol';
import { SecurityPoolCapitalLedger } from './capital/SecurityPoolCapitalLedger.sol';
import { SecurityPoolReporterLedger } from './reporting/SecurityPoolReporterLedger.sol';
import { SecurityPoolSettlementBook } from './settlement/SecurityPoolSettlementBook.sol';
import { SecurityPoolUtils } from './SecurityPoolUtils.sol';
import { Math } from '../openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { Collateral } from '../../Collateral.sol';
import { IERC20 } from '../../IERC20.sol';
import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { SecurityPoolBoundClones } from '../libraries/SecurityPoolBoundClones.sol';
import { ISecurityPoolForkCoordinator } from '../interfaces/ISecurityPoolForkCoordinator.sol';

/// @notice Purchase quotes and funding, settlement callbacks and fee accounting for capital.
/// @dev Services holds no collateral: a purchase pays its cash to settlement and its fee to the
/// universe's capital ledger, and earned fees stay in settlement, owed to that capital ledger.
/// No shared pot pays keepers or price sponsors.
contract SecurityPoolServices {
	bool private entered;
	// Services alone owns the funded purchase and consumes each callback once.
	// `fee` is what `purchase` pulled into the capital ledger, so the callback vests exactly that amount.
	struct Purchase {
		address pool;
		uint256 cash;
		uint256 fee;
	}
	Purchase private currentPurchase;

	event ResolutionFeeCharged(uint248 indexed universeId, uint256 indexed questionId, uint256 amountAttoEth);

	/// @notice The security pool this clone serves, bound as its only ABI word.
	function securityPool() public view returns (ISecurityPool) {
		return ISecurityPool(SecurityPoolBoundClones.boundAddress(0, 1));
	}
	modifier onlySecurityPool() {
		require(msg.sender == address(securityPool()), 'Only service security pool');
		_;
	}
	modifier nonReentrant() {
		require(!entered, 'Service operation active');
		entered = true;
		_;
		entered = false;
	}
	/// @notice The purchase fee is `purchaseFeePeriod` of holding fee on the cash a purchase adds, or on
	/// its principal when that is smaller, at least the minimum purchase fee. It vests over that period.
	/// @dev A decayed question's principal increment exceeds the cash added; the cash is the risk
	/// providers newly underwrite, so it caps the basis.
	/// @dev Quotes use the current central checkpoint. The transaction checkpoints
	/// again before enforcing the caller's total raw-collateral budget.
	function purchaseQuote(uint248 universeId, uint256 questionId, uint256 cash) public view returns (uint256 fee) {
		ISecurityPool poolRoot = securityPool();
		SecurityPoolSettlement engine = poolRoot.settlement();
		uint256 principal = engine.ledger().quoteMintPrincipal(engine.bookIds(universeId), questionId, cash);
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
		SecurityPoolSettlement engine = securityPool().settlement();
		SecurityPoolSettlementBook book = engine.ledger();
		uint64 bookId = engine.bookIds(universeId);
		if (!book.isCashFunded(bookId)) return 0;
		uint256 active = capital.commitmentIndex().eligibleActiveCommitment(capital.conservativePrice());
		uint256 demand = capital.demandAttoEth();
		return active > demand ? active - demand : 0;
	}
	function feeStream(IQuestionLedger pool) public view returns (uint128 rate, uint48 stop) {
		ISecurityPool poolRoot = securityPool();
		SecurityPoolSettlement engine = poolRoot.settlement();
		uint248 universeId = pool.universeId();
		uint256 questionId = pool.questionId();
		if (address(pool.escalationGame()) != address(0)) return (0, 0);
		(SecurityPoolReporterLedger.Question memory reporter, ) = poolRoot.reporters().question(universeId, questionId);
		if (reporter.sourceGame != address(0)) return (0, 0);
		uint48 nativeTime = engine.feeTimestamp(universeId);
		SecurityPoolSettlementBook book = engine.ledger();
		uint64 bookId = engine.bookIds(universeId);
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
	function purchase(address trader, uint248 universeId, uint256 questionId, uint256 cash, address recipient, uint256 minimumShares, uint256 maximumFee) external onlySecurityPool nonReentrant returns (uint256 minted, uint256 fee) {
		require(cash != 0, 'Purchase amount zero');
		IQuestionLedger pool = securityPool().prepareServicePurchase(universeId, questionId);
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.checkpoint();
		fee = purchaseQuote(universeId, questionId, cash);
		require(fee <= maximumFee, 'Purchase fee exceeds budget');
		IERC20 collateral = securityPool().collateralToken();
		Collateral.pull(collateral, trader, address(securityPool().settlement()), cash);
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
		(SecurityPoolSettlement settlement, uint248 universeId) = _registeredLedger();
		Purchase memory active = currentPurchase;
		require(msg.sender == active.pool && cash != 0 && cash == active.cash, 'No authorized security pool purchase');
		// Consume mint authorization before calling custody or capital accounting.
		currentPurchase.cash = 0;
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.setDemand(capital.demandAttoEth() + cash);
		(uint256 minted, SecurityPoolSettlement.Snapshot memory snapshot) = settlement.mint(msg.sender, cash, _clock().securityPoolTime(universeId));
		_creditSnapshot(universeId, snapshot);
		return (minted, snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth);
	}
	/// @notice Pay `recipient` for `shares` the calling question ledger has already burned.
	function redeemQuestionSettlement(address recipient, uint256 shares) external nonReentrant returns (uint256, uint256, uint256) {
		(SecurityPoolSettlement settlement, uint248 universeId) = _registeredLedger();
		securityPool().capitalLedger(universeId).checkpoint();
		(uint256 paid, SecurityPoolSettlement.Snapshot memory snapshot) = settlement.redeem(msg.sender, recipient, shares, _clock().securityPoolTime(universeId));
		_creditSnapshot(universeId, snapshot);
		return (paid, snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth);
	}
	/// @notice Checkpoint the calling question ledger's claim; `refresh` also restarts its holding-fee stream.
	function checkpointQuestionSettlement(bool refresh) external returns (uint256, uint256, uint48) {
		(SecurityPoolSettlement settlement, uint248 universeId) = _registeredLedger();
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		capital.checkpoint();
		uint48 timestamp = _clock().securityPoolTime(universeId);
		SecurityPoolSettlement.Snapshot memory snapshot;
		if (!refresh || capital.zoltar().getForkTime(universeId) != 0 || settlement.isQuestionScheduled(msg.sender))
			snapshot = settlement.checkpointQuestion(msg.sender, timestamp);
		else {
			(uint128 rate, uint48 end) = feeStream(IQuestionLedger(payable(msg.sender)));
			snapshot = settlement.replaceFeeStream(msg.sender, rate, end, timestamp);
		}
		_creditSnapshot(universeId, snapshot);
		return (snapshot.outcomeSupplyAttoShares, snapshot.questionCashAttoEth, snapshot.timestamp);
	}
	/// @dev Authenticates the caller as a question ledger the security pool registered: settlement's
	/// registry holds exactly those ledgers, each with the universe it was registered in.
	function _registeredLedger() private view returns (SecurityPoolSettlement settlement, uint248 universeId) {
		settlement = securityPool().settlement();
		bool registered;
		(universeId, , registered) = settlement.questions(msg.sender);
		require(registered, 'Unknown question callback');
	}
	function _clock() private view returns (ISecurityPoolForkCoordinator) {
		return securityPool().forkController();
	}
	/// @dev The security pool activates a fork child once it is ready; the universe's capital
	/// ledger asks each time it accepts a price, which counts only once the universe is ready.
	function activateFees(uint248 universeId) external {
		require(msg.sender == address(securityPool()) || msg.sender == address(securityPool().capitalLedger(universeId)), 'Only security pool or universe capital');
		if (!_clock().isReady(universeId)) return;
		(uint256 fees, uint256 demand) = securityPool().settlement().setFeesEnabled(universeId, true, _clock().securityPoolTime(universeId));
		_creditUniverse(universeId, fees, demand);
	}
	/// @dev Capital owns checkpoint recursion and calls Services before changing weights.
	function checkpointCapitalFees(uint248 universeId, uint48 through) external {
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		require(msg.sender == address(capital), 'Only universe capital ledger');
		SecurityPoolSettlement settlement = securityPool().settlement();
		(, , , uint48 previous, bool isSealed, bool feesEnabled) = settlement.ledger().totals(settlement.bookIds(universeId));
		ISecurityPoolForkCoordinator clock = _clock();
		uint48 nowTime = clock.securityPoolTime(universeId);
		uint48 earnedThrough = uint48(Math.min(nowTime, clock.securityPoolTimeForNative(universeId, through)));
		if (!isSealed) {
			if (through < capital.effectiveTime() && feesEnabled) {
				(uint256 stoppedFees, uint256 stoppedDemand) = settlement.setFeesEnabled(universeId, false, uint48(Math.max(previous, earnedThrough)));
				_creditUniverse(universeId, stoppedFees, stoppedDemand);
			}
			(uint256 fees, uint256 demand) = settlement.checkpointUniverse(universeId, nowTime);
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
		(SecurityPoolSettlement.Snapshot memory snapshot, uint256 resolutionFee) = securityPool().settlement().scheduleFinality(address(pool), finalAfter, _clock().securityPoolTime(universeId), securityPool().annualFeeBps() * securityPool().resolutionFeePeriod());
		snapshot.earnedFeesAttoEth -= resolutionFee;
		_creditSnapshot(universeId, snapshot);
		if (resolutionFee == 0) return;
		emit ResolutionFeeCharged(universeId, pool.questionId(), resolutionFee);
		capital.fundDeferredResolutionFees(resolutionFee);
	}

	function _creditSnapshot(uint248 universeId, SecurityPoolSettlement.Snapshot memory snapshot) private {
		_creditUniverse(universeId, snapshot.earnedFeesAttoEth, snapshot.demandAttoEth);
	}
	/// @dev Settlement collected `fees` into the universe capital ledger's owed balance.
	function _creditUniverse(uint248 universeId, uint256 fees, uint256 demand) private {
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		if (fees != 0) capital.creditDeferredTimedFees(fees);
		capital.synchronizeDemand(demand);
	}
}
