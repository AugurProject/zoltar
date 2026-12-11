// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { SecurityPoolCapitalDelegate } from './SecurityPoolCapitalState.sol';
import { ISecurityPoolForkCoordinator } from '../../interfaces/ISecurityPoolForkCoordinator.sol';
import { ISecurityPoolRepairAuctionCapital } from '../../interfaces/ISecurityPoolRepairAuctionCapital.sol';
import { SecurityPoolCommitmentIndex, maximumHealthyPriceOf } from '../commitments/SecurityPoolCommitmentIndex.sol';

/// @notice A funded auction cohort represents individually owned, equal-ratio
/// lots. Each bid is claimed on its own: its winning lots join the bidder's
/// account and the bidder's unclaimed-bid count falls. No path loops over a
/// bidder's bids, so a bidder may place any number of them.
/// @dev Every winning lot joins the cohort at installation, and the cohort only
/// shrinks by whole claimed lots, so each unclaimed lot is owed the same share of
/// the cohort's fees. A claim first spreads the cohort's newly accrued fees over
/// the remaining lots in a cumulative per-lot accumulator, carrying the division
/// remainder forward, then pays its lots times the accumulator, floored. A bid's
/// fees therefore depend only on the accrual history, not on which other bids were
/// claimed before it. The floors never pay out more than was accrued. Their dust stays
/// in `unallocatedFeesAttoEth` after the last claim, owned by no account: below one attoETH
/// per claimed winning bid, plus the carried remainder, which is below the lot count at
/// the last accrual divided by 1e18 attoETH, so below one attoETH while the cohort has fewer
/// than 1e18 lots.
contract SecurityPoolCapitalRepairAuctionDelegate is SecurityPoolCapitalDelegate {
	event RepairAuctionCohortInstalled(address indexed adapter, uint96 indexed positionId, uint256 lots, uint256 repPerLot, uint256 commitmentPerLot);
	event RepairAuctionBidClaimed(uint256 indexed bidId, address indexed bidder, uint96 indexed positionId, uint256 principal, uint256 commitment);

	function install(address adapter, uint256 lots, uint256 repPerLot, uint256 commitmentPerLot) external onlyDelegateCall {
		require(importing && address(repairAuctionCohort.adapter) == address(0), 'Auction cohort installation unavailable');
		require(adapter.code.length != 0 && lots != 0 && repPerLot != 0 && commitmentPerLot >= minimumCommitmentAttoEth(), 'Invalid auction cohort');
		// The ordinary index floors REP before dividing by K. This congruence
		// makes that first division exact per lot, including a one-lot winner.
		uint256 multiplier = securityMultiplierBps();
		require(mulmod(repPerLot, SecurityPoolUtils.BPS_DENOMINATOR, multiplier) == 0, 'Auction collateral ratio rounds per vault');
		uint256 principal = lots * repPerLot;
		uint256 commitment = lots * commitmentPerLot;
		(uint256 existing, ) = commitmentIndex.totals();
		require(repToken().balanceOf(address(this)) >= existing + principal + totalFreeAttoRep + retirementCashAttoRep, 'Auction principal unfunded');
		uint256 threshold = maximumHealthyPriceOf(repPerLot, commitmentPerLot, multiplier);
		uint96 id = commitmentIndex.importPosition(adapter, principal, commitment, threshold, 0, 0, 0);
		repairAuctionCohort = RepairAuctionCohort({adapter: ISecurityPoolRepairAuctionCapital(adapter), positionId: id, remainingLots: lots, repPerLot: repPerLot, commitmentPerLot: commitmentPerLot, unallocatedFeesAttoEth: 0, feesPerLot: 0, feesPerLotRemainder: 0});
		emit RepairAuctionCohortInstalled(adapter, id, lots, repPerLot, commitmentPerLot);
	}

	/// @notice Claim one bid. Its winning lots, if any, join the bidder's account:
	/// a new position when it has none, otherwise a merge into its live position.
	/// A bid that won nothing only stops counting as unclaimed. Repeating a claim
	/// changes nothing.
	/// @return The bidder's position after claiming.
	/// @dev Filled lots exist only after the fork coordinator installed this auction's cohort, which is
	/// always active and never retires.
	function claimBid(uint256 bidId) external onlyDelegateCall returns (uint96) {
		require(!importing, 'Auction capital unavailable');
		ISecurityPoolRepairAuctionCapital auction = _repairAuction(forkAuthority(), universeId());
		// An unfinalized auction claims only bids already excluded by better ones.
		ISecurityPoolRepairAuctionCapital.BidPosition memory bid = auction.claimBid(bidId);
		address bidder = bid.bidder;
		require(bidder != address(0), 'Auction bid missing');
		OwnerState storage state = owners[bidder];
		Owner storage account = state.account;
		if (bid.claimed) return account.positionId;
		state.unclaimedRepairAuctionBids -= 1;
		if (bid.filledLots == 0) return account.positionId;
		RepairAuctionCohort storage cohort = repairAuctionCohort;
		// Claim released REP and fees first, so the receiving position is live.
		_settleOwner(bidder);
		require(!state.exported, 'Auction bidder already exported');
		(, uint256 addedEth, ) = commitmentIndex.claim(cohort.positionId);
		// Only a new accrual moves the accumulator, so claims alone never change
		// what another unclaimed bid is owed.
		if (addedEth != 0) {
			uint256 scaled = addedEth * REPAIR_AUCTION_FEES_PER_LOT_SCALE + cohort.feesPerLotRemainder;
			cohort.feesPerLot += scaled / cohort.remainingLots;
			cohort.feesPerLotRemainder = scaled % cohort.remainingLots;
			cohort.unallocatedFeesAttoEth += addedEth;
		}
		// remainingLots * feesPerLot + remainder never exceeds the scaled unallocated
		// fees, so this floor cannot exceed them.
		uint256 ethFees = (bid.filledLots * cohort.feesPerLot) / REPAIR_AUCTION_FEES_PER_LOT_SCALE;
		cohort.unallocatedFeesAttoEth -= ethFees;
		uint256 principal = bid.filledLots * cohort.repPerLot;
		uint256 commitment = bid.filledLots * cohort.commitmentPerLot;
		cohort.remainingLots -= bid.filledLots;
		uint96 id = account.positionId;
		uint256 maxPrice;
		if (id != 0) {
			SecurityPoolCommitmentIndex.Account memory current = commitmentIndex.accountOf(id);
			maxPrice = maximumHealthyPriceOf(current.rep + principal, current.commitment + commitment, securityMultiplierBps());
		}
		bool merged = id != 0;
		id = commitmentIndex.moveRepairAuctionShare(cohort.positionId, bidder, id, principal, commitment, maxPrice);
		// Like any healthy mutation, a merge healthy at a fresh price ends the receiver's liquidation (#1812).
		if (merged && maxPrice >= liquidationPrice && isPriceValid()) commitmentIndex.clearLiquidation(id);
		account.positionId = id;
		account.feesAttoEth += ethFees;
		emit RepairAuctionBidClaimed(bidId, bidder, id, principal, commitment);
		return id;
	}

	function _repairAuction(address authority, uint248 universe) private view returns (ISecurityPoolRepairAuctionCapital auction) {
		auction = ISecurityPoolForkCoordinator(authority).repairAuctions(universe);
		require(address(auction) != address(0), 'Auction capital unavailable');
	}
}
