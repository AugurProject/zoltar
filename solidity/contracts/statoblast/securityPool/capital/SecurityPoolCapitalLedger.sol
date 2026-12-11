// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolCapitalBindings } from '../../libraries/bindings/SecurityPoolCapitalBindings.sol';

import {
	ICapitalFeeStreams,
	ICapitalPriceExposure,
	ICapitalSettlementAccounting
} from '../../interfaces/ICapitalAccounting.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from '../../interfaces/ISecurityPoolForkCoordinator.sol';
import { SecurityPoolCapitalState, ICapitalHost } from './SecurityPoolCapitalState.sol';
import { SecurityPoolCapitalLifecycleDelegate } from './SecurityPoolCapitalLifecycleDelegate.sol';
import { SecurityPoolCapitalRepairAuctionDelegate } from './SecurityPoolCapitalRepairAuctionDelegate.sol';
import { DelegateCall } from '../../libraries/DelegateCall.sol';
import { Zoltar } from '../../../Zoltar.sol';
import { IERC20 } from '../../../IERC20.sol';
import { SafeERC20Ops } from '../../../SafeERC20Ops.sol';
import { Constants } from '../../../Constants.sol';
import { SecurityPoolCommitmentIndex, maximumHealthyPriceOf } from '../commitments/SecurityPoolCommitmentIndex.sol';
import { Math } from '../../openOracle/openzeppelin/contracts/utils/math/Math.sol';

/// @notice Exact REP custody and individually authorized underwriting.
/// @dev One live position contains all an owner's deposited principal and
/// commitment. Retirement never leaves a sibling position with stale health.
/// Index paths, not the number of owners or questions, bound work.
contract SecurityPoolCapitalLedger is SecurityPoolCapitalState {
	using SafeERC20Ops for IERC20;
	bool private constant USE_FUNDED_REPORT = true;
	bool private constant USE_ACCEPTED_PRICE = false;
	// The fee streams module's schedules.
	uint8 private constant PURCHASE_FEES = 0;
	uint8 private constant RESOLUTION_FEES = 1;

	event PrincipalDeposited(address indexed owner, uint256 amountAttoRep);
	event RetirementServed(uint256 rep, uint256 commitment);
	event UnassignedFeesBurned(uint256 ethAmount);

	function lifecycleDelegate() public view returns (SecurityPoolCapitalLifecycleDelegate) {
		return SecurityPoolCapitalLifecycleDelegate(SecurityPoolCapitalBindings.read().lifecycleDelegate);
	}
	function repairAuctionDelegate() public view returns (SecurityPoolCapitalRepairAuctionDelegate) {
		return SecurityPoolCapitalRepairAuctionDelegate(SecurityPoolCapitalBindings.read().repairAuctionDelegate);
	}

	function _requireInitialized() private view {
		require(address(commitmentIndex) != address(0), 'Capital not initialized');
	}

	modifier onlyDemandAccounting() {
		_requireInitialized();
		SecurityPoolCapitalBindings.Config memory bindings = SecurityPoolCapitalBindings.read();
		require(msg.sender == bindings.securityPool || msg.sender == bindings.settlement || msg.sender == bindings.forkAuthority, 'Only demand accounting');
		_;
	}
	modifier onlyForkAuthority() {
		_requireInitialized();
		SecurityPoolCapitalBindings.Config memory bindings = SecurityPoolCapitalBindings.read();
		require(msg.sender == bindings.securityPool || msg.sender == bindings.forkAuthority, 'Only fork authority');
		_;
	}
	modifier onlyPriceFeed() {
		_requireInitialized();
		SecurityPoolCapitalBindings.Config memory bindings = SecurityPoolCapitalBindings.read();
		require(msg.sender == ISecurityPool(bindings.securityPool).priceFeed(bindings.universeId), 'Only canonical shared feed');
		_;
	}
	modifier nonReentrant() {
		_requireInitialized();
		require(!entered, 'Capital operation active');
		entered = true;
		_;
		entered = false;
	}

	/// @notice Installs this ledger's commitment index and fee streams, which are bound to it.
	/// The security pool calls this once, in the transaction that creates the clone.
	function initialize(SecurityPoolCommitmentIndex index, ICapitalFeeStreams streams) external {
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		require(msg.sender == config.securityPool, 'Only security pool');
		require(address(commitmentIndex) == address(0), 'Capital already initialized');
		index.initialize();
		streams.initialize();
		commitmentIndex = index;
		feeStreams = streams;
		if (config.universeId == 0) IERC20(config.repToken).safeApprove(config.zoltar, type(uint256).max);
	}

	function ownerAccount(address owner) external view returns (Owner memory) {
		return owners[owner].account;
	}
	/// @notice Deposited principal includes virtual winning bids and excludes
	/// earnings, even before either the position or its earnings are claimed.
	function ownerCollateral(address owner) external view returns (uint256 principal, uint256 commitment, uint256 withdrawable) {
		return repairAuctionDelegate().previewCollateral(ICapitalHost(address(this)), owner);
	}
	function repairAuctionPositions(uint256[] calldata bidIds) external view returns (RepairAuctionPosition[] memory) {
		return repairAuctionDelegate().previewRepairAuctionPositions(ICapitalHost(address(this)), bidIds);
	}
	function installRepairAuctionCohort(address adapter, uint256 lots, uint256 repPerLot, uint256 commitmentPerLot) external onlyForkAuthority nonReentrant {
		DelegateCall.invoke(address(repairAuctionDelegate()), abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.install, (adapter, lots, repPerLot, commitmentPerLot)));
	}
	/// @notice Count one more unclaimed bid for `bidder`. Only this universe's auction calls.
	function registerRepairAuctionBidder(address bidder) external {
		require(msg.sender == address(ISecurityPoolForkCoordinator(forkAuthority()).repairAuctions(universeId())), 'Only the repair auction');
		owners[bidder].unclaimedRepairAuctionBids += 1;
	}
	function unclaimedRepairAuctionBids(address owner) external view returns (uint256) {
		return owners[owner].unclaimedRepairAuctionBids;
	}
	/// @notice Anyone may claim bids: each bid's winning lots join its bidder's
	/// account, and a bid that won nothing only stops counting as unclaimed.
	/// Returns each bidder's resulting position identifier.
	function claimRepairAuctionBids(uint256[] calldata bidIds) external nonReentrant returns (uint96[] memory positionIds) {
		positionIds = _claimRepairAuctionBids(bidIds);
	}
	function _claimRepairAuctionBids(uint256[] memory bidIds) private returns (uint96[] memory positionIds) {
		_checkpointAccounting();
		positionIds = new uint96[](bidIds.length);
		for (uint256 slot = 0; slot < bidIds.length; slot++) positionIds[slot] = _claimRepairAuctionBid(bidIds[slot]);
	}
	function _claimRepairAuctionBid(uint256 bidId) private returns (uint96) {
		return
			abi.decode(DelegateCall.invoke(address(repairAuctionDelegate()), abi.encodeCall(SecurityPoolCapitalRepairAuctionDelegate.claimBid, (bidId))), (uint96));
	}
	function effectiveTime() public view returns (uint48) {
		return _effectiveTime(SecurityPoolCapitalBindings.read());
	}
	function _effectiveTime(SecurityPoolCapitalBindings.Config memory config) private view returns (uint48) {
		uint256 timestamp = block.timestamp;
		uint256 forkTimestamp = Zoltar(config.zoltar).getForkTime(config.universeId);
		if (forkTimestamp != 0) timestamp = Math.min(timestamp, forkTimestamp);
		require(timestamp <= type(uint48).max, 'Capital clock exhausted');
		return uint48(timestamp);
	}
	function totals() external view returns (uint256 rep, uint256 commitment, uint256 healthy) {
		(rep, commitment) = commitmentIndex.totals();
		healthy = isPriceValid() ? commitmentIndex.eligibleCommitment(conservativePrice) : 0;
	}
	function requiredRep(uint256 commitment, uint256 health) public view returns (uint256) {
		return commitmentIndex.requiredRep(commitment, conservativePrice, securityMultiplierBps(), health);
	}
	function _requireFresh() private view {
		require(isPriceValid(), 'Capital price stale');
	}

	/// @dev Every deposit immediately backs the owner's entire live commitment.
	function deposit(uint256 amount) external nonReentrant {
		_deposit(msg.sender, amount);
	}
	function depositAndSetHealthTarget(uint256 amount, uint256 targetHealthFactorBps) external nonReentrant {
		_deposit(msg.sender, amount);
		_setHealthTarget(msg.sender, targetHealthFactorBps);
	}
	function _deposit(address owner, uint256 amount) private {
		_requireOpen();
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		require(owner != config.forkAuthority && amount > 0, 'Invalid capital deposit');
		_checkpointAccounting();
		_settleOwner(owner);
		Owner storage account = owners[owner].account;
		if (account.positionId == 0) {
			account.freeAttoRep += amount;
			totalFreeAttoRep += amount;
		} else {
			SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(account.positionId);
			// An owner may rescue its liquidating position in place, as a takeover from another of its
			// addresses could. The rescue must hold at the takeover repair price under a fresh price.
			if (position.maxHealthyPrice < liquidationPrice) {
				_requireFresh();
				require(maximumHealthyPriceOf(position.rep + amount, position.commitment, config.securityMultiplierBps) >= conservativePrice, 'Deposit must fully rescue the liquidating position');
			}
			_replace(account.positionId, position.rep + amount, position.commitment);
		}
		IERC20(config.repToken).safeTransferFrom(owner, address(this), amount);
		emit PrincipalDeposited(owner, amount);
	}

	function withdrawPrincipal(uint256 amount, address recipient) external nonReentrant {
		_withdrawPrincipal(msg.sender, amount, recipient);
	}
	function _withdrawPrincipal(address owner, uint256 amount, address recipient) private {
		_checkpointAccounting();
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		if (Zoltar(config.zoltar).getForkTime(config.universeId) == 0)
			_serveRetirement(owners[owner].account.positionId);
		DelegateCall.invoke(config.lifecycleDelegate, abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.withdrawPrincipal, (owner, amount, recipient)));
	}

	function setHealthTarget(uint256 targetHealthFactorBps) external nonReentrant {
		_changeHealthTarget(msg.sender, targetHealthFactorBps);
	}
	function _changeHealthTarget(address owner, uint256 targetHealthFactorBps) private {
		_requireOpen();
		_checkpointAccounting();
		_settleOwner(owner);
		_setHealthTarget(owner, targetHealthFactorBps);
	}
	/// @dev The caller has required an open universe, checkpointed fees, and settled the owner.
	function _setHealthTarget(address owner, uint256 targetHealthFactorBps) private {
		DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.setHealthTarget, (owner, targetHealthFactorBps)));
	}

	/// @notice Set the owner's single commitment, which all deposited principal backs.
	/// @dev Raising or keeping it applies at once and must meet the owner's health
	/// target at a fresh price. Lowering can cure an uncovered deficit immediately
	/// when it meets the economic minimum and capacity permits; a smaller deficit
	/// queues the whole reduction for partial and full exits alike. A pending
	/// request accepts only its saved value, which may cure the position in place.
	function setCommitment(uint256 commitment) external nonReentrant returns (uint96 id) {
		return _setCommitment(msg.sender, commitment, 0, USE_ACCEPTED_PRICE);
	}
	/// @notice Raise the commitment under a funded growth report's price floor.
	function setCommitmentWithReport(uint256 reportId, uint256 commitment) external nonReentrant returns (uint96 id) {
		return _setCommitment(msg.sender, commitment, reportId, USE_FUNDED_REPORT);
	}
	function _setCommitment(address owner, uint256 commitment, uint256 reportId, bool useReport) private returns (uint96 id) {
		_requireOpen();
		_checkpointAccounting();
		_settleOwner(owner);
		id = owners[owner].account.positionId;
		SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(id);
		bool pending = position.batch != 0;
		require(!pending || commitment == position.remainingCommitment, 'Retirement pending');
		if (commitment >= position.commitment) {
			_requireFresh();
			return
				abi.decode(DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.authorize, (owner, commitment, reportId, useReport, position.rep, position.commitment))), (uint96));
		}
		require(!useReport, 'Reports price growth only');
		require(commitment == 0 || commitment >= minimumCommitmentAttoEth(), 'Commitment below minimum');
		uint256 current = position.commitment;
		if (isPriceValid()) current -= _cure(id, commitment, commitment == 0);
		if (current > commitment && !pending)
			commitmentIndex.requestRetirement(id, commitment, minimumCommitmentAttoEth());
		_serveRetirement(id);
	}

	/// @notice Execute any owner's ready retirement request. Serving only carries out
	/// the owner's own request and its REP stays with that owner, so anyone may call
	/// it; an owner cannot keep an ineligible request reserving spare it does not supply.
	/// A position without a pending request is left unchanged.
	function serveRetirement(uint96 id) external nonReentrant {
		_serveOwnerRetirement(id);
	}
	function _serveOwnerRetirement(uint96 id) private {
		_requireOpen();
		_checkpointAccounting();
		// The owner paths below serve only an owner's own position, never the cohort's.
		require(id == 0 || id != repairAuctionCohort.positionId, 'Claim an individual repair auction bid');
		_serveRetirement(id);
	}
	/// @dev The caller has required an unforked universe.
	function _serveRetirement(uint96 id) private {
		if (id == 0 || !isPriceValid()) return;
		SecurityPoolCommitmentIndex.Retirement memory result = commitmentIndex.retire(conservativePrice, demandAttoEth, id);
		retirementCashAttoRep += result.rep;
		// A partial retirement leaves the served position itself as the boundary.
		if (result.boundaryPositionId != 0) {
			SecurityPoolCommitmentIndex.Account memory boundary = commitmentIndex.accountOf(id);
			_replace(id, boundary.rep, boundary.commitment);
		}
		if (result.commitment != 0) emit RetirementServed(result.rep, result.commitment);
	}

	/// @dev All question liabilities enter through this aggregate, after old-time fees.
	function setDemand(uint256 demand) external onlyDemandAccounting {
		_requireOpen();
		_checkpointAccounting();
		if (demand > demandAttoEth) {
			_requireFresh();
			require(demand <= commitmentIndex.eligibleActiveCommitment(conservativePrice), 'Healthy commitment insufficient');
		}
		demandAttoEth = demand;
	}

	/// @dev The book may remove matured liabilities during the pre-mutation fee
	/// checkpoint. Do not change index weights until all old-time income is paid.
	function synchronizeDemand(uint256 demand) external onlyDemandAccounting {
		require(demand <= demandAttoEth, 'Sync cannot add demand');
		demandAttoEth = demand;
	}

	/// @notice Account for collateral donated to restore existing claims.
	/// The canonical settlement checkpoints old fees before receiving cash,
	/// then supplies its actual active cash balance. No new shares are minted.
	function recordSettlementRepair(uint256 demand) external {
		_requireInitialized();
		DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.recordSettlementRepair, (demand)));
	}

	/// @notice Adopt the canonical feed's newly accepted price. The feed calls only after it
	/// has required open reporting, a fresh report and a nonzero liquidation price, outside any
	/// report operation, and passes its new acceptance epoch and dispute uncertainty.
	/// @dev Checkpoints all income at the cached old price before adopting the new one, then
	/// lets settlement enable fee accrual. All acceptance changes are atomic.
	function acceptPrice(uint256 price, uint48 validUntil, uint256 epoch, uint256 uncertainty) external onlyPriceFeed {
		_checkpointAccounting();
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		DelegateCall.invoke(config.lifecycleDelegate, abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.acceptPrice, (price, validUntil, epoch, uncertainty)));
		ICapitalSettlementAccounting(config.settlement).activateFees(config.universeId);
	}

	function checkpoint() external nonReentrant {
		_checkpointAccounting();
	}
	function _checkpointAccounting() private {
		if (importing) return;
		if (checkpointing) return;
		checkpointing = true;
		// The canonical book pauses cash-funded fees at stale-price boundaries.
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		ICapitalSettlementAccounting(config.settlement).checkpointCapitalFees(config.universeId, uint48(Math.min(_effectiveTime(config), priceValidUntil)));
		// Purchase and resolution fees keep their original vesting dates after a fork and belong
		// to the commitments at the last accepted price, including during a price
		// lapse; without an accepted price, all of them are unassigned and burned.
		// Every weight mutation checkpoints first.
		_creditEarnings(feeStreams.checkpoint());
		checkpointing = false;
	}

	/// @dev Income belonging to unhealthy or stale intervals can never become a
	/// new provider's jackpot, and no shared pot exists to receive it. Burn it.
	function _creditEarnings(uint256 ethAmount) private {
		if (ethAmount == 0) return;
		pendingBurnCash += commitmentIndex.creditProportionalFees(conservativePrice, ethAmount);
	}

	/// @notice Flush quarantined collateral independently of REP operations.
	function flushBurn() external nonReentrant {
		uint256 amount = pendingBurnCash;
		pendingBurnCash = 0;
		_sendCollateral(Constants.BURN_ADDRESS, amount);
		if (amount != 0) emit UnassignedFeesBurned(amount);
	}

	modifier onlySettlement() {
		require(msg.sender == settlement(), 'Only capital settlement');
		_;
	}

	/// @dev Settlement keeps the earned cash, owed to this ledger, until an earnings or burn payout needs it.
	function creditDeferredTimedFees(uint256 cash) external onlySettlement {
		_creditEarnings(cash);
	}

	/// @notice Vest a purchase fee over the purchase-fee period.
	/// @dev Settlement has already transferred `cash` collateral from the buyer to this ledger.
	function fundVestedFees(uint256 cash) external onlySettlement {
		_fundFees(PURCHASE_FEES, cash);
	}

	/// @notice Vest a resolution fee over the resolution-fee period while settlement keeps its custody,
	/// owed to this ledger, so reporting never depends on a collateral transfer.
	function fundDeferredResolutionFees(uint256 cash) external onlySettlement {
		_fundFees(RESOLUTION_FEES, cash);
	}

	function _fundFees(uint8 kind, uint256 cash) private {
		require(!importing, 'Capital imports are not complete');
		_checkpointAccounting();
		feeStreams.addStream(kind, cash);
	}

	function claimEarnings(address recipient) external nonReentrant {
		_claimEarnings(msg.sender, recipient);
	}
	function _claimEarnings(address owner, address recipient) private {
		_checkpointAccounting();
		DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.claimEarnings, (owner, recipient)));
	}

	/// @dev Cut unbacked commitment down to `target`. Only the owner's own
	/// `setCommitment` and a takeover, which needs an adverse observation, cure.
	function _cure(uint96 id, uint256 target, bool ownerExit) private returns (uint256) {
		return
			abi.decode(DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.cure, (id, target, ownerExit))), (uint256));
	}

	/// @notice Keeper-owned acquisition with signed owner exposure and quote bounds.
	function takeOverWithBounds(uint96 id, uint256 commitment, uint256 minimumTakeoverReward, uint256 maximumOwnRep, TakeoverBounds calldata bounds) external nonReentrant returns (uint96 receiverId) {
		_prepareTakeover();
		return _takeOver(msg.sender, false, id, commitment, minimumTakeoverReward, maximumOwnRep, bounds);
	}
	function takeOverRepairAuctionBid(uint256 bidId, uint256 commitment, uint256 minimumTakeoverReward, uint256 maximumOwnRep, TakeoverBounds calldata bounds) external nonReentrant returns (uint96 receiverId) {
		_prepareTakeover();
		uint96 id = _claimRepairAuctionBid(bidId);
		return _takeOver(msg.sender, false, id, commitment, minimumTakeoverReward, maximumOwnRep, bounds);
	}
	/// @notice Execute one listed operation as its funding sponsor, authenticated by the feed.
	/// @dev The feed isolates each attempt. Shared operations receive the owner explicitly.
	function executeReportOperation(address sponsor, bytes calldata data) external onlyPriceFeed nonReentrant {
		require(sponsor != address(0), 'Invalid report sponsor');
		require(data.length >= 4, 'Not a report operation');
		bytes4 selector = bytes4(data);
		bytes calldata arguments = data[4:];
		if (selector == this.deposit.selector) {
			_deposit(sponsor, abi.decode(arguments, (uint256)));
		} else if (selector == this.depositAndSetHealthTarget.selector) {
			(uint256 amount, uint256 target) = abi.decode(arguments, (uint256, uint256));
			_deposit(sponsor, amount);
			_setHealthTarget(sponsor, target);
		} else if (selector == this.withdrawPrincipal.selector) {
			(uint256 amount, address recipient) = abi.decode(arguments, (uint256, address));
			_withdrawPrincipal(sponsor, amount, recipient);
		} else if (selector == this.setHealthTarget.selector) {
			_changeHealthTarget(sponsor, abi.decode(arguments, (uint256)));
		} else if (selector == this.setCommitment.selector) {
			_setCommitment(sponsor, abi.decode(arguments, (uint256)), 0, USE_ACCEPTED_PRICE);
		} else if (selector == this.setCommitmentWithReport.selector) {
			(uint256 reportId, uint256 commitment) = abi.decode(arguments, (uint256, uint256));
			_setCommitment(sponsor, commitment, reportId, USE_FUNDED_REPORT);
		} else if (selector == this.claimEarnings.selector) {
			_claimEarnings(sponsor, abi.decode(arguments, (address)));
		} else if (selector == this.serveRetirement.selector) {
			_serveOwnerRetirement(abi.decode(arguments, (uint96)));
		} else if (selector == this.claimRepairAuctionBids.selector) {
			_claimRepairAuctionBids(abi.decode(arguments, (uint256[])));
		} else if (selector == this.takeOverWithBounds.selector || selector == this.takeOverRepairAuctionBid.selector) {
			_prepareTakeover();
			uint96 id;
			uint256 commitment;
			uint256 reward;
			uint256 ownRep;
			TakeoverBounds memory bounds;
			if (selector == this.takeOverRepairAuctionBid.selector) {
				uint256 bidId;
				(bidId, commitment, reward, ownRep, bounds) = abi.decode(arguments, (uint256, uint256, uint256, uint256, TakeoverBounds));
				id = _claimRepairAuctionBid(bidId);
			} else {
				(id, commitment, reward, ownRep, bounds) = abi.decode(arguments, (uint96, uint256, uint256, uint256, TakeoverBounds));
			}
			_takeOver(sponsor, true, id, commitment, reward, ownRep, bounds);
		} else {
			revert('Not a report operation');
		}
	}

	/// @dev Checkpoint before a takeover can materialize a bid or change position weights.
	function _prepareTakeover() private {
		_requireOpen();
		_checkpointAccounting();
	}

	/// @dev The caller has required an open universe and checkpointed fees. The
	/// index requires an existing adverse observation. Its auction remains
	/// executable at the last accepted valuation after that report expires.
	function _takeOver(address owner, bool allowUnspecifiedEpoch, uint96 id, uint256 commitment, uint256 minimumTakeoverReward, uint256 maximumOwnRep, TakeoverBounds memory bounds) private returns (uint96) {
		return
			abi.decode(DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.takeOver, (owner, allowUnspecifiedEpoch, id, commitment, minimumTakeoverReward, maximumOwnRep, bounds))), (uint96));
	}

	/// @notice Freeze weights at the fork once. Returns the pledged backing and commitment that
	/// owners then divide among the branches; the fork coordinator keeps them.
	function freeze() external onlyForkAuthority returns (uint256 backingAttoRep, uint256 commitmentAttoEth) {
		require(zoltar().getForkTime(universeId()) != 0, 'Universe has not forked');
		require(!frozen, 'Capital already frozen');
		_checkpointAccounting();
		(backingAttoRep, commitmentAttoEth) = commitmentIndex.totals();
		frozen = true;
	}

	/// @notice Fork choices preserve exact owner principal and retirement intent.
	function exportChoice(address owner) external onlyForkAuthority returns (ChoicePosition memory choice, uint256 target) {
		return
			abi.decode(DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.exportChoice, (owner))), (ChoicePosition, uint256));
	}
	function beginForkImport() external onlyForkAuthority {
		DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.beginForkImport, ()));
	}
	function importChoice(address owner, ChoicePosition calldata position, uint256 target) external onlyForkAuthority {
		DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.importChoice, (owner, position, target)));
	}
	function finishForkImport(uint256 fundedDemand) external onlyForkAuthority {
		DelegateCall.invoke(address(lifecycleDelegate()), abi.encodeCall(SecurityPoolCapitalLifecycleDelegate.finishForkImport, (fundedDemand)));
	}
	/// @notice Send the frozen pledged backing to the fork coordinator, which migrates it once.
	function releaseForkBacking(uint256 backingAttoRep) external onlyForkAuthority {
		require(frozen, 'Fork backing release unavailable');
		if (backingAttoRep != 0) repToken().safeTransfer(msg.sender, backingAttoRep);
	}

	/// @notice Recovery invalidates the old interval immediately, before a keeper
	/// touches the position. Uninterrupted distress retains its original clock.
	function liquidationElapsed(uint96 id) external view returns (uint256) {
		return commitmentIndex.liquidationElapsed(id);
	}
	function liquidationPenaltyPaid(uint96 id) external view returns (uint256) {
		return commitmentIndex.liquidationPenaltyPaid(id);
	}
	function liquidationStarted(uint96 id) public view returns (uint48 started) {
		return commitmentIndex.liquidationStarted(id);
	}
	function _replace(uint96 id, uint256 rep, uint256 commitment) private {
		uint256 maxPrice = maximumHealthyPriceOf(rep, commitment, securityMultiplierBps());
		commitmentIndex.replace(id, rep, commitment, maxPrice);
		if (commitment == 0 || (isPriceValid() && maxPrice >= liquidationPrice)) commitmentIndex.clearLiquidation(id);
	}
}
