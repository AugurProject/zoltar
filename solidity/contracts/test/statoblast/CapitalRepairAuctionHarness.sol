// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolRepairAuctionBindings } from '../../statoblast/libraries/bindings/SecurityPoolRepairAuctionBindings.sol';

import { CapitalLedgerHarness, CapitalLedgerTestComponents } from './CapitalLedgerHarness.sol';
import { SecurityPoolCapitalLedger } from '../../statoblast/securityPool/capital/SecurityPoolCapitalLedger.sol';
import { ISecurityPoolRepairAuctionCapital } from '../../statoblast/interfaces/ISecurityPoolRepairAuctionCapital.sol';
import { SecurityPoolBoundClones } from '../../statoblast/libraries/SecurityPoolBoundClones.sol';
import { SecurityPoolRepairAuction } from '../../statoblast/securityPool/repair/SecurityPoolRepairAuction.sol';
import { SecurityPoolUtils } from '../../statoblast/securityPool/SecurityPoolUtils.sol';

/// @dev Controlled adapter isolates the capital boundary. The actual auction's
/// tree and fills have separate engine tests.
contract CapitalRepairAuctionAdapterMock is ISecurityPoolRepairAuctionCapital {
	SecurityPoolCapitalLedger public immutable capital;
	mapping(uint256 => BidPosition) private bids;

	constructor(SecurityPoolCapitalLedger ledger) {
		capital = ledger;
	}
	function setBid(uint256 id, address bidder, uint256 lots) external {
		require(bids[id].bidder == address(0) && bidder != address(0), 'Duplicate test bid');
		bids[id] = BidPosition(bidder, lots, false);
		capital.registerRepairAuctionBidder(bidder);
	}
	function bidPosition(uint256 id) external view returns (BidPosition memory) {
		return bids[id];
	}
	function claimBid(uint256 id) external returns (BidPosition memory position) {
		require(msg.sender == address(capital), 'Test bid unavailable');
		position = bids[id];
		bids[id].claimed = true;
	}
}

contract CapitalRepairAuctionHarness is CapitalLedgerHarness {
	address public repairAuction;
	constructor(CapitalLedgerTestComponents components) CapitalLedgerHarness(components) {}
	function _coordinator() internal view override returns (address) {
		return address(this);
	}
	/// @dev Plays the fork coordinator's registry so the adapter may record bidders.
	function repairAuctions(uint248) external view returns (address) {
		return repairAuction;
	}
	function setRepairAuction(address adapter) external {
		repairAuction = adapter;
	}
	function installRepairAuction(address adapter, uint256 lots, uint256 repPerLot, uint256 commitmentPerLot) external {
		ledger.installRepairAuctionCohort(adapter, lots, repPerLot, commitmentPerLot);
	}
	function creditFees() external payable {
		collateralToken.deposit{value: msg.value}();
		owedCapitalFees += msg.value;
		ledger.creditDeferredTimedFees(msg.value);
	}
}

/// @dev Controlled fresh quote isolates lot selection from report funding economics.
contract RepairAuctionLotSizingHarness is CapitalLedgerHarness {
	uint256 public minimumCommitmentAttoEth = 1;
	uint256 public conservativePrice = 1e18;
	uint256 public lastSettlementTimestamp;
	uint256 public priceValidUntil;
	uint256 public constant acceptedExposureLimitAttoEth = type(uint256).max;
	constructor(CapitalLedgerTestComponents components) CapitalLedgerHarness(components) {
		lastSettlementTimestamp = block.timestamp;
		priceValidUntil = block.timestamp + 7 days;
	}
	function capitalLedger(uint248) external view returns (SecurityPoolCapitalLedger) {
		return ledger;
	}
	function oracleExposure(uint248) external pure returns (uint256) {
		return 0;
	}
	function setMinimum(uint256 minimum) external {
		minimumCommitmentAttoEth = minimum;
	}
	/// @notice Clones `implementation` for universe one as the fork coordinator would, with this harness as pool and authority.
	function createAuction(address implementation, uint256 closesAt, uint256 inventory, uint256 shortfall) external returns (SecurityPoolRepairAuction auction) {
		auction = SecurityPoolRepairAuction(SecurityPoolBoundClones.create(implementation, SecurityPoolRepairAuctionBindings.encode(SecurityPoolRepairAuctionBindings.Config({forkAuthority: address(this), securityPool: address(this), universeId: uint248(1), closesAt: closesAt, inventoryAttoRep: inventory, shortfallAttoEth: shortfall, capital: address(ledger), collateralToken: address(collateralToken), minimumLotAttoEth: minimumCommitmentAttoEth, securityMultiplierBps: ledger.securityMultiplierBps(), repGrid: SecurityPoolUtils.repairRepGrid(ledger.securityMultiplierBps())}))));
		auction.initialize();
	}
}
