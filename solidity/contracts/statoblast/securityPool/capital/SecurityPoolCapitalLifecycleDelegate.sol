// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolCapitalBindings } from '../../libraries/bindings/SecurityPoolCapitalBindings.sol';

import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { OraclePriceMath } from '../../oracle/OraclePriceMath.sol';

import { SecurityPoolCapitalDelegate } from './SecurityPoolCapitalState.sol';
import {
	SecurityPoolCommitmentIndex,
	maximumHealthyPriceOf,
	requiredRepOf
} from '../commitments/SecurityPoolCommitmentIndex.sol';
import { ICapitalPriceExposure } from '../../interfaces/ICapitalAccounting.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { Math } from '../../openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { IERC20 } from '../../../IERC20.sol';
import { SafeERC20Ops } from '../../../SafeERC20Ops.sol';

/// @notice Owner registration and bounded fork choices in the custody ledger's context.
/// @dev Direct mutations are rejected. Ledger
/// wrappers guard owner authorization and authenticate fork accounting callers.
contract SecurityPoolCapitalLifecycleDelegate is SecurityPoolCapitalDelegate {
	using SafeERC20Ops for IERC20;
	struct TakeoverPlan {
		uint256 receivedPrincipalAttoRep;
		uint256 remainingMaxPrice;
	}

	/// @dev The ledger checkpoints old-price income and settles the owner first.
	function setHealthTarget(address ownerAddress, uint256 targetHealthFactorBps) external onlyDelegateCall {
		require(targetHealthFactorBps >= SecurityPoolUtils.BPS_DENOMINATOR, 'Health below protocol floor');
		Owner storage owner = owners[ownerAddress].account;
		if (owner.positionId != 0 && targetHealthFactorBps > _target(owner)) {
			require(isPriceValid(), 'Capital price stale');
			SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(owner.positionId);
			require(position.rep >= _requiredRep(ownerAddress, position.commitment, targetHealthFactorBps, securityMultiplierBps()), 'Chosen health target unmet');
		}
		owner.targetHealthFactorBps = targetHealthFactorBps;
		emit HealthTargetSet(ownerAddress, targetHealthFactorBps);
	}

	/// @notice Record a canonical settlement's donation without changing index weights.
	function recordSettlementRepair(uint256 demand) external onlyDelegateCall {
		require(msg.sender == address(ISecurityPool(securityPool()).settlement()), 'Only canonical settlement');
		_requireOpen();
		require(demand >= demandAttoEth, 'Repair cannot remove demand');
		(, uint256 commitment) = commitmentIndex.totals();
		require(demand <= commitment, 'Repair exceeds underwriting commitment');
		demandAttoEth = demand;
	}

	/// @dev The ledger has authenticated the canonical feed, which validated the price (open
	/// reporting, fresh report, nonzero liquidation price), and checkpointed all old-price income.
	function acceptPrice(uint256 price, uint48 validUntil, uint256 epoch, uint256 uncertainty) external onlyDelegateCall {
		acceptedPriceEpoch = epoch;
		acceptedPrice = price;
		conservativePrice = OraclePriceMath.conservativePrice(price, uncertainty);
		liquidationPrice = OraclePriceMath.liquidationPrice(price, uncertainty);
		if (!importing && block.timestamp >= priceValidUntil) commitmentIndex.restartLiquidationClock();
		priceValidUntil = validUntil;
		// Child reports can fund the fork auction before capital activation.
		// Imported positions have no operating health history until imports seal.
		if (!importing) commitmentIndex.observeHealthy(liquidationPrice);
		emit CapitalPriceAccepted(price, validUntil);
	}

	/// @dev The ledger has already checkpointed fees, settled the owner, served
	/// prior retirements, and required an open universe with a fresh accepted
	/// price. It calls only for a commitment at least the current one, which a
	/// position queued for retirement can never request, because its saved
	/// remaining commitment is always below its live commitment.
	function authorize(address ownerAddress, uint256 commitment, uint256 reportId, bool useReport, uint256 oldRep, uint256 oldCommitment) external onlyDelegateCall returns (uint96 id) {
		Owner storage owner = owners[ownerAddress].account;
		uint256 health = _target(owner);
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		require(commitment >= config.minimumCommitmentAttoEth, 'Commitment below minimum');
		id = owner.positionId;
		ICapitalPriceExposure feed = ICapitalPriceExposure(ISecurityPool(config.securityPool).priceFeed(config.universeId));
		if (useReport) {
			(, uint256 totalCommitment) = commitmentIndex.totals();
			(uint256 reportPrice, uint256 epoch) = feed.reportAuthorization(reportId, Math.max(demandAttoEth, totalCommitment - oldCommitment + commitment));
			require(epoch == acceptedPriceEpoch, 'Capital price epoch changed');
			owners[ownerAddress].fundingPrice = FundingPrice(Math.max(ownerConservativePrice(ownerAddress), reportPrice), epoch);
		}
		uint256 rep = owner.freeAttoRep + oldRep;
		uint256 multiplier = config.securityMultiplierBps;
		require(rep >= _requiredRep(ownerAddress, commitment, health, multiplier), 'Chosen health target unmet');
		totalFreeAttoRep -= owner.freeAttoRep;
		owner.freeAttoRep = 0;
		uint256 maxPrice = maximumHealthyPriceOf(rep, commitment, multiplier);
		if (id == 0) {
			id = commitmentIndex.create(ownerAddress, rep, commitment, maxPrice);
			owner.positionId = id;
		} else {
			_replaceAndClear(id, rep, commitment, maxPrice);
		}
		// Keeping the commitment adds no exposure.
		if (!useReport && commitment > oldCommitment) feed.validateExposure();
		emit CommitmentAuthorized(ownerAddress, id, rep, commitment, health);
	}

	/// @dev These owner operations run after the ledger checkpoints old income.
	function withdrawPrincipal(address ownerAddress, uint256 amount, address recipient) external onlyDelegateCall {
		require(recipient != address(0) && recipient != address(this) && amount > 0, 'Invalid capital withdrawal');
		_settleOwner(ownerAddress);
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		Owner storage owner = owners[ownerAddress].account;
		uint256 free = Math.min(amount, owner.freeAttoRep);
		owner.freeAttoRep -= free;
		totalFreeAttoRep -= free;
		uint256 pledged = amount - free;
		if (pledged != 0) {
			require(owner.positionId != 0 && ownerAddress != config.forkAuthority, 'Insufficient owner principal');
			_requireOpen();
			require(isPriceValid(), 'Capital price stale');
			require(commitmentIndex.eligibleCommitment(conservativePrice) >= demandAttoEth, 'Security pool backing insufficient');
			SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(owner.positionId);
			uint256 multiplier = config.securityMultiplierBps;
			require(pledged <= position.rep && position.rep - pledged >= _requiredRep(ownerAddress, position.commitment, _target(owner), multiplier), 'Owner collateral too low');
			uint256 maxPrice = maximumHealthyPriceOf(position.rep - pledged, position.commitment, multiplier);
			// A zero commitment prices at the maximum, so it also clears the liquidation.
			_replaceAndClear(owner.positionId, position.rep - pledged, position.commitment, maxPrice);
		}
		IERC20(config.repToken).safeTransfer(recipient, amount);
		emit PrincipalWithdrawn(ownerAddress, recipient, amount);
	}
	/// @dev Pays to a recipient the owner chooses, so a token that refuses the owner
	/// cannot strand the collateral earnings.
	function claimEarnings(address ownerAddress, address recipient) external onlyDelegateCall {
		require(recipient != address(0) && recipient != address(this), 'Invalid earnings recipient');
		_settleOwner(ownerAddress);
		Owner storage owner = owners[ownerAddress].account;
		uint256 ethAmount = owner.feesAttoEth;
		owner.feesAttoEth = 0;
		_sendCollateral(recipient, ethAmount);
		emit EarningsClaimed(ownerAddress, ethAmount);
	}

	function cure(uint96 id, uint256 target, bool ownerExit) external onlyDelegateCall returns (uint256 removed) {
		// The ledger passes only the caller's own live position, never the auction cohort.
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		SecurityPoolCommitmentIndex.Cure memory result = commitmentIndex.cure(id, liquidationPrice, config.securityMultiplierBps, config.minimumCommitmentAttoEth, demandAttoEth, target, ownerExit);
		removed = result.removed;
		_recordCure(id, result);
	}

	function takeOver(address receiverOwner, bool allowUnspecifiedEpoch, uint96 id, uint256 commitment, uint256 minimumTakeoverReward, uint256 maximumOwnRep, TakeoverBounds calldata bounds) external onlyDelegateCall returns (uint96 receiverId) {
		SecurityPoolCapitalBindings.Config memory config = SecurityPoolCapitalBindings.read();
		uint256 multiplier = config.securityMultiplierBps;
		uint256 minimumCommitment = config.minimumCommitmentAttoEth;
		(
			SecurityPoolCommitmentIndex.Cure memory cured,
			SecurityPoolCommitmentIndex.Account memory source,
			uint256 repaired,
			uint256 takeoverReward,
			uint256 debit
		) = commitmentIndex.takeover(id, repairAuctionCohort.positionId, receiverOwner, commitment, minimumCommitment, demandAttoEth, liquidationPrice, conservativePrice, multiplier, isPriceValid());
		require(takeoverReward >= minimumTakeoverReward, 'Takeover reward below minimum');
		_recordCure(id, cured);
		// A cure that alone repairs the source leaves nothing to take over.
		if (repaired == 0) return 0;
		commitment = repaired;
		ICapitalPriceExposure feed = ICapitalPriceExposure(ISecurityPool(config.securityPool).priceFeed(config.universeId));
		require(source.rep <= feed.acceptedRepExposureLimitAttoRep(), 'Accepted report REP exposure exceeded');
		_settleOwner(receiverOwner);
		Owner storage receiver = owners[receiverOwner].account;
		require(acceptedPriceEpoch == bounds.expectedAcceptedPriceEpoch || (bounds.expectedAcceptedPriceEpoch == 0 && allowUnspecifiedEpoch), 'Takeover price epoch changed');
		require(_target(receiver) == bounds.expectedTargetHealthFactorBps, 'Takeover owner target changed');
		require(source.batch == bounds.expectedSourceBatch, 'Takeover source cohort changed');
		receiverId = receiver.positionId;
		SecurityPoolCommitmentIndex.Account memory existing;
		if (receiverId != 0) {
			existing = commitmentIndex.accountOf(receiverId);
			require(existing.batch == source.batch || existing.batch == 0, 'Receiver retirement differs');
		}
		// Any previously idle receiver principal joins its one live position.
		uint256 receiverFreePrincipalAttoRep = receiver.freeAttoRep;
		require(receiverFreePrincipalAttoRep <= maximumOwnRep, 'Receiver consent exceeded');
		uint256 requiredReceiverPrincipalAttoRep = _requiredRep(receiverOwner, existing.commitment + commitment, _target(receiver), multiplier);
		require(existing.rep + receiverFreePrincipalAttoRep + takeoverReward >= requiredReceiverPrincipalAttoRep, 'Receiver collateral insufficient');
		require(existing.commitment + commitment >= minimumCommitment, 'Receiver commitment below minimum');
		TakeoverPlan memory plan = TakeoverPlan({receivedPrincipalAttoRep: receiverFreePrincipalAttoRep + takeoverReward, remainingMaxPrice: maximumHealthyPriceOf(source.rep - debit, source.commitment - commitment, multiplier)});
		require(existing.rep + plan.receivedPrincipalAttoRep <= bounds.maximumOwnerPrincipal, 'Takeover owner principal exceeds limit');
		require(existing.commitment + commitment <= bounds.maximumOwnerCommitment, 'Takeover owner commitment exceeds limit');
		receiverId = _transferTakeoverPosition(id, commitment, debit, receiver, existing, plan, receiverOwner, minimumCommitment, multiplier);
		// A fully transferred source has the maximum sentinel price.
		if (isPriceValid() && plan.remainingMaxPrice >= liquidationPrice) commitmentIndex.clearLiquidation(id);
		receiver.freeAttoRep -= receiverFreePrincipalAttoRep;
		totalFreeAttoRep -= receiverFreePrincipalAttoRep;
		owners[source.owner].account.freeAttoRep += debit - takeoverReward;
		totalFreeAttoRep += debit - takeoverReward;
		emit CommitmentTakenOver(id, receiverId, commitment, takeoverReward);
	}

	function _transferTakeoverPosition(uint96 id, uint256 commitment, uint256 debit, Owner storage receiver, SecurityPoolCommitmentIndex.Account memory existing, TakeoverPlan memory plan, address receiverOwner, uint256 minimumCommitment, uint256 multiplier) private returns (uint96 receiverId) {
		// A receiver without a position has an empty `existing` account.
		uint256 receiverPrincipalAttoRep = existing.rep + plan.receivedPrincipalAttoRep;
		uint256 receiverCommitmentAttoEth = existing.commitment + commitment;
		uint256 maxPrice = maximumHealthyPriceOf(receiverPrincipalAttoRep, receiverCommitmentAttoEth, multiplier);
		receiverId = receiver.positionId;
		if (receiverId == 0) {
			receiverId = commitmentIndex.split(id, receiverOwner, debit, commitment, plan.remainingMaxPrice, maxPrice, minimumCommitment);
			receiver.positionId = receiverId;
		} else
			commitmentIndex.transferTo(id, receiverId, debit, commitment, plan.remainingMaxPrice, maxPrice, minimumCommitment);
		// Balanced transfer preserved a closed cohort's commitment. This replacement only
		// adjusts collateral and therefore cannot refill that cohort.
		_replaceAndClear(receiverId, receiverPrincipalAttoRep, receiverCommitmentAttoEth, maxPrice);
	}

	function exportChoice(address owner) external onlyDelegateCall returns (ChoicePosition memory choice, uint256 target) {
		require(frozen && !owners[owner].exported, 'Fork choice unavailable');
		require(owners[owner].unclaimedRepairAuctionBids == 0, 'Claim repair auction bids before choosing');
		_settleOwner(owner);
		Owner storage account = owners[owner].account;
		uint96 id = account.positionId;
		if (id != 0) {
			SecurityPoolCommitmentIndex.Account memory position = commitmentIndex.accountOf(id);
			uint96 batch;
			if (position.batch != 0) batch = position.batch == commitmentIndex.currentBatch() ? 1 : 2;
			choice = ChoicePosition({rep: position.rep, commitment: position.commitment, batch: batch, remainingCommitment: position.remainingCommitment, retirementOrder: commitmentIndex.retirementOrder(id)});
		}
		owners[owner].exported = true;
		target = _target(account);
	}
	/// @dev The index accepts imports only on a fresh index, before any position
	/// or earlier import, and opens and seals them together with `importing`.
	function beginForkImport() external onlyDelegateCall {
		importing = true;
		commitmentIndex.initCohorts(1, 2);
	}
	function importChoice(address owner, ChoicePosition calldata position, uint256 target) external onlyDelegateCall {
		require(importing && target >= SecurityPoolUtils.BPS_DENOMINATOR, 'Fork import unavailable');
		Owner storage account = owners[owner].account;
		require(account.positionId == 0 && account.freeAttoRep == 0, 'Owner already imported');
		account.targetHealthFactorBps = target;
		require(position.commitment != 0 && position.rep != 0, 'Empty fork choice');
		uint96 id = commitmentIndex.importPosition(owner, position.rep, position.commitment, maximumHealthyPriceOf(position.rep, position.commitment, securityMultiplierBps()), position.batch, position.remainingCommitment, position.retirementOrder);
		account.positionId = id;
	}
	function finishForkImport(uint256 fundedDemand) external onlyDelegateCall {
		(uint256 pledged, ) = commitmentIndex.totals();
		require(repToken().balanceOf(address(this)) >= pledged + totalFreeAttoRep + retirementCashAttoRep, 'Fork principal unfunded');
		commitmentIndex.sealImports();
		importing = false;
		demandAttoEth = fundedDemand;
		if (isPriceValid()) commitmentIndex.observeHealthy(liquidationPrice);
	}
	function _recordCure(uint96 id, SecurityPoolCommitmentIndex.Cure memory result) private {
		if (result.removed == 0) return;
		owners[result.owner].account.freeAttoRep += result.freedRep;
		totalFreeAttoRep += result.freedRep;
		emit CommitmentCured(id, result.removed);
	}
	/// @dev As in the ledger's `_replace`, a stale price cannot reset distress: only a fresh price
	/// or an empty commitment clears the liquidation, so a takeover receiver healthy only at a
	/// stale price keeps its liquidation clock (#1877).
	function _replaceAndClear(uint96 id, uint256 rep, uint256 commitment, uint256 maxPrice) private {
		commitmentIndex.replace(id, rep, commitment, maxPrice);
		if (commitment == 0 || (isPriceValid() && maxPrice >= liquidationPrice)) commitmentIndex.clearLiquidation(id);
	}
	function _requiredRep(address ownerAddress, uint256 commitment, uint256 health, uint256 multiplier) private view returns (uint256) {
		return requiredRepOf(commitment, ownerConservativePrice(ownerAddress), multiplier, health);
	}
}
