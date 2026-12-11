// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolCapitalFeeStreamsBindings } from '../../libraries/bindings/SecurityPoolCapitalFeeStreamsBindings.sol';

import { CheckedCast } from '../../../CheckedCast.sol';

import { SecurityPoolCapitalModule } from './SecurityPoolCapitalModule.sol';

/// @notice Exact vesting of independently funded collateral fee budgets.
/// @dev Amounts use raw collateral token units. The authority holds the tokens. Nothing here transfers assets or visits
/// an old stream. Each kind of fee has its own schedule with an immutable reward duration: purchase fees vest over the
/// purchase-fee period and resolution fees over the resolution-fee period. Every stream of one schedule shares its
/// duration, so rates and integrals keep exact numerators over that denominator until income is released. Both
/// schedules release through the same time. Later funding never accelerates an existing stream.
contract SecurityPoolCapitalFeeStreams is SecurityPoolCapitalModule {
	uint8 public constant PURCHASE_FEES = 0;
	uint8 public constant RESOLUTION_FEES = 1;
	uint256 private constant MAX_TIMESTAMP = type(uint48).max;
	uint256 private constant MAX_OUTSTANDING = type(uint128).max;
	uint48 public releasedThrough;

	struct Expiry {
		uint48 end;
		uint256 ethRateNumerator;
		uint256 ethIntegralNumerator;
	}
	struct Schedule {
		uint48 lastExpiryId;
		uint48 releasedExpiryId;
		uint256 outstandingEth;
		uint256 lastEthIntegralNumerator;
		mapping(uint48 => Expiry) expiries;
	}
	Schedule[2] private schedules;

	/// @dev The pool validates the fee periods in the shared named binding schema.
	function capitalLedger() public view override returns (address) {
		return SecurityPoolCapitalFeeStreamsBindings.read().capitalLedger;
	}

	/// @dev The bound capital ledger initializes its fresh clone once, in the transaction
	/// that creates it. Fees accrue from creation.
	function initialize() external onlyCapitalLedger {
		require(releasedThrough == 0, 'Fee streams initialized');
		SecurityPoolCapitalFeeStreamsBindings.Config memory config = SecurityPoolCapitalFeeStreamsBindings.read();
		require(config.purchaseFeePeriod != 0 && config.resolutionFeePeriod != 0, 'Invalid fee duration');
		releasedThrough = CheckedCast.toUint48(block.timestamp);
	}

	/// @notice The period over which every stream of schedule `kind` vests.
	function rewardDuration(uint8 kind) public view returns (uint48) {
		// Keep the checked uint8 overflow diagnostic for unsupported kind 255.
		require(kind + 1 <= RESOLUTION_FEES + 1, 'Module requires a clone');
		SecurityPoolCapitalFeeStreamsBindings.Config memory config = SecurityPoolCapitalFeeStreamsBindings.read();
		return kind == PURCHASE_FEES ? config.purchaseFeePeriod : config.resolutionFeePeriod;
	}
	function outstandingEth(uint8 kind) external view returns (uint256) {
		return schedules[kind].outstandingEth;
	}

	/// @dev The caller must allocate all older income before it funds a new stream.
	/// One checkpoint per wall-clock second is sufficient, regardless of calls.
	/// Each funded amount is its stream's rate numerator over its schedule's duration.
	function addStream(uint8 kind, uint256 ethAmount) external onlyCapitalLedger {
		Schedule storage schedule = schedules[kind];
		uint48 duration = rewardDuration(kind);
		require(releasedThrough == block.timestamp, 'Checkpoint fees before funding');
		require(uint256(releasedThrough) + duration <= MAX_TIMESTAMP, 'Invalid fee duration');
		require(ethAmount != 0, 'Empty fee stream');
		schedule.outstandingEth += ethAmount;
		require(schedule.outstandingEth <= MAX_OUTSTANDING, 'Fee budget exceeds token domain');
		uint48 end = releasedThrough + duration;
		Expiry memory previous = schedule.expiries[schedule.lastExpiryId];
		if (previous.end != end) ++schedule.lastExpiryId;
		schedule.expiries[schedule.lastExpiryId] = Expiry({end: end, ethRateNumerator: previous.ethRateNumerator + ethAmount, ethIntegralNumerator: previous.ethIntegralNumerator + ethAmount * end});
		schedule.lastEthIntegralNumerator += ethAmount * releasedThrough;
	}

	/// @notice Return income both schedules earned since the previous checkpoint.
	function release(uint48 until) public onlyCapitalLedger returns (uint256 ethAmount) {
		return _releaseSchedules(until);
	}

	function _releaseSchedules(uint48 until) private returns (uint256 ethAmount) {
		require(until <= block.timestamp, 'Future fee checkpoint');
		SecurityPoolCapitalFeeStreamsBindings.Config memory config = SecurityPoolCapitalFeeStreamsBindings.read();
		ethAmount =
			_release(PURCHASE_FEES, config.purchaseFeePeriod, until) +
			_release(RESOLUTION_FEES, config.resolutionFeePeriod, until);
		releasedThrough = until;
	}

	/// @notice Checkpoint old eligibility before the authority changes it. Returns
	/// all income earned since the previous checkpoint for the authority to credit.
	function checkpoint() external onlyCapitalLedger returns (uint256 ethAmount) {
		if (block.timestamp > releasedThrough) return _releaseSchedules(CheckedCast.toUint48(block.timestamp));
	}

	/// @dev Future quote times are permitted. They do not release any assets.
	function preview(uint48 until) external view returns (uint256 ethAmount) {
		SecurityPoolCapitalFeeStreamsBindings.Config memory config = SecurityPoolCapitalFeeStreamsBindings.read();
		(uint256 purchase, ) = _preview(PURCHASE_FEES, config.purchaseFeePeriod, until);
		(uint256 resolution, ) = _preview(RESOLUTION_FEES, config.resolutionFeePeriod, until);
		return purchase + resolution;
	}

	/// @dev Both schedules share one configuration read; each keeps its own duration.
	function _release(uint8 kind, uint48 duration, uint48 until) private returns (uint256 ethAmount) {
		Schedule storage schedule = schedules[kind];
		uint48 expiredId;
		(ethAmount, expiredId) = _preview(kind, duration, until);
		schedule.lastEthIntegralNumerator += ethAmount * duration;
		schedule.outstandingEth -= ethAmount;
		schedule.releasedExpiryId = expiredId;
	}

	function _preview(uint8 kind, uint48 duration, uint48 until) private view returns (uint256 ethAmount, uint48 expiredId) {
		Schedule storage schedule = schedules[kind];
		require(until >= releasedThrough, 'Fee time moved backwards');
		expiredId = _expired(schedule, until);
		return ((_integral(schedule, until, expiredId) - schedule.lastEthIntegralNumerator) / duration, expiredId);
	}

	/// @dev The immutable horizon orders every funded expiry of a schedule. Funding appends or
	/// merges one cumulative checkpoint; it never writes a path or migrates history.
	/// Strictly increasing nonzero uint48 ends allow at most 2^48-1 checkpoints,
	/// so binary search makes at most 48 probes. Its lower bound skips all settled
	/// history; only the fixed horizon's still-unreleased checkpoints are searched.
	/// The uint128 outstanding domain and minimum one-second duration bound
	/// lifetime funded budgets below 2^176 and timestamp-weighted integral
	/// numerators below 2^224: at most one outstanding uint128 budget can be reused
	/// per second. The common duration denominator needs no extra scaling bits.
	function _integral(Schedule storage schedule, uint48 timestamp, uint48 expiredId) private view returns (uint256) {
		Expiry storage expired = schedule.expiries[expiredId];
		return
			(schedule.expiries[schedule.lastExpiryId].ethRateNumerator - expired.ethRateNumerator) * timestamp +
			expired.ethIntegralNumerator;
	}

	function _expired(Schedule storage schedule, uint48 timestamp) private view returns (uint48) {
		uint48 high = schedule.lastExpiryId;
		if (high == 0 || schedule.expiries[high].end <= timestamp) return high;
		uint48 low = schedule.releasedExpiryId + 1;
		if (schedule.expiries[low].end > timestamp) return schedule.releasedExpiryId;
		while (low < high) {
			uint48 middle = low + (high - low + 1) / 2;
			if (schedule.expiries[middle].end <= timestamp) low = middle;
			else high = middle - 1;
		}
		return low;
	}
}
