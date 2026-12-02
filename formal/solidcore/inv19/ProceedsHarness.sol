// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { Constants } from '../../../solidity/contracts/Constants.sol';
import { WETH9 } from '../../../solidity/contracts/statoblast/WETH9.sol';
import {
	SecurityPoolRepairAuction,
	SecurityPoolUniformPriceRepairAuction
} from '../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol';

/// @dev Test-only fork authority and quote dependencies. Both auctions and both tokens use production code.
contract ProceedsHarness {
	WETH9 public immutable collateralToken = new WETH9();
	WETH9 private immutable rep = new WETH9();
	uint256 public constant securityMultiplierBps = 10_000;
	uint256 public constant conservativePrice = 1e18;
	uint256 public constant acceptedExposureLimitAttoEth = type(uint256).max;
	uint256 public constant acceptedRepExposureLimitAttoRep = type(uint256).max;
	uint256 public minimumCommitmentAttoEth;
	uint256 public lastSettlementTimestamp;
	uint256 public priceValidUntil;
	SecurityPoolRepairAuction private auction;

	function capitalLedger(uint248) external view returns (address) {
		return address(this);
	}
	function zoltar() external view returns (address) {
		return address(this);
	}
	function priceFeed(uint248) external view returns (address) {
		return address(this);
	}
	function getRepToken(uint248) external view returns (address) {
		return address(rep);
	}
	function getForkTime(uint248) external pure returns (uint256) {
		return 0;
	}
	function oracleExposure(uint248) external pure returns (uint256) {
		return 0;
	}
	function registerRepairAuctionBidder(address) external view {
		require(msg.sender == address(auction), 'Wrong adapter');
	}

	function prepare(uint256 shortfall, uint256 minimum, bool opened, uint256 bidLots) external payable {
		minimumCommitmentAttoEth = minimum;
		lastSettlementTimestamp = block.timestamp;
		priceValidUntil = block.timestamp + 3 days;
		auction = new SecurityPoolRepairAuction(
			address(this),
			address(this),
			1,
			block.timestamp + 2 days,
			1_000,
			shortfall
		);
		rep.deposit{ value: 1_000 }();
		require(rep.transfer(address(auction), 1_000), 'REP funding failed');
		collateralToken.deposit{ value: msg.value - 1_000 }();
		require(collateralToken.transfer(address(auction), 7), 'Adapter funding failed');
		if (opened) auction.open();
		if (bidLots != 0) {
			require(collateralToken.approve(address(auction), type(uint256).max), 'Bid approval failed');
			auction.submitBid(bidLots, auction.minimumCollateralAttoRepPerLot());
		}
	}

	function checkClose(bool eligible, uint256 expectedFill, uint256 expectedFork, uint256 expectedBurn) external {
		if (eligible) lastSettlementTimestamp = auction.closesAt() - 1;
		SecurityPoolUniformPriceRepairAuction engine = auction.engine();
		uint256 engineBefore = collateralToken.balanceOf(address(engine));
		uint256 adapterBefore = collateralToken.balanceOf(address(auction));
		uint256 forkBefore = collateralToken.balanceOf(address(this));
		uint256 burnBefore = collateralToken.balanceOf(Constants.BURN_ADDRESS);

		SecurityPoolUniformPriceRepairAuction.Clearing memory result = auction.finalize();
		(, uint256 filled, uint256 gross, , ) = engine.clearing();
		require(engine.finalized() && filled == expectedFill && result.filledLots == filled, 'Unexpected fill');
		require(gross == filled * auction.lotAttoEth(), 'Engine gross differs from filled lots');
		require(engineBefore - collateralToken.balanceOf(address(engine)) == gross, 'Wrong engine debit');
		require(collateralToken.balanceOf(address(this)) - forkBefore == expectedFork, 'Wrong fork credit');
		require(collateralToken.balanceOf(Constants.BURN_ADDRESS) - burnBefore == expectedBurn, 'Wrong burn credit');
		require(collateralToken.balanceOf(address(auction)) == adapterBefore, 'Wrong adapter balance');
		require(result.raisedAttoEth == expectedFork && gross == expectedFork + expectedBurn, 'Wrong reconciliation');
	}
}
