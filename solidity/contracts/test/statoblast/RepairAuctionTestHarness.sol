// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolRepairAuctionBindings } from '../../statoblast/libraries/bindings/SecurityPoolRepairAuctionBindings.sol';

import { IERC20 } from '../../IERC20.sol';
import { SecurityPoolBoundClones } from '../../statoblast/libraries/SecurityPoolBoundClones.sol';
import { SecurityPoolRepairAuction } from '../../statoblast/securityPool/repair/SecurityPoolRepairAuction.sol';
import { ISecurityPoolRepairAuctionCapital } from '../../statoblast/interfaces/ISecurityPoolRepairAuctionCapital.sol';

/// @dev Acts as pool, capital, feed and coordinator for real auction clones with controlled inventory and quotes.
/// At price one and multiplier `grid * 10000`, a lot of size L requires ceil(L / 1e18) REP grid units.
contract RepairAuctionTestHarness {
	uint248 public constant UNIVERSE = 1;
	IERC20 public immutable collateralToken;
	address private immutable implementation;
	uint256 public minimumCommitmentAttoEth;
	uint256 public securityMultiplierBps;
	uint256 public conservativePrice;
	uint256 public lastSettlementTimestamp;
	uint256 public registeredBids;

	constructor(IERC20 token, address auctionImplementation) {
		collateralToken = token;
		implementation = auctionImplementation;
	}

	/// @notice Opens a clone with `inventory` REP, collateral shortfall `lot * target`, and minimum lot size `lot`.
	function create(uint256 closesAt, uint256 inventory, uint256 lot, uint256 target, uint256 grid) external returns (SecurityPoolRepairAuction auction) {
		minimumCommitmentAttoEth = lot;
		securityMultiplierBps = grid * 10_000;
		auction = SecurityPoolRepairAuction(SecurityPoolBoundClones.create(implementation, SecurityPoolRepairAuctionBindings.encode(SecurityPoolRepairAuctionBindings.Config({forkAuthority: address(this), securityPool: address(this), universeId: UNIVERSE, closesAt: closesAt, inventoryAttoRep: inventory, shortfallAttoEth: lot * target, capital: address(this), collateralToken: address(collateralToken), minimumLotAttoEth: lot, securityMultiplierBps: grid * 10_000, repGrid: grid}))));
		auction.initialize();
		conservativePrice = 1;
		lastSettlementTimestamp = block.timestamp;
		auction.open();
	}

	/// @notice Closes at the floor `floorUnits` REP grid units per lot, for a lot of at most 1e18.
	/// Zero units make the closing quote stale, which cancels the sale.
	function finalize(SecurityPoolRepairAuction auction, uint256 floorUnits) external returns (SecurityPoolRepairAuction.Clearing memory) {
		lastSettlementTimestamp = floorUnits == 0 ? 0 : auction.closesAt();
		// ceil(lot * price / 1e18) is then exactly `floorUnits`.
		conservativePrice = (floorUnits * 1e18) / auction.lotAttoEth();
		return auction.finalize();
	}

	function claimBid(SecurityPoolRepairAuction auction, uint256 bidId) external returns (ISecurityPoolRepairAuctionCapital.BidPosition memory) {
		return auction.claimBid(bidId);
	}

	// Security pool, capital ledger and price feed views the auction reads.
	function capitalLedger(uint248) external view returns (address) {
		return address(this);
	}
	function priceFeed(uint248) external view returns (address) {
		return address(this);
	}
	function oracleExposure(uint248) external pure returns (uint256) {
		return 0;
	}
	function priceValidUntil() external pure returns (uint256) {
		return type(uint256).max;
	}
	function acceptedExposureLimitAttoEth() external pure returns (uint256) {
		return type(uint256).max;
	}
	function acceptedRepExposureLimitAttoRep() external pure returns (uint256) {
		return type(uint256).max;
	}
	function registerRepairAuctionBidder(address) external {
		registeredBids += 1;
	}
}
