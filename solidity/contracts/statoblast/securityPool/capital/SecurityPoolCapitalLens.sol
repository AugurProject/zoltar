// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { SecurityPoolCapitalState } from './SecurityPoolCapitalState.sol';
import { SecurityPoolSettlement } from '../settlement/SecurityPoolSettlement.sol';
import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { SecurityPoolCommitmentIndex, requiredRepOf } from '../commitments/SecurityPoolCommitmentIndex.sol';
import { ISecurityPoolRepairAuctionCapital } from '../../interfaces/ISecurityPoolRepairAuctionCapital.sol';
import { ISecurityPoolForkCoordinator } from '../../interfaces/ISecurityPoolForkCoordinator.sol';

/// @notice Stateless capital views assembled from canonical ledger, index and auction state.
/// @dev Shared by every ledger clone of one implementation. Views do not checkpoint accounting.
contract SecurityPoolCapitalLens {
	uint256 private constant REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e18;
	/// @dev Liquidation and earnings describe an unclaimed winning bid's share of
	/// the cohort. A claimed bid's lots belong to its bidder's account.
	struct RepairAuctionPosition {
		address bidder;
		uint256 principal;
		uint256 commitment;
		uint48 liquidationStarted;
		bool claimed;
		uint256 earnedAttoEth;
	}

	struct PoolState {
		address securityPool;
		uint248 universeId;
		SecurityPoolCommitmentIndex commitmentIndex;
		address repToken;
		uint256 securityMultiplierBps;
		uint256 acceptedPrice;
		uint256 conservativePrice;
		uint256 liquidationPrice;
		uint256 acceptedPriceEpoch;
		uint48 priceValidUntil;
		bool priceValid;
		uint256 demandAttoEth;
		uint256 totalFreeAttoRep;
		uint256 retirementCashAttoRep;
		uint256 totalPledgedAttoRep;
		uint256 totalCommitmentAttoEth;
		uint256 healthyCommitmentAttoEth;
		uint96 currentBatch;
		uint96 nextBatch;
		uint96 lastPositionId;
		uint256 availableMintCapacityAttoEth;
		uint256 forkTime;
		uint256 forkChoiceDeadline;
		uint256 forkRecapitalizationDeadline;
		bool frozen;
		bool importing;
	}
	struct OwnerState {
		SecurityPoolCapitalState.Owner account;
		SecurityPoolCommitmentIndex.Account position;
		uint256 principal;
		uint256 commitment;
		uint256 withdrawable;
		uint256 ownerConservativePrice;
		uint256 accruedFeesAttoEth;
		bool exported;
		uint256 unclaimedRepairAuctionBids;
		uint48 liquidationStarted;
		uint256 liquidationElapsed;
		uint256 liquidationPenaltyPaid;
		SecurityPoolCommitmentIndex.RetirementPreview retirement;
	}
	/// @notice Canonical current pool state, including usable capacity and the coordinator's fork windows.
	/// @dev No checkpoint is simulated. A stale price makes healthy commitment zero, as in ledger.totals().
	function poolState(SecurityPoolCapitalLedger host) external view returns (PoolState memory result) {
		result.securityPool = host.securityPool();
		result.universeId = host.universeId();
		result.commitmentIndex = host.commitmentIndex();
		require(address(result.commitmentIndex) != address(0), 'Capital not initialized');
		result.repToken = address(host.repToken());
		result.securityMultiplierBps = host.securityMultiplierBps();
		result.acceptedPrice = host.acceptedPrice();
		result.conservativePrice = host.conservativePrice();
		result.liquidationPrice = host.liquidationPrice();
		result.acceptedPriceEpoch = host.acceptedPriceEpoch();
		result.priceValidUntil = host.priceValidUntil();
		result.priceValid = host.isPriceValid();
		result.demandAttoEth = host.demandAttoEth();
		result.totalFreeAttoRep = host.totalFreeAttoRep();
		result.retirementCashAttoRep = host.retirementCashAttoRep();
		(result.totalPledgedAttoRep, result.totalCommitmentAttoEth, result.healthyCommitmentAttoEth) = host.totals();
		result.currentBatch = result.commitmentIndex.currentBatch();
		result.nextBatch = result.commitmentIndex.nextBatch();
		result.lastPositionId = result.commitmentIndex.lastPositionId();
		result.availableMintCapacityAttoEth = SecurityPoolSettlement(host.settlement()).availableMintCapacity(result.universeId);
		result.forkTime = host.zoltar().getForkTime(result.universeId);
		ISecurityPoolForkCoordinator coordinator = ISecurityPoolForkCoordinator(host.forkAuthority());
		result.forkChoiceDeadline = coordinator.getForkChoiceDeadline(result.universeId);
		result.forkRecapitalizationDeadline = coordinator.getForkRecapitalizationDeadline(result.universeId);
		result.frozen = host.frozen();
		result.importing = host.importing();
	}
	/// @notice An owner's own account and lazy indexed position. Unclaimed winning bids remain separate.
	/// @dev accruedFeesAttoEth includes only fees credited to the account or index, not future checkpoint income.
	/// Retirement readiness describes this state; execution may checkpoint matured demand first.
	function ownerState(SecurityPoolCapitalLedger host, address holder) external view returns (OwnerState memory result) {
		result.account = host.ownerAccount(holder);
		SecurityPoolCommitmentIndex index = host.commitmentIndex();
		result.position = index.accountOf(result.account.positionId);
		result.ownerConservativePrice = host.ownerConservativePrice(holder);
		(result.principal, result.commitment, result.withdrawable, result.retirement) = _collateral(host, holder, index, result.account, result.position, result.ownerConservativePrice);
		result.accruedFeesAttoEth = result.account.feesAttoEth + result.position.ethFees;
		result.exported = host.exported(holder);
		result.unclaimedRepairAuctionBids = host.unclaimedRepairAuctionBids(holder);
		if (result.account.positionId != 0) {
			result.liquidationStarted = index.liquidationStarted(result.account.positionId);
			result.liquidationElapsed = index.liquidationElapsed(result.account.positionId);
			result.liquidationPenaltyPaid = index.liquidationPenaltyPaid(result.account.positionId);
		}
	}
	function ownerCollateral(SecurityPoolCapitalLedger host, address holder) external view returns (uint256 principal, uint256 commitment, uint256 withdrawable) {
		SecurityPoolCapitalState.Owner memory owner = host.ownerAccount(holder);
		SecurityPoolCommitmentIndex index = host.commitmentIndex();
		(principal, commitment, withdrawable, ) = _collateral(host, holder, index, owner, index.accountOf(owner.positionId), host.ownerConservativePrice(holder));
	}
	function _collateral(SecurityPoolCapitalLedger host, address holder, SecurityPoolCommitmentIndex index, SecurityPoolCapitalState.Owner memory owner, SecurityPoolCommitmentIndex.Account memory position, uint256 ownerPrice)
		private
		view
		returns (
			uint256 principal,
			uint256 commitment,
			uint256 withdrawable,
			SecurityPoolCommitmentIndex.RetirementPreview memory retirement
		)
	{
		if (position.batch != 0 && position.commitment != 0)
			retirement = index.previewRetirement(owner.positionId, host.conservativePrice(), host.demandAttoEth());
		withdrawable = owner.freeAttoRep + position.releasedRep;
		principal = withdrawable + position.rep;
		commitment = position.commitment;
		if (commitment == 0) return (principal, 0, principal, retirement);
		if (
			host.importing() ||
			host.exported(holder) ||
			host.zoltar().getForkTime(host.universeId()) != 0 ||
			!host.isPriceValid() ||
			index.eligibleCommitment(host.conservativePrice()) < host.demandAttoEth()
		) return (principal, commitment, withdrawable, retirement);
		uint256 target =
			owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps;
		uint256 withdrawalCommitment = commitment;
		if (position.batch != 0 && retirement.status == SecurityPoolCommitmentIndex.RetirementStatus.Ready)
			withdrawalCommitment -= position.commitment - position.remainingCommitment;
		uint256 required = requiredRepOf(withdrawalCommitment, ownerPrice, host.securityMultiplierBps(), target);
		if (position.rep > required) withdrawable += position.rep - required;
	}
	/// @notice Each bid's winning lots. Once claimed, they are part of the bidder's
	/// account, whose own position (`ownerAccount(bidder).positionId`) and
	/// earnings it reports instead.
	function repairAuctionPositions(SecurityPoolCapitalLedger host, uint256[] calldata bidIds) external view returns (RepairAuctionPosition[] memory results) {
		ISecurityPoolRepairAuctionCapital auction = _repairAuction(host.forkAuthority(), host.universeId());
		(
			ISecurityPoolRepairAuctionCapital adapter,
			uint96 cohortId,
			uint256 remainingLots,
			uint256 repPerLot,
			uint256 commitmentPerLot,
			,
			uint256 feesPerLot,
			uint256 feesPerLotRemainder
		) = host.repairAuctionCohort();
		SecurityPoolCommitmentIndex index = host.commitmentIndex();
		results = new RepairAuctionPosition[](bidIds.length);
		SecurityPoolCommitmentIndex.Account memory aggregate;
		uint48 liquidationStarted;
		bool cohortLoaded;
		for (uint256 slot = 0; slot < bidIds.length; slot++) {
			RepairAuctionPosition memory result = results[slot];
			ISecurityPoolRepairAuctionCapital.BidPosition memory bid = auction.bidPosition(bidIds[slot]);
			result.bidder = bid.bidder;
			result.claimed = bid.claimed;
			// Without an installed cohort no bid won any lot.
			if (address(adapter) != address(auction) || bid.filledLots == 0) continue;
			result.principal = bid.filledLots * repPerLot;
			result.commitment = bid.filledLots * commitmentPerLot;
			if (result.claimed) continue;
			if (!cohortLoaded) {
				aggregate = index.accountOf(cohortId);
				liquidationStarted = index.liquidationStarted(cohortId);
				if (aggregate.ethFees != 0)
					feesPerLot +=
						(aggregate.ethFees * REPAIR_AUCTION_FEES_PER_LOT_SCALE + feesPerLotRemainder) / remainingLots;
				cohortLoaded = true;
			}
			result.liquidationStarted = liquidationStarted;
			result.earnedAttoEth = (bid.filledLots * feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;
		}
	}
	function _repairAuction(address authority, uint248 universe) private view returns (ISecurityPoolRepairAuctionCapital auction) {
		auction = ISecurityPoolForkCoordinator(authority).repairAuctions(universe);
		require(address(auction) != address(0), 'Auction capital unavailable');
	}
}
