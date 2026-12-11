// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { Collateral } from '../../../Collateral.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { ICapitalFeeStreams } from '../../interfaces/ICapitalAccounting.sol';
import { SecurityPoolCommitmentIndex } from '../commitments/SecurityPoolCommitmentIndex.sol';
import { ISecurityPoolRepairAuctionCapital } from '../../interfaces/ISecurityPoolRepairAuctionCapital.sol';
import { SecurityPoolBoundClones } from '../../libraries/SecurityPoolBoundClones.sol';
import { IERC20 } from '../../../IERC20.sol';
import { Zoltar } from '../../../Zoltar.sol';
import { Math } from '../../openOracle/openzeppelin/contracts/utils/math/Math.sol';

/// @dev The ledger getters the static previews (`previewCollateral` and
/// `previewRepairAuctionPositions`) read, since they run in the delegate's own empty context.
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
			uint256 commitmentPerLot,
			uint256 unallocatedFeesAttoEth,
			uint256 feesPerLot,
			uint256 feesPerLotRemainder
		);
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
/// Under delegatecall the delegates read their bindings from the clone's code; only the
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
	event EarningsClaimed(address indexed owner, uint256 ethAmount);
	event CommitmentAuthorized(address indexed owner, uint96 indexed positionId, uint256 rep, uint256 commitment, uint256 targetHealthFactorBps);
	event CapitalPriceAccepted(uint256 price, uint48 validUntil);
	event CommitmentCured(uint96 indexed positionId, uint256 removedCommitment);
	event CommitmentTakenOver(uint96 indexed sourceId, uint96 indexed receiverId, uint256 commitment, uint256 takeoverRewardAttoRep);
	SecurityPoolCommitmentIndex public commitmentIndex;
	/// @dev Purchase fees and resolution fees vest over their own periods, in two schedules of one module.
	ICapitalFeeStreams public feeStreams;
	uint256 public acceptedPrice;
	uint256 public conservativePrice;
	uint256 public liquidationPrice;
	uint256 public acceptedPriceEpoch;
	uint48 public priceValidUntil;
	uint256 public demandAttoEth;
	uint256 public pendingBurnCash;
	uint256 public totalFreeAttoRep;
	uint256 public retirementCashAttoRep;
	bool public frozen;
	bool public importing;
	bool internal entered;
	bool internal checkpointing;

	struct Owner {
		uint256 freeAttoRep;
		uint256 feesAttoEth;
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

	/// @dev A ledger clone binds, as ABI words in this order: its universe, that universe's REP, the
	/// security pool, Zoltar, the security multiplier, the minimum commitment, the lifecycle and repair
	/// auction delegates, the pool's settlement and its fork coordinator. `SecurityPool._createCapital`
	/// encodes them. They are read from the clone's code, so the delegates read them directly too.
	uint256 internal constant CAPITAL_BINDING_WORDS = 10;
	uint256 internal constant UNIVERSE_ID_BINDING_INDEX = 0;
	uint256 internal constant REP_TOKEN_BINDING_INDEX = 1;
	uint256 internal constant SECURITY_POOL_BINDING_INDEX = 2;
	uint256 internal constant ZOLTAR_BINDING_INDEX = 3;
	uint256 internal constant SECURITY_MULTIPLIER_BPS_BINDING_INDEX = 4;
	uint256 internal constant MINIMUM_COMMITMENT_ATTO_ETH_BINDING_INDEX = 5;
	uint256 internal constant SETTLEMENT_BINDING_INDEX = 8;
	uint256 internal constant FORK_AUTHORITY_BINDING_INDEX = 9;
	function universeId() public view returns (uint248) {
		return uint248(SecurityPoolBoundClones.word(UNIVERSE_ID_BINDING_INDEX, CAPITAL_BINDING_WORDS));
	}
	function repToken() public view returns (IERC20) {
		return IERC20(SecurityPoolBoundClones.boundAddress(REP_TOKEN_BINDING_INDEX, CAPITAL_BINDING_WORDS));
	}
	/// @notice The security pool that created this ledger and authorizes its accounting.
	function securityPool() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress(SECURITY_POOL_BINDING_INDEX, CAPITAL_BINDING_WORDS);
	}
	function zoltar() public view returns (Zoltar) {
		return Zoltar(SecurityPoolBoundClones.boundAddress(ZOLTAR_BINDING_INDEX, CAPITAL_BINDING_WORDS));
	}
	function securityMultiplierBps() public view returns (uint256) {
		return SecurityPoolBoundClones.word(SECURITY_MULTIPLIER_BPS_BINDING_INDEX, CAPITAL_BINDING_WORDS);
	}
	function minimumCommitmentAttoEth() public view returns (uint256) {
		return SecurityPoolBoundClones.word(MINIMUM_COMMITMENT_ATTO_ETH_BINDING_INDEX, CAPITAL_BINDING_WORDS);
	}
	function settlement() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress(SETTLEMENT_BINDING_INDEX, CAPITAL_BINDING_WORDS);
	}
	function forkAuthority() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress(FORK_AUTHORITY_BINDING_INDEX, CAPITAL_BINDING_WORDS);
	}
	function _requireOpen() internal view {
		require(!importing && zoltar().getForkTime(universeId()) == 0, 'Capital universe inactive');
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

	uint256 internal constant REPAIR_AUCTION_FEES_PER_LOT_SCALE = 1e18;
	struct RepairAuctionCohort {
		ISecurityPoolRepairAuctionCapital adapter;
		uint96 positionId;
		uint256 remainingLots;
		uint256 repPerLot;
		uint256 commitmentPerLot;
		/// @dev Cohort fees claimed from the index but not yet paid to a claimed bid.
		/// After the last claim it holds only rounding dust, which stays in the
		/// ledger owned by no account.
		uint256 unallocatedFeesAttoEth;
		/// @dev Cumulative fees per lot since installation, scaled by
		/// `REPAIR_AUCTION_FEES_PER_LOT_SCALE`. Every winning lot is in the cohort
		/// from installation until its bid is claimed, so a bid is owed exactly
		/// `filledLots * feesPerLot / scale`, floored, whatever order bids are claimed in.
		uint256 feesPerLot;
		/// @dev The scaled division remainder carried into the next accrual.
		uint256 feesPerLotRemainder;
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
	}
	RepairAuctionCohort public repairAuctionCohort;

	function _settleOwner(address owner) internal {
		require(owner != address(repairAuctionCohort.adapter), 'Claim an individual repair auction bid');
		Owner storage account = owners[owner].account;
		uint96 id = account.positionId;
		if (id == 0) return;
		(uint256 rep, uint256 ethFees, uint256 commitment) = commitmentIndex.claim(id);
		account.freeAttoRep += rep;
		totalFreeAttoRep += rep;
		retirementCashAttoRep -= rep;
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
		// Earned timed and resolution fees stay in settlement until a payout needs them.
		ISecurityPool pool = ISecurityPool(securityPool());
		pool.settlement().withdrawCapitalFees(universeId());
		Collateral.send(pool.collateralToken(), recipient, amount);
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
