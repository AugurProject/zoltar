// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolCommitmentIndexBindings } from '../../statoblast/libraries/bindings/SecurityPoolCommitmentIndexBindings.sol';
import { SecurityPoolCapitalFeeStreamsBindings } from '../../statoblast/libraries/bindings/SecurityPoolCapitalFeeStreamsBindings.sol';
import { SecurityPoolCapitalBindings } from '../../statoblast/libraries/bindings/SecurityPoolCapitalBindings.sol';

import { SecurityPoolCapitalLedger } from '../../statoblast/securityPool/capital/SecurityPoolCapitalLedger.sol';
import { SecurityPoolCapitalState } from '../../statoblast/securityPool/capital/SecurityPoolCapitalState.sol';
import { SecurityPoolBoundClones } from '../../statoblast/libraries/SecurityPoolBoundClones.sol';
import { ICapitalFeeStreams } from '../../statoblast/interfaces/ICapitalAccounting.sol';
import { SecurityPoolCommitmentIndex } from '../../statoblast/securityPool/commitments/SecurityPoolCommitmentIndex.sol';
import { WETH9 } from '../../statoblast/WETH9.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { Zoltar } from '../../Zoltar.sol';

contract CapitalLedgerZoltarMock {
	ReputationToken public immutable token;
	uint256 public forkTime;
	constructor() {
		token = new ReputationToken(address(this));
		token.initialize(1, 11_000_000e18, 1);
	}
	function getRepToken(uint248) external view returns (ReputationToken) {
		return token;
	}
	function getForkTime(uint248) external view returns (uint256) {
		return forkTime;
	}
	function mint(address owner, uint256 amount) external {
		token.mint(owner, amount);
	}
	function burnRep(uint248, uint256 amount) external {
		token.burn(msg.sender, amount);
	}
	function setFork(uint256 timestamp) external {
		forkTime = timestamp;
	}
}

/// @dev Clones the shared capital module implementations the way a security pool does.
contract CapitalLedgerTestComponents {
	address public immutable capitalImplementation;
	address public immutable lifecycleDelegate;
	address public immutable repairAuctionDelegate;
	address public immutable commitmentIndexImplementation;
	address public immutable feeStreamsImplementation;
	constructor(address capital, address lifecycle, address repairAuction, address commitments, address fees) {
		capitalImplementation = capital;
		lifecycleDelegate = lifecycle;
		repairAuctionDelegate = repairAuction;
		commitmentIndexImplementation = commitments;
		feeStreamsImplementation = fees;
	}
	/// @dev `pool` must initialize the returned ledger, as `SecurityPool` does in the same transaction.
	/// @dev `pool` also plays the pool's services; `forkAuthority` is the ledger's fork coordinator.
	function createCapital(address pool, Zoltar zoltar, uint248 universeId, uint256 multiplier, uint256 minimumCommitment, address forkAuthority) external returns (SecurityPoolCapitalLedger) {
		address rep = address(zoltar.getRepToken(universeId));
		return
			SecurityPoolCapitalLedger(SecurityPoolBoundClones.create(capitalImplementation, SecurityPoolCapitalBindings.encode(SecurityPoolCapitalBindings.Config({universeId: universeId, repToken: address(rep), securityPool: address(pool), zoltar: address(zoltar), securityMultiplierBps: multiplier, minimumCommitmentAttoEth: minimumCommitment, lifecycleDelegate: address(lifecycleDelegate), repairAuctionDelegate: address(repairAuctionDelegate), settlement: address(pool), forkAuthority: address(forkAuthority)}))));
	}
	function createIndex(address authority) external returns (SecurityPoolCommitmentIndex) {
		return
			SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create(commitmentIndexImplementation, SecurityPoolCommitmentIndexBindings.encode(SecurityPoolCommitmentIndexBindings.Config({capitalLedger: address(authority)}))));
	}
	/// @dev Purchase fees vest over one day and resolution fees over three.
	function createStreams(address authority) external returns (ICapitalFeeStreams) {
		return
			ICapitalFeeStreams(SecurityPoolBoundClones.create(feeStreamsImplementation, SecurityPoolCapitalFeeStreamsBindings.encode(SecurityPoolCapitalFeeStreamsBindings.Config({capitalLedger: address(authority), purchaseFeePeriod: uint48(1 days), resolutionFeePeriod: uint48(3 days)}))));
	}
}

contract CapitalLedgerHarness {
	WETH9 public collateralToken;
	uint256 public targetPriceErrorForDispute;
	uint256 public acceptedEpoch;
	SecurityPoolCapitalLedger public immutable ledger;
	CapitalLedgerZoltarMock public immutable zoltar;
	ReputationToken public immutable token;
	/// @dev Resolution and timed fees a real settlement would hold, owed to the ledger.
	uint256 internal owedCapitalFees;
	uint256 public frozenBackingAttoRep;
	uint256 public frozenCommitmentAttoEth;
	constructor(CapitalLedgerTestComponents components) {
		collateralToken = new WETH9();
		zoltar = new CapitalLedgerZoltarMock();
		token = zoltar.token();
		ledger = components.createCapital(address(this), Zoltar(address(zoltar)), 1, 10_500, 1e15, _coordinator());
		ledger.initialize(components.createIndex(address(ledger)), components.createStreams(address(ledger)));
	}
	/// @dev The ledger's fork authority; none unless a harness plays the fork coordinator.
	function _coordinator() internal view virtual returns (address) {
		return address(0);
	}
	/// @dev Plays the security pool's settlement, which keeps fees owed to the ledger.
	function settlement() external view returns (address) {
		return address(this);
	}
	function withdrawCapitalFees(uint248) external {
		uint256 amount = owedCapitalFees;
		if (amount == 0) return;
		require(msg.sender == address(ledger), 'Only universe capital ledger');
		owedCapitalFees = 0;
		require(collateralToken.transfer(msg.sender, amount), 'Capital fee transfer failed');
	}
	function mint(address owner, uint256 amount) external {
		zoltar.mint(owner, amount);
	}
	function checkpointCapitalFees(uint248, uint48) external {}
	/// @dev Plays services, which models no settlement fee book.
	function activateFees(uint248) external {}
	function priceFeed(uint248) external view returns (address) {
		return address(this);
	}
	function validateExposure() external pure {}
	function acceptedRepExposureLimitAttoRep() external pure returns (uint256) {
		return type(uint256).max;
	}
	function setPriceError(uint256 priceError) external {
		targetPriceErrorForDispute = priceError;
	}
	function forkController() external pure returns (address) {
		return address(0);
	}
	function setPrice(uint256 price, uint48 until) external {
		_acceptPrice(price, until);
	}
	function checkpointAndSetPrices(uint256 first, uint256 second, uint48 until) external {
		ledger.checkpoint();
		_acceptPrice(first, until);
		_acceptPrice(second, until);
	}
	/// @dev Applies the canonical feed's acceptance guarantees, which the ledger relies on.
	function _acceptPrice(uint256 price, uint48 until) private {
		++acceptedEpoch;
		require(zoltar.forkTime() == 0, 'Fork price already frozen');
		require(price > 0 && until > block.timestamp, 'Invalid capital price');
		ledger.acceptPrice(price, until, acceptedEpoch, targetPriceErrorForDispute);
		require(ledger.liquidationPrice() != 0, 'Liquidation price rounds to zero');
	}
	function setDemand(uint256 demand) external {
		ledger.setDemand(demand);
	}
	function fundFees() external payable {
		collateralToken.deposit{value: msg.value}();
		require(collateralToken.transfer(address(ledger), msg.value), 'Purchase fee transfer failed');
		ledger.fundVestedFees(msg.value);
	}
	function fundResolutionFees() external payable {
		collateralToken.deposit{value: msg.value}();
		owedCapitalFees += msg.value;
		ledger.fundDeferredResolutionFees(msg.value);
	}
	/// @dev Plays the fork coordinator, which keeps the frozen backing and migrates it once.
	function setFork(uint256 timestamp) external {
		zoltar.setFork(timestamp);
		(frozenBackingAttoRep, frozenCommitmentAttoEth) = ledger.freeze();
	}
	function beginImport() external {
		ledger.beginForkImport();
	}
	function exportChoice(address owner) external {
		ledger.exportChoice(owner);
	}
	/// @dev Like the ledger, this releases on every call; only the real coordinator's
	/// `migrationPrepared` flag makes the release single-use.
	function releaseForkBacking() external {
		ledger.releaseForkBacking(frozenBackingAttoRep);
	}
	function importChoice(address owner, SecurityPoolCapitalLedger.ChoicePosition calldata position, uint256 target) external {
		ledger.importChoice(owner, position, target);
	}
	function finishImport(uint256 demand) external {
		ledger.finishForkImport(demand);
	}
	/// @dev Populate the production import path, including custody.
	/// Profiles exercise clustered keys and alternating healthy/unhealthy owners.
	function importChoices(uint256 start, uint256 count, bool alternating) external {
		uint256 principal;
		for (uint256 i = start; i < start + count; i++) {
			uint256 baseRep = 42 ether;
			if (alternating) baseRep = i % 2 == 0 ? 21 ether : 84 ether;
			uint256 rep = baseRep + i * 1e12;
			uint96 batch = uint96(i % 3);
			ledger.importChoice(address(uint160(0x1000 + i)), SecurityPoolCapitalState.ChoicePosition(rep, 20 ether, batch, batch == 0 ? 0 : 10 ether, uint64(i + 1)), 10_000);
			principal += rep;
		}
		zoltar.mint(address(ledger), principal);
	}
	receive() external payable {}
}
