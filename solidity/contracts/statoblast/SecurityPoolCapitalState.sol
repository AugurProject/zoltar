// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { SecurityPoolUtils } from './SecurityPoolUtils.sol';
import { Collateral } from '../Collateral.sol';
import { ICollateralConfig } from './interfaces/ICollateralConfig.sol';
import { ICapitalFeeStreams } from './interfaces/ICapitalAccounting.sol';
import { SecurityPoolCommitmentIndex } from './SecurityPoolCommitmentIndex.sol';
import { ISecurityPoolRepairAuctionCapital } from './interfaces/ISecurityPoolRepairAuctionCapital.sol';
import { SecurityPoolBoundClones } from './SecurityPoolBoundClones.sol';
import { IERC20 } from '../IERC20.sol';
import { Zoltar } from '../Zoltar.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';

/// @dev The fork coordinator's registry of each universe's repair auction.
interface ICapitalRepairAuctions {
	function repairAuctions(uint248 universeId) external view returns (address);
}

/// @dev The ledger getters its delegates read through the ledger: its immutable
/// configuration during a delegatecall, and every input of the static previews,
/// which run in the delegate's own empty context.
interface ICapitalHost {
	function securityPool() external view returns (address);
	function securityMultiplierBps() external view returns (uint256);
	function minimumCommitmentAttoEth() external view returns (uint256);
	function ownerAccount(address owner) external view returns (SecurityPoolCapitalState.Owner memory);
	function commitmentIndex() external view returns (SecurityPoolCommitmentIndex);
	function repairAuctionCohort()
		external
		view
		returns (
			ISecurityPoolRepairAuctionCapital adapter,
			uint96 positionId,
			uint256 remainingLots,
			uint256 repPerLot,
			uint256 commitmentPerLot
		);
	function repairAuctionBidClaimed(uint256 bidId) external view returns (bool);
	function forkAuthority() external view returns (address);
	function importing() external view returns (bool);
	function exported(address owner) external view returns (bool);
	function isPriceValid() external view returns (bool);
	function ownerConservativePrice(address owner) external view returns (uint256);
	function demandAttoEth() external view returns (uint256);
	function conservativePrice() external view returns (uint256);
	function zoltar() external view returns (Zoltar);
	function universeId() external view returns (uint248);
}

/// @dev Exact shared storage for the custody ledger and its delegates.
/// The delegates read immutable configuration through `ICapitalHost`; only the
/// ledger holds assets or authorizes calls. Keep all mutable ledger state here.
abstract contract SecurityPoolCapitalState {
	struct TakeoverBounds {
		uint256 maximumOwnerPrincipal;
		uint256 maximumOwnerCommitment;
		uint256 expectedTargetHealthFactorBps;
		uint256 expectedAcceptedPriceEpoch;
		uint96 expectedSourceBatch;
	}

	// The ledger and its lifecycle delegate share these events: the delegate
	// emits them in the ledger's context, and the ledger's ABI carries them.
	event HealthTargetSet(address indexed owner, uint256 targetHealthFactorBps);
	event PrincipalWithdrawn(address indexed owner, address indexed recipient, uint256 amountAttoRep);
	event EarningsClaimed(address indexed owner, uint256 ethAmount, uint256 repAmount);
	event CommitmentAuthorized(address indexed owner, uint96 indexed positionId, uint256 rep, uint256 commitment, uint256 targetHealthFactorBps);
	event CapitalPriceAccepted(uint256 price, uint48 validUntil);
	event CommitmentCured(uint96 indexed positionId, uint256 removedCommitment);
	event CommitmentTakenOver(uint96 indexed sourceId, uint96 indexed receiverId, uint256 commitment, uint256 takeoverRewardAttoRep);
	SecurityPoolCommitmentIndex public commitmentIndex;
	/// @dev Purchase fees and resolution fees vest over their own periods.
	ICapitalFeeStreams public feeStreams;
	ICapitalFeeStreams public resolutionFeeStreams;
	address public services;
	address public forkAuthority;
	uint256 public acceptedPrice;
	uint256 public conservativePrice;
	uint256 public liquidationPrice;
	uint256 public acceptedPriceEpoch;
	uint48 public priceValidUntil;
	uint256 public demandAttoEth;
	uint256 public pendingServiceCash;
	uint256 public pendingBurnCash;
	uint256 public totalFreeAttoRep;
	uint256 public retirementCashAttoRep;
	uint256 public frozenBackingAttoRep;
	uint256 public frozenCommitmentAttoEth;
	bool public frozen;
	bool public importing;
	bool public migrationPrepared;
	bool internal entered;
	bool internal checkpointing;

	struct Owner {
		uint256 freeAttoRep;
		uint256 feesAttoEth;
		uint256 feesAttoRep;
		uint256 targetHealthFactorBps;
		uint96 positionId;
	}
	struct ChoicePosition {
		uint256 rep;
		uint256 commitment;
		uint96 batch;
		uint256 remainingCommitment;
		uint64 retirementOrder;
	}
	struct FundingPrice {
		uint256 floor;
		uint256 epoch;
	}
	/// @dev `unclaimedRepairAuctionBids` counts the owner's repair auction bids
	/// not yet claimed; an owner cannot export a fork choice while any remain.
	/// It shares `exported`'s slot.
	struct OwnerState {
		Owner account;
		FundingPrice fundingPrice;
		bool exported;
		uint64 unclaimedRepairAuctionBids;
	}
	mapping(address => OwnerState) internal owners;

	function exported(address owner) public view returns (bool) {
		return owners[owner].exported;
	}

	/// @dev Read from the ledger clone's appended bindings, also under delegatecall.
	function universeId() public view returns (uint248 universe) {
		(universe, ) = SecurityPoolBoundClones.universeBindings();
	}
	function repToken() public view returns (IERC20) {
		(, address token) = SecurityPoolBoundClones.universeBindings();
		return IERC20(token);
	}
	/// @dev Only an accepted positive price sets a nonzero validity end.
	function isPriceValid() public view returns (bool) {
		return block.timestamp < priceValidUntil;
	}
	/// @notice A funded growth proof keeps its collateral floor until a newer
	/// canonical report covers the enlarged security pool. No owner scan is needed.
	function ownerConservativePrice(address owner) public view returns (uint256) {
		return
			owners[owner].fundingPrice.epoch == acceptedPriceEpoch
				? Math.max(conservativePrice, owners[owner].fundingPrice.floor)
				: conservativePrice;
	}

	struct RepairAuctionCohort {
		ISecurityPoolRepairAuctionCapital adapter;
		uint96 positionId;
		uint256 remainingLots;
		uint256 repPerLot;
		uint256 commitmentPerLot;
	}
	/// @dev Liquidation and earnings describe an unclaimed winning bid's share of
	/// the cohort. A claimed bid's lots belong to its bidder's account.
	struct RepairAuctionPosition {
		address bidder;
		uint256 principal;
		uint256 commitment;
		uint48 liquidationStarted;
		bool claimed;
		uint256 earnedAttoEth;
		uint256 earnedAttoRep;
	}
	RepairAuctionCohort public repairAuctionCohort;
	mapping(uint256 => bool) public repairAuctionBidClaimed;

	function _settleOwner(address owner) internal {
		require(owner != address(repairAuctionCohort.adapter), 'Materialize an individual repair auction bidder');
		Owner storage account = owners[owner].account;
		uint96 id = account.positionId;
		if (id == 0) return;
		(uint256 rep, uint256 ethFees, uint256 repFees, uint256 commitment) = commitmentIndex.claim(id);
		account.freeAttoRep += rep;
		totalFreeAttoRep += rep;
		retirementCashAttoRep -= rep;
		account.feesAttoRep += repFees;
		account.feesAttoEth += ethFees;
		if (commitment == 0) account.positionId = 0;
	}
	address internal reportOwner;

	/// @dev Only the ledger's authenticated self-call inherits the report sponsor.
	/// Reentrant external calls keep their actual caller identity.
	function _capitalOwner() internal view returns (address) {
		return msg.sender == address(this) && reportOwner != address(0) ? reportOwner : msg.sender;
	}
	function _target(Owner storage owner) internal view returns (uint256) {
		return owner.targetHealthFactorBps == 0 ? SecurityPoolUtils.BPS_DENOMINATOR : owner.targetHealthFactorBps;
	}
	function _sendCollateral(address recipient, uint256 amount) internal {
		if (amount == 0) return;
		if (pendingServiceCash != 0) {
			pendingServiceCash = 0;
			ICapitalServiceCash(services).withdrawCapitalCash();
		}
		Collateral.send(ICollateralConfig(ICapitalHost(address(this)).securityPool()).collateralToken(), recipient, amount);
	}
}

/// @dev A ledger delegate: callable only through the ledger's delegatecall.
abstract contract SecurityPoolCapitalDelegate is SecurityPoolCapitalState {
	address public immutable implementation = address(this);
	modifier onlyDelegateCall() {
		require(address(this) != implementation, 'Only capital delegatecall');
		_;
	}
}

interface ICapitalServiceCash {
	function withdrawCapitalCash() external;
}
