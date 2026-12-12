// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Constants } from '../../../../solidity/contracts/Constants.sol';
import { WETH9 } from '../../../../solidity/contracts/statoblast/WETH9.sol';
import { SecurityPoolBoundClones } from '../../../../solidity/contracts/statoblast/SecurityPoolBoundClones.sol';
import { SecurityPoolRepairAuction } from '../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol';

/// @dev Test-only fork authority, security pool, capital ledger and price feed around a real
/// clone of main's repair auction. The auction, the clone factory and the token are production code.
contract ProceedsHarness {
	WETH9 public immutable collateralToken = new WETH9();
	SecurityPoolRepairAuction private immutable implementation = new SecurityPoolRepairAuction();
	uint256 public constant securityMultiplierBps = 10_000;
	uint256 public constant conservativePrice = 1e18;
	uint256 public constant acceptedExposureLimitAttoEth = type(uint256).max;
	uint256 public constant acceptedRepExposureLimitAttoRep = type(uint256).max;
	uint256 public minimumCommitmentAttoEth;
	uint256 public lastSettlementTimestamp;
	uint256 public priceValidUntil;
	SecurityPoolRepairAuction public auction;

	function capitalLedger(uint248) external view returns (address) {
		return address(this);
	}
	function priceFeed(uint248) external view returns (address) {
		return address(this);
	}
	function oracleExposure(uint248) external pure returns (uint256) {
		return 0;
	}
	function registerRepairAuctionBidder(address) external view {
		require(msg.sender == address(auction), 'Wrong auction');
	}

	function prepare(uint256 shortfall, uint256 minimum, bool opened, uint256 bidLots) external payable {
		minimumCommitmentAttoEth = minimum;
		lastSettlementTimestamp = block.timestamp;
		priceValidUntil = block.timestamp + 3 days;
		// Binding words: fork authority, security pool, universe, close, REP inventory, shortfall.
		bytes memory bindings = abi.encode(address(this), address(this), uint256(1), block.timestamp + 2 days, uint256(1_000), shortfall);
		auction = SecurityPoolRepairAuction(SecurityPoolBoundClones.create(address(implementation), bindings));
		auction.initialize();
		collateralToken.deposit{ value: msg.value }();
		if (opened) auction.open();
		if (bidLots != 0) {
			require(collateralToken.approve(address(auction), type(uint256).max), 'Bid approval failed');
			auction.submitBid(bidLots, auction.minimumCollateralAttoRepPerLot());
		}
	}

	function checkClose(bool eligible, uint256 expectedFill, uint256 expectedFork, uint256 expectedBurn) external {
		if (eligible) lastSettlementTimestamp = auction.closesAt() - 1;
		uint256 auctionBefore = collateralToken.balanceOf(address(auction));
		uint256 forkBefore = collateralToken.balanceOf(address(this));
		uint256 burnBefore = collateralToken.balanceOf(Constants.BURN_ADDRESS);

		SecurityPoolRepairAuction.Clearing memory result = auction.finalize();
		(, uint256 filled, uint256 gross, , ) = auction.clearing();
		require(auction.finalized() && filled == expectedFill && result.filledLots == filled, 'Unexpected fill');
		require(gross == filled * auction.lotAttoEth(), 'Gross differs from filled lots');
		require(collateralToken.balanceOf(address(this)) - forkBefore == expectedFork, 'Wrong fork credit');
		require(collateralToken.balanceOf(Constants.BURN_ADDRESS) - burnBefore == expectedBurn, 'Wrong burn credit');
		require(auctionBefore - collateralToken.balanceOf(address(auction)) == gross, 'Wrong auction debit');
		require(result.raisedAttoEth == expectedFork && gross == expectedFork + expectedBurn, 'Wrong reconciliation');
	}
}
