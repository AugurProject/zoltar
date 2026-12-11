// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';
import { IERC20 } from '../../../IERC20.sol';
import { ISecurityPoolQuestionAdmissionPolicy } from '../../interfaces/ISecurityPoolQuestionAdmissionPolicy.sol';

// Named code-bound configuration schemas for this domain.
library PoolBindings {
	struct OriginConfig {
		IERC20 collateralToken;
		uint256 minimumReportCollateral;
		uint248 universeId;
		uint256 securityMultiplierBps;
		uint256 reportPriorityFeeAttoEthPerGas;
	}
	/// @dev Each fee charges `annualFeeBps` on question principal: the holding fee while the
	/// question waits for reporting, `purchaseFeePeriod` of it at each purchase and
	/// `resolutionFeePeriod` of it once when reporting starts. Each period is also the time
	/// its fee vests over. Before rounding and the purchase-fee minimum, each stream vests at the
	/// holding rate for its charged principal; overlapping streams add their rates.
	struct EconomicsConfig {
		uint256 annualFeeBps;
		uint256 minimumPurchaseFeeAttoEth;
		uint256 minimumCommitmentAttoEth;
		uint256 minimumOutcomeRate;
		uint48 purchaseFeePeriod;
		uint48 resolutionFeePeriod;
	}
	struct PoolConfig {
		OriginConfig origin;
		ISecurityPoolQuestionAdmissionPolicy admissionPolicy;
		EconomicsConfig economics;
	}

	function encodePool(PoolConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function poolEncodedLength() internal pure returns (uint256) {
		return 12 * 32;
	}

	function decodePool(bytes memory bindings) internal pure returns (PoolConfig memory) {
		require(bindings.length == poolEncodedLength(), 'Security pool configuration length invalid');
		return abi.decode(bindings, (PoolConfig));
	}

	function readPool() internal view returns (PoolConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(poolEncodedLength()), (PoolConfig));
	}

	struct ForkConfig {
		address securityPool;
		address zoltar;
		uint248 originUniverseId;
	}

	function encodeFork(ForkConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function forkEncodedLength() internal pure returns (uint256) {
		return 3 * 32;
	}

	function readFork() internal view returns (ForkConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(forkEncodedLength()), (ForkConfig));
	}

	struct ReporterConfig {
		address securityPool;
		address zoltar;
	}

	function encodeReporter(ReporterConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function reporterEncodedLength() internal pure returns (uint256) {
		return 2 * 32;
	}

	function readReporter() internal view returns (ReporterConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(reporterEncodedLength()), (ReporterConfig));
	}

	struct RepairAuctionConfig {
		address forkAuthority;
		address securityPool;
		uint248 universeId;
		uint256 closesAt;
		uint256 inventoryAttoRep;
		uint256 shortfallAttoEth;
		address capital;
		address collateralToken;
		uint256 minimumLotAttoEth;
		uint256 securityMultiplierBps;
		uint256 repGrid;
	}

	function encodeRepairAuction(RepairAuctionConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function repairAuctionEncodedLength() internal pure returns (uint256) {
		return 11 * 32;
	}

	function readRepairAuction() internal view returns (RepairAuctionConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(repairAuctionEncodedLength()), (RepairAuctionConfig));
	}
}
