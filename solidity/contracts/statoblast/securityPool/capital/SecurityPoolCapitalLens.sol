// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { SecurityPoolCapitalState } from './SecurityPoolCapitalState.sol';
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
	function ownerCollateral(SecurityPoolCapitalLedger host, address holder) external view returns (uint256 principal, uint256 commitment, uint256 withdrawable) {
		SecurityPoolCapitalState.Owner memory owner = host.ownerAccount(holder);
		SecurityPoolCommitmentIndex index = host.commitmentIndex();
		SecurityPoolCommitmentIndex.Account memory position = index.accountOf(owner.positionId);
		withdrawable = owner.freeAttoRep + position.releasedRep;
		principal = withdrawable + position.rep;
		commitment = position.commitment;
		if (commitment == 0) return (principal, 0, principal);
		if (
			host.importing() ||
			host.exported(holder) ||
			host.zoltar().getForkTime(host.universeId()) != 0 ||
			!host.isPriceValid() ||
			index.eligibleCommitment(host.conservativePrice()) < host.demandAttoEth()
		) return (principal, commitment, withdrawable);
		uint256 target =
			owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps;
		uint256 withdrawalCommitment = commitment;
		if (
			position.batch != 0 &&
			index.previewRetirement(owner.positionId, host.conservativePrice(), host.demandAttoEth()).status ==
				SecurityPoolCommitmentIndex.RetirementStatus.Ready
		) withdrawalCommitment -= position.commitment - position.remainingCommitment;
		uint256 required = requiredRepOf(withdrawalCommitment, host.ownerConservativePrice(holder), host.securityMultiplierBps(), target);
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
