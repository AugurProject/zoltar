// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @notice The security pool auction controller authenticates one immutable bid
/// owner and its exact winning lots. Winning lots belong to the bidder's own
/// capital account once the capital ledger claims the bid.
interface ISecurityPoolRepairAuctionCapital {
	/// @dev `claimed` is whether the capital ledger already claimed the bid.
	struct BidPosition {
		address bidder;
		uint256 filledLots;
		bool claimed;
	}

	function bidPosition(uint256 bidId) external view returns (BidPosition memory);
	/// @dev Returns the position as it was before this call, so `claimed` reports a repeat.
	function claimBid(uint256 bidId) external returns (BidPosition memory);
}
