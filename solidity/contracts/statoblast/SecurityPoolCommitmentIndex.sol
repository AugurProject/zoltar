// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { CheckedCast } from '../CheckedCast.sol';

import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { SecurityPoolCommitmentTree } from './SecurityPoolCommitmentTree.sol';
import { SecurityPoolBoundClones } from './SecurityPoolBoundClones.sol';
import { SecurityPoolUtils } from './SecurityPoolUtils.sol';

/// @dev Commitment that `rep` backs at price `divisor`, or equivalently the
/// highest price at which it backs commitment `divisor`. Both divisions round
/// down; preserve the intermediate rounding when changing the expression.
function repBackedAmount(uint256 rep, uint256 multiplier, uint256 divisor) pure returns (uint256) {
	return
		Math.mulDiv(Math.mulDiv(rep, SecurityPoolUtils.BPS_DENOMINATOR, multiplier), SecurityPoolUtils.PRICE_PRECISION, divisor);
}

/// @dev Zero commitment returns the uint256 maximum sentinel.
function maximumHealthyPriceOf(uint256 rep, uint256 commitment, uint256 multiplier) pure returns (uint256) {
	if (commitment == 0) return type(uint256).max;
	return repBackedAmount(rep, multiplier, commitment);
}

/// @notice Security pool-owned collateral, commitment, fee and retirement accounting.
/// @dev The controller settles time and prices before mutations and owns token
/// custody. Keys are exact uint256 health thresholds followed by unique uint96
/// position IDs. Balanced paths depend on live positions, never price-key entropy.
/// Batch zero holds active positions. The current retirement cohort is closed to
/// new requests, which enter the next cohort. A reservation tracks the reduction
/// requested when a position retires to its remaining commitment target.
contract SecurityPoolCommitmentIndex is SecurityPoolCommitmentTree {
	address private immutable initializer = msg.sender;
	uint96 public lastPositionId;
	uint96 public currentBatch;
	uint96 public nextBatch;
	uint96 private lastBatch;
	uint64 private lastRetirementOrder;
	mapping(uint96 => uint64) public retirementOrder;
	mapping(uint96 positionId => uint256 reduction) private reservedReduction;
	mapping(uint256 order => uint256 total) private retirementSums;
	bool public importsOpen;
	bool private importsInitialized;
	uint64 public healthObservationEpoch;
	uint48 private distressRestart;
	uint256 private observedPrice;
	mapping(uint64 epoch => uint48 timestamp) private observationTimes;
	/// Merge time of a receiver a repair-auction merge made distressed; its auction cannot start before it.
	mapping(uint96 positionId => uint48 timestamp) private auctionStartFloors;
	struct Account {
		address owner;
		uint96 batch;
		uint256 rep;
		uint256 commitment;
		uint256 maxHealthyPrice;
		uint256 releasedRep;
		uint256 ethFees;
		uint256 repFees;
		uint256 remainingCommitment;
	}
	struct Cure {
		uint256 removed;
		uint256 freedRep;
		address owner;
	}

	struct Retirement {
		uint256 rep;
		uint256 commitment;
		uint96 boundaryPositionId;
	}

	enum RetirementStatus {
		NotRetiring,
		ImportsOpen,
		DemandExceedsHealthy,
		EarlierRequests,
		InsufficientSpare,
		Ready
	}
	struct RetirementPreview {
		RetirementStatus status;
		uint96 effectiveCurrentBatch;
		uint256 healthyCommitment;
		uint256 spareCommitment;
		uint256 queuedAheadCommitment;
		uint256 commitmentReduction;
		uint256 releasedRep;
	}

	/// @dev The capital ledger authorizes mutations and holds tokens; this contract only accounts for them.
	function capitalLedger() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress();
	}
	/// @dev The deployer initializes each fresh clone once, in the transaction that creates it,
	/// so every later capital-ledger call sees an initialized clone.
	function initialize() external {
		require(msg.sender == initializer, 'Only commitment deployer');
		require(capitalLedger() != address(0), 'Invalid commitment authority');
		nextBatch = 1;
		lastBatch = 1;
	}

	modifier onlyCapitalLedger() {
		require(msg.sender == capitalLedger(), 'Only capital ledger');
		_;
	}

	modifier operational() {
		require(!importsOpen, 'Commitment imports are open');
		_;
	}

	/// @dev Only a newly created child ledger can initialize imported cohorts.
	/// Opening the child requires sealImports; sealed cohorts cannot reopen.
	function initCohorts(uint96 currentId, uint96 nextId) external onlyCapitalLedger {
		require(!importsInitialized && lastPositionId == 0, 'Commitment imports already initialized');
		require(currentId != 0 && currentId < nextId, 'Invalid imported cohorts');
		currentBatch = currentId;
		nextBatch = nextId;
		lastBatch = nextId;
		importsInitialized = true;
		importsOpen = true;
	}

	function importPosition(address owner, uint256 rep, uint256 commitment, uint256 maxHealthyPrice, uint96 batch, uint256 remainingCommitment, uint64 order) external onlyCapitalLedger returns (uint96) {
		require(importsOpen, 'Commitment imports are sealed');
		require(batch == 0 || batch == currentBatch || batch == nextBatch, 'Unknown imported cohort');
		require(remainingCommitment < commitment && (batch != 0 || remainingCommitment == 0), 'Invalid imported retirement target');
		uint96 id = _create(owner, batch, rep, commitment, maxHealthyPrice, remainingCommitment);
		if (batch != 0 && order != 0) {
			_syncReservation(id, 0);
			retirementOrder[id] = order;
			if (lastRetirementOrder < order) lastRetirementOrder = order;
			_syncReservation(id, commitment - remainingCommitment);
		}
		return id;
	}

	function sealImports() external onlyCapitalLedger {
		require(importsOpen, 'Commitment imports are sealed');
		importsOpen = false;
	}

	/// @dev New commitments always start active. The controller limits the live
	/// slots per owner and checks collateral and desired health.
	function create(address owner, uint256 rep, uint256 commitment, uint256 maxHealthyPrice) external onlyCapitalLedger operational returns (uint96) {
		return _create(owner, 0, rep, commitment, maxHealthyPrice, 0);
	}

	/// @dev A closed retirement cohort may shrink or gain collateral, never gain commitment.
	/// This preserves original retirement priority; securityPoolCommitmentIndex.test.ts covers rekeys and transfers.
	function replace(uint96 id, uint256 rep, uint256 commitment, uint256 maxHealthyPrice) public onlyCapitalLedger operational {
		_touch(id);
		Position storage position = positions[id];
		Node storage leaf = nodes[position.node];
		require(!leaf.retired && leaf.commitment != 0, 'Position is not live');
		if (position.batch == currentBatch && currentBatch != 0)
			require(commitment <= leaf.commitment, 'Closed retirement commitment cannot increase');
		_detach(position.batch, position.node);
		leaf.rep = rep;
		leaf.commitment = commitment;
		leaf.price = maxHealthyPrice;
		if (commitment == 0) require(rep == 0, 'Uncommitted REP must leave index');
		_reinsert(position);
	}

	/// @dev Fees remain attached to the old owner. The receiver gets a fresh ID
	/// in precisely the source cohort; its insertion is balanced by source removal.
	/// Each position uses its supplied post-split health price. The receiver can inherit
	/// the portion of the target above the source's new commitment, subject to the minimum.
	function split(uint96 id, address receiver, uint256 rep, uint256 commitment, uint256 remainingMaxPrice, uint256 receiverMaxPrice, uint256 minimumCommitment) external onlyCapitalLedger operational returns (uint96 receiverId) {
		_touch(id);
		Position storage source = positions[id];
		Node storage leaf = nodes[source.node];
		require(!leaf.retired && commitment != 0 && commitment <= leaf.commitment && rep <= leaf.rep, 'Invalid commitment transfer');
		require(commitment != leaf.commitment || rep == leaf.rep, 'Residual REP has no commitment');
		uint96 batch = source.batch;
		_detach(source.batch, source.node);
		leaf.rep -= rep;
		leaf.commitment -= commitment;
		leaf.price = remainingMaxPrice;
		uint256 remaining = _transferRemaining(source, leaf.commitment);
		// A residual target below the economic minimum becomes a full exit (#1563).
		if (remaining < minimumCommitment) remaining = 0;
		_reinsert(source);
		receiverId = _create(receiver, batch, rep, commitment, receiverMaxPrice, remaining);
	}

	/// @notice Move an exact share of an active auction cohort to its winner:
	/// a new position for `owner` when `receiverId` is zero, otherwise a merge into
	/// that live position. Custody and past cohort fees are handled by the
	/// controller; this operation moves only principal and commitment. A split
	/// carries the cohort's liquidation clock. A merge keeps the receiver's own
	/// clock and never inherits the lots' distress age (#1810): anyone can claim a
	/// bid, so an inherited age would let a third party fully vest a takeover of
	/// principal that was never distressed. A receiver with an open liquidation
	/// keeps it, and any penalty already paid in it. A receiver healthy at the
	/// latest observation that the lots make distressed starts a fresh auction at
	/// the merge. The controller clears a merge that is healthy at a fresh price.
	/// Added commitment never joins a pending retirement request: a queued
	/// receiver keeps its requested reduction.
	function moveRepairAuctionShare(uint96 id, address owner, uint96 receiverId, uint256 rep, uint256 commitment, uint256 receiverMaxPrice) external onlyCapitalLedger operational returns (uint96) {
		require(id != receiverId, 'Same commitment position');
		// Touch first: the latest healthy observation may exist only on an
		// ancestor. Mutation epochs are independent and must also survive.
		_touch(id);
		Position storage source = positions[id];
		Node storage from = nodes[source.node];
		require(source.batch == 0 && !from.retired && from.commitment != 0, 'Auction position is not active');
		require(rep != 0 && rep <= from.rep && commitment != 0 && commitment <= from.commitment, 'Invalid auction commitment split');
		require(Math.mulDiv(from.rep, commitment, from.commitment) == rep && mulmod(from.rep, commitment, from.commitment) == 0, 'Auction split must be proportional');
		(uint64 observed, uint64 mutation) = (from.healthEpoch, source.healthyMutationEpoch);
		_detach(0, source.node);
		from.rep -= rep;
		from.commitment -= commitment;
		_reinsert(source);
		if (receiverId == 0) receiverId = _create(owner, 0, rep, commitment, from.price, 0);
		else {
			_touch(receiverId);
			Position storage receiver = positions[receiverId];
			Node storage to = nodes[receiver.node];
			require(!to.retired && to.commitment != 0, 'Position is not live');
			mutation = observed = uint64(Math.max(to.healthEpoch, receiver.healthyMutationEpoch));
			if (observed == healthObservationEpoch && receiverMaxPrice < observedPrice) {
				// Distress first observed at the latest report, auctioned from now.
				// A stale penalty record must not match that observation.
				mutation = --observed;
				auctionStartFloors[receiverId] = CheckedCast.toUint48(block.timestamp);
				delete liquidationPenalties[receiverId];
			}
			_detach(receiver.batch, receiver.node);
			to.rep += rep;
			to.commitment += commitment;
			to.price = receiverMaxPrice;
			if (receiver.batch != 0) receiver.remainingCommitment += commitment;
			_reinsert(receiver);
		}
		nodes[positions[receiverId].node].healthEpoch = observed;
		positions[receiverId].healthyMutationEpoch = mutation;
		return receiverId;
	}

	/// @dev Supports an existing receiver slot without refreshing retirement
	/// priority for the source. Both old fee entitlements stay with their respective
	/// owners. The positions use post-transfer health prices. A queued receiver can
	/// inherit the portion of the target above the source's new commitment.
	function transferTo(uint96 sourceId, uint96 receiverId, uint256 rep, uint256 commitment, uint256 sourceMaxPrice, uint256 receiverMaxPrice, uint256 minimumCommitment) external onlyCapitalLedger operational {
		require(sourceId != receiverId, 'Same commitment position');
		_touch(sourceId);
		_touch(receiverId);
		Position storage source = positions[sourceId];
		Position storage receiver = positions[receiverId];
		Node storage from = nodes[source.node];
		Node storage to = nodes[receiver.node];
		require(receiver.batch == 0 || source.batch == receiver.batch, 'Commitment cohorts differ');
		require(!from.retired && !to.retired && to.commitment != 0, 'Position is not live');
		require(commitment != 0 && commitment <= from.commitment && rep <= from.rep, 'Invalid commitment transfer');
		require(commitment != from.commitment || rep == from.rep, 'Residual REP has no commitment');
		_detach(source.batch, source.node);
		_detach(receiver.batch, receiver.node);
		// Adding commitment to an existing queued receiver creates a new request
		// at the tail. Added backing alone never changes request priority.
		if (receiver.batch != 0) {
			_syncReservation(receiverId, 0);
			_assignRetirementOrder(receiverId);
		}
		from.rep -= rep;
		from.commitment -= commitment;
		from.price = sourceMaxPrice;
		to.rep += rep;
		to.commitment += commitment;
		to.price = receiverMaxPrice;
		uint256 transferredRemaining = _transferRemaining(source, from.commitment);
		// Never leave the receiver a residual target below the economic minimum (#1563).
		if (receiver.batch != 0 && receiver.remainingCommitment + transferredRemaining >= minimumCommitment)
			receiver.remainingCommitment += transferredRemaining;
		_reinsert(source);
		_reinsert(receiver);
	}

	function requestRetirement(uint96 id, uint256 remainingCommitment, uint256 minimumCommitment) external onlyCapitalLedger operational {
		_touch(id);
		Position storage position = positions[id];
		Node storage leaf = nodes[position.node];
		require(position.batch == 0 && leaf.commitment != 0, 'Position is not active');
		require(remainingCommitment < leaf.commitment, 'Retirement must reduce commitment');
		require(remainingCommitment == 0 || (remainingCommitment >= minimumCommitment && leaf.commitment - remainingCommitment >= minimumCommitment), 'Retirement below economic minimum');
		_detach(0, position.node);
		position.batch = nextBatch;
		_assignRetirementOrder(id);
		position.remainingCommitment = remainingCommitment;
		leaf.retainedCommitment = remainingCommitment;
		_insert(nextBatch, position.node);
		_syncReservation(id, leaf.commitment - remainingCommitment);
	}

	/// @notice Record a fresh-price lower bound for the reported liquidation start.
	/// @dev Compensation elapsed time retains the original adverse observation.
	function restartLiquidationClock() external onlyCapitalLedger {
		distressRestart = CheckedCast.toUint48(block.timestamp);
	}

	/// @notice Record which existing live positions are healthy at a fresh price.
	/// @dev Epochs distinguish recovery and relapse even within the same block.
	function observeHealthy(uint256 price) external onlyCapitalLedger operational {
		require(block.timestamp <= type(uint48).max, 'Commitment clock exhausted');
		uint64 epoch = ++healthObservationEpoch;
		observationTimes[epoch] = uint48(block.timestamp);
		observedPrice = price;
		_observeHealthy(roots[0], price, epoch);
		if (currentBatch != 0) _observeHealthy(roots[currentBatch], price, epoch);
		_observeHealthy(roots[nextBatch], price, epoch);
	}

	/// @notice Distress begins at the first adverse oracle observation after the
	/// position's latest recovery. No keeper transaction starts or resets a clock;
	/// only a repair-auction merge can move the auction start later (`_auctionStart`).
	/// One tree path combines lazy healthy observations; retirement marks only the detached leaf.
	function _distressObservation(uint96 id) private view returns (uint64) {
		uint256 cursor = positions[id].node;
		Node storage leaf = nodes[cursor];
		if (cursor == 0 || leaf.commitment == 0 || leaf.retired || leaf.price >= observedPrice) return 0;
		uint64 epoch = uint64(Math.max(healthEpoch(id), positions[id].healthyMutationEpoch));
		if (epoch == healthObservationEpoch) return 0;
		return epoch + 1;
	}
	/// @dev The auction starts at the adverse observation, or later when an
	/// auction merge made a healthy receiver distressed. A merge floor never outlives
	/// its liquidation: any later observation is newer than the merge.
	function _auctionStart(uint96 id, uint64 observation) private view returns (uint48) {
		return uint48(Math.max(observationTimes[observation], auctionStartFloors[id]));
	}
	function liquidationStarted(uint96 id) public view returns (uint48) {
		uint64 observation = _distressObservation(id);
		return observation == 0 ? 0 : CheckedCast.toUint48(Math.max(_auctionStart(id, observation), distressRestart));
	}
	/// @notice Wall-clock time advances compensation; an existing auction survives price expiry.
	function liquidationElapsed(uint96 id) public view returns (uint256) {
		uint64 observation = _distressObservation(id);
		return observation == 0 ? 0 : block.timestamp - _auctionStart(id, observation);
	}

	/// @dev The controller calls only after an actual healthy mutation at a fresh
	/// price, or full retirement. A stale-price deposit must not reset distress.
	function clearLiquidation(uint96 id) external onlyCapitalLedger {
		positions[id].healthyMutationEpoch = healthObservationEpoch;
	}

	/// @dev Remove unbacked nominal K, down to `target`, under exactly the ordinary
	/// collateral floor. Custody remains with the controller. The cut uses only
	/// unhealthy K, so it never consumes the healthy spare that retirements wait
	/// for. Any reduction left between the result and `target` must be at least
	/// the economic minimum: a smaller rest is cut at once when spare allows, and
	/// otherwise grows to that minimum. `ownerExit` waives this for an owner
	/// leaving entirely, whose rest is queued for retirement whatever its size.
	/// An owner's own reduction (`ownerExit` or a nonzero target) whose deficit is
	/// below the minimum cuts nothing and queues instead; only a takeover cures it.
	function cure(uint96 id, uint256 price, uint256 multiplier, uint256 minimumCommitment, uint256 demand, uint256 target, bool ownerExit) public onlyCapitalLedger operational returns (Cure memory result) {
		Account memory account = accountOf(id);
		require(account.owner != address(0) && account.commitment > target, 'Position is not live');
		uint256 supported = repBackedAmount(account.rep, multiplier, price);
		result.owner = account.owner;
		if (supported >= account.commitment) {
			positions[id].healthyMutationEpoch = healthObservationEpoch;
			return result;
		}
		(, uint256 totalCommitment) = totals();
		uint256 spare = totalCommitment > demand ? totalCommitment - demand : 0;
		// `supported` rounds down, so the deficit rounds up and removing it leaves
		// a residual that the remaining REP fully backs.
		uint256 reduction = account.commitment - supported;
		// Preserve supported commitment when an owner's reduction queues for retirement (#1364, #1449).
		if ((ownerExit || target != 0) && reduction < minimumCommitment) {
			return result;
		}
		uint256 removed = Math.min(account.commitment - target, Math.min(Math.max(reduction, minimumCommitment), spare));
		if (removed < minimumCommitment && removed != account.commitment) removed = 0;
		// A rest above the target must be at least the minimum: it is either queued
		// as a partial retirement request or, on a takeover with a zero target, left
		// as the owner's live commitment. An owner's full exit may queue any rest.
		// Prefer finishing the reduction now, which still uses no healthy spare;
		// otherwise cut less so the rest is the minimum.
		uint256 rest = account.commitment - target - removed;
		if (!ownerExit && rest != 0 && rest < minimumCommitment) {
			if (removed >= minimumCommitment && account.commitment - target <= spare) {
				removed = account.commitment - target;
			} else {
				uint256 shortfall = minimumCommitment - rest;
				removed = removed >= minimumCommitment + shortfall ? removed - shortfall : 0;
			}
		}
		// A minimum-size cut must not turn removal of unsupported commitment
		// into an immediate withdrawal of REP that still backs a live position.
		if (account.rep != 0 && removed == account.commitment) removed = 0;
		uint256 remaining = account.commitment - removed;
		result.removed = removed;
		if (removed != 0) {
			if (remaining == 0) {
				replace(id, 0, 0, 0);
				result.freedRep = account.rep;
			} else {
				replace(id, account.rep, remaining, repBackedAmount(account.rep, multiplier, remaining));
			}
		}
		if (remaining <= supported) positions[id].healthyMutationEpoch = healthObservationEpoch;
	}

	function eligibleCommitment(uint256 acceptedPrice) public view returns (uint256) {
		return
			_eligible(roots[0], acceptedPrice) +
			(currentBatch == 0 ? 0 : _eligible(roots[currentBatch], acceptedPrice)) +
			_eligible(roots[nextBatch], acceptedPrice);
	}
	struct LiquidationPenalty {
		uint48 started;
		uint256 paidAttoRep;
	}
	mapping(uint96 => LiquidationPenalty) private liquidationPenalties;
	uint256 public constant LIQUIDATION_AUCTION_DURATION = 1 hours;

	function liquidationPenaltyPaid(uint96 id) public view returns (uint256) {
		return
			liquidationPenalties[id].started == observationTimes[_distressObservation(id)]
				? liquidationPenalties[id].paidAttoRep
				: 0;
	}

	/// @notice Cure at the conservative price, then quote a repair funded by the takeover reward.
	/// The pre-cure observation retains liquidation auction age even if a spare-limited cure
	/// temporarily brings the source between the liquidation and repair prices.
	function takeover(uint96 id, uint96 cohort, address receiver, uint256 requested, uint256 minimumCommitment, uint256 demand, uint256 price, uint256 repairPrice, uint256 multiplier)
		external
		onlyCapitalLedger
		operational
		returns (Cure memory cured, Account memory source, uint256 commitment, uint256 takeoverReward, uint256 debit)
	{
		uint64 observation = _distressObservation(id);
		require(observation != 0, 'Adverse observation missing');
		uint256 elapsed = block.timestamp - _auctionStart(id, observation);
		uint256 penaltyPaid = liquidationPenaltyPaid(id);
		source = accountOf(id);
		require(source.owner != receiver && source.maxHealthyPrice < price, 'Position does not need takeover');
		require(requested > 0 && requested <= source.commitment, 'Invalid takeover commitment');
		require(id != cohort, 'Materialize an individual repair auction bidder');
		cured = cure(id, repairPrice, multiplier, minimumCommitment, demand, 0, false);
		source = accountOf(id);
		// Minimum-size commitments can be replaced: REP not paid as a takeover reward returns to
		// the source owner's free principal rather than transferred to the receiver.
		// A cut that alone repairs the position leaves nothing to take over.
		if (cured.removed != 0 && (source.commitment == 0 || source.maxHealthyPrice >= repairPrice))
			return (cured, source, 0, 0, 0);
		uint256 vestedPenalty = Math.mulDiv(source.rep + penaltyPaid, Math.min(elapsed, LIQUIDATION_AUCTION_DURATION), LIQUIDATION_AUCTION_DURATION);
		uint256 availableTakeoverReward = vestedPenalty > penaltyPaid ? vestedPenalty - penaltyPaid : 0;
		uint256 supported = repBackedAmount(source.rep - availableTakeoverReward, multiplier, repairPrice);
		uint256 fullCommitment = source.commitment - Math.min(source.commitment, supported);
		if (source.commitment - fullCommitment < minimumCommitment) fullCommitment = source.commitment;
		require(fullCommitment != 0, 'Position does not need takeover');
		commitment = Math.min(requested, fullCommitment);
		if (source.commitment - commitment != 0 && source.commitment - commitment < minimumCommitment)
			commitment = source.commitment - Math.min(source.commitment, minimumCommitment);
		require(commitment != 0, 'Takeover commitment below minimum');
		takeoverReward = Math.mulDiv(availableTakeoverReward, commitment, fullCommitment);
		uint256 remainingRep = source.rep - takeoverReward;
		require(commitment == fullCommitment || source.commitment - commitment <= repBackedAmount(remainingRep, multiplier, repairPrice) || source.commitment - commitment > repBackedAmount(remainingRep, multiplier, price), 'Takeover would strand source between prices');
		debit = commitment == source.commitment ? source.rep : takeoverReward;
		liquidationPenalties[id] = LiquidationPenalty(observationTimes[observation], penaltyPaid + takeoverReward);
	}

	/// @notice Returns required backing in attoREP for a commitment in raw collateral token units.
	/// @param commitment Underwritten amount in raw collateral token units.
	/// @param price AttoREP per raw collateral token unit, scaled by SecurityPoolUtils.PRICE_PRECISION.
	/// @param multiplier Security multiplier in basis points.
	/// @param health Target health factor in basis points; 10,000 is 100%.
	/// @dev Each conversion rounds up separately to avoid understating required backing.
	/// Preserve these intermediate rounding steps when changing the expression.
	function requiredRep(uint256 commitment, uint256 price, uint256 multiplier, uint256 health) public pure returns (uint256) {
		require(health >= SecurityPoolUtils.BPS_DENOMINATOR && price > 0, 'Invalid health or price');
		uint256 base = Math.mulDiv(commitment, price, SecurityPoolUtils.PRICE_PRECISION, Math.Rounding.Ceil);
		base = Math.mulDiv(base, multiplier, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil);
		return Math.mulDiv(base, health, SecurityPoolUtils.BPS_DENOMINATOR, Math.Rounding.Ceil);
	}

	/// @notice Returns the maximum backing price, in attoREP per raw collateral token unit scaled by SecurityPoolUtils.PRICE_PRECISION.
	/// @dev REP uses attoREP and commitment uses raw collateral token units; multiplier
	/// is in basis points. Both divisions round down. A zero commitment returns
	/// the uint256 maximum sentinel. For positive commitment and multiplier, both
	/// rounded intermediate and final results must fit uint256; overflow reverts
	/// rather than saturating, even when every representable price is healthy.
	function maximumHealthyPrice(uint256 rep, uint256 commitment, uint256 multiplier) external pure returns (uint256) {
		return maximumHealthyPriceOf(rep, commitment, multiplier);
	}

	/// @notice Fresh demand can use active K and the residual K a retiring owner
	/// explicitly retained. Only the requested reduction is reserved for exit.
	function eligibleActiveCommitment(uint256 acceptedPrice) external view returns (uint256) {
		return
			_eligible(roots[0], acceptedPrice) +
			(currentBatch == 0 ? 0 : _eligibleRetained(roots[currentBatch], acceptedPrice)) +
			_eligibleRetained(roots[nextBatch], acceptedPrice);
	}

	function totals() public view returns (uint256 rep, uint256 commitment) {
		Node storage active = nodes[roots[0]];
		Node storage current = nodes[currentBatch == 0 ? 0 : roots[currentBatch]];
		Node storage next = nodes[roots[nextBatch]];
		return (active.rep + current.rep + next.rep, active.commitment + current.commitment + next.commitment);
	}

	/// @notice Assign exact, already funded budgets to currently healthy K.
	/// @return assigned False when there are no healthy commitments; the controller
	/// retains the undistributed funds and applies its explicit no-recipient policy.
	function creditFees(uint256 acceptedPrice, uint256 ethAmount, uint256 repAmount) public onlyCapitalLedger operational returns (bool assigned) {
		uint256 total = eligibleCommitment(acceptedPrice);
		if (total == 0) return false;
		_creditFees(acceptedPrice, total, ethAmount, repAmount);
		return true;
	}

	function _creditFees(uint256 acceptedPrice, uint256 total, uint256 ethAmount, uint256 repAmount) private {
		uint96[3] memory batches = [uint96(0), currentBatch, nextBatch];
		for (uint256 i; i < 3; i++) {
			if (i == 1 && currentBatch == 0) continue;
			uint256 root = roots[batches[i]];
			uint256 eligible = _eligible(root, acceptedPrice);
			if (eligible == 0) continue;
			uint256 ethPart = Math.mulDiv(ethAmount, eligible, total);
			uint256 repPart = Math.mulDiv(repAmount, eligible, total);
			_credit(root, acceptedPrice, eligible, ethPart, repPart);
			total -= eligible;
			ethAmount -= ethPart;
			repAmount -= repPart;
		}
	}

	/// @notice Unhealthy commitment remains in the earnings denominator. The
	/// controller handles the unassigned funds without scanning their owners.
	function creditProportionalFees(uint256 acceptedPrice, uint256 ethAmount, uint256 repAmount) external onlyCapitalLedger returns (uint256 unassignedEth, uint256 unassignedRep) {
		(, uint256 total) = totals();
		uint256 eligible = acceptedPrice == 0 ? 0 : eligibleCommitment(acceptedPrice);
		uint256 assignedEth = total == 0 ? 0 : Math.mulDiv(ethAmount, eligible, total);
		uint256 assignedRep = total == 0 ? 0 : Math.mulDiv(repAmount, eligible, total);
		if (eligible != 0) {
			require(!importsOpen, 'Commitment imports are open');
			_creditFees(acceptedPrice, eligible, assignedEth, assignedRep);
		}
		return (ethAmount - assignedEth, repAmount - assignedRep);
	}

	/// @notice Serves exactly the requested position when ready. Zero never processes other positions.
	function retire(uint256 acceptedPrice, uint256 demand, uint96 id) external onlyCapitalLedger operational returns (Retirement memory result) {
		if (id != 0) return _retirePosition(id, acceptedPrice, demand);
	}

	/// @dev A requested position may finish without processing earlier owners,
	/// provided their healthy queued reductions remain fully reserved. Targeted
	/// service is all-or-nothing: partial rekeying could otherwise jump the same
	/// earlier requests on a subsequent call without adding any collateral.
	function _retirePosition(uint96 id, uint256 acceptedPrice, uint256 demand) private returns (Retirement memory result) {
		RetirementPreview memory preview = previewRetirement(id, acceptedPrice, demand);
		require(preview.status != RetirementStatus.NotRetiring, 'Position is not retiring');
		_touch(id);
		_promote();
		if (preview.status != RetirementStatus.Ready) return result;
		Position storage position = positions[id];
		Node storage leaf = nodes[position.node];
		_detach(position.batch, position.node);
		result.commitment = preview.commitmentReduction;
		_syncReservation(id, 0);
		if (position.remainingCommitment == 0) {
			result.rep = leaf.rep;
			_close(position.node);
		} else {
			leaf.commitment = position.remainingCommitment;
			_reinsert(position);
			result.boundaryPositionId = id;
		}
	}

	/// @notice Exact current-state readiness for all-or-nothing targeted service.
	/// @dev The ledger may checkpoint matured demand before execution. Price
	/// freshness and ledger freeze/import authorization remain its responsibility.
	/// Requested amounts are populated even when readiness is blocked. A served
	/// retirement is read from the position's own leaf without mutating claims.
	function previewRetirement(uint96 id, uint256 acceptedPrice, uint256 demand) public view returns (RetirementPreview memory result) {
		result.effectiveCurrentBatch = currentBatch;
		if (currentBatch == 0 || roots[currentBatch] == 0)
			result.effectiveCurrentBatch = roots[nextBatch] == 0 ? 0 : nextBatch;
		Account memory account = accountOf(id);
		if (account.batch == 0 || account.commitment == 0) return result;
		result.commitmentReduction = account.commitment - account.remainingCommitment;
		if (account.remainingCommitment == 0) result.releasedRep = account.rep;
		result.healthyCommitment = eligibleCommitment(acceptedPrice);
		result.spareCommitment = result.healthyCommitment > demand ? result.healthyCommitment - demand : 0;
		result.queuedAheadCommitment = _queuedAhead(id);
		if (importsOpen) result.status = RetirementStatus.ImportsOpen;
		else if (result.healthyCommitment < demand) result.status = RetirementStatus.DemandExceedsHealthy;
		else if (result.spareCommitment < result.queuedAheadCommitment)
			result.status = RetirementStatus.EarlierRequests;
		else if (
			account.maxHealthyPrice >= acceptedPrice &&
			result.spareCommitment - result.queuedAheadCommitment < result.commitmentReduction
		) result.status = RetirementStatus.InsufficientSpare;
		else result.status = RetirementStatus.Ready;
	}

	/// @dev A uint64 Fenwick tree bounds both updates and reads to 65 slots,
	/// independent of queue length, health rekeys, and the number of earlier owners.
	/// Reserve every earlier requested reduction conservatively, even if unhealthy.
	function _queuedAhead(uint96 id) private view returns (uint256 ahead) {
		uint256 cursor = retirementOrder[id];
		if (cursor == 0) return 0;
		--cursor;
		while (cursor != 0) {
			ahead += retirementSums[cursor];
			cursor &= cursor - 1;
		}
	}

	function _assignRetirementOrder(uint96 id) private {
		require(lastRetirementOrder != type(uint64).max, 'Retirement order exhausted');
		retirementOrder[id] = ++lastRetirementOrder;
	}

	function _syncReservation(uint96 id, uint256 amount) private {
		uint256 old = reservedReduction[id];
		if (old == amount) return;
		uint256 cursor = retirementOrder[id];
		require(cursor != 0, 'Retirement order missing');
		reservedReduction[id] = amount;
		while (cursor <= uint256(1) << 64) {
			if (amount > old) retirementSums[cursor] += amount - old;
			else retirementSums[cursor] -= old - amount;
			cursor += cursor & (~cursor + 1);
		}
	}

	/// @dev Also returns the live commitment after settling lazy retirement, so the
	/// caller can tell a retired position apart without a second fee preview.
	function claim(uint96 id)
		external
		onlyCapitalLedger
		operational
		returns (uint256 releasedRep, uint256 ethFees, uint256 repFees, uint256 commitment)
	{
		_touch(id);
		Position storage position = positions[id];
		Node storage leaf = nodes[position.node];
		releasedRep = position.releasedRep;
		position.releasedRep = 0;
		if (leaf.retired && !position.retiredRepClaimed) {
			releasedRep += leaf.rep;
			position.retiredRepClaimed = true;
		}
		ethFees = leaf.ethFees;
		repFees = leaf.repFees;
		leaf.ethFees = 0;
		leaf.repFees = 0;
		if (!leaf.retired) commitment = leaf.commitment;
	}

	function accountOf(uint96 id) public view returns (Account memory account) {
		Position storage position = positions[id];
		if (position.node == 0) return account;
		Node storage leaf = nodes[position.node];
		account.owner = position.owner;
		account.batch = position.batch;
		account.maxHealthyPrice = leaf.price;
		account.releasedRep = position.releasedRep;
		account.remainingCommitment = position.remainingCommitment;
		(bool retired, uint256 ethFees, uint256 repFees) = _preview(position.node);
		account.ethFees = ethFees;
		account.repFees = repFees;
		if (retired) {
			if (!position.retiredRepClaimed) account.releasedRep += leaf.rep;
		} else {
			account.rep = leaf.rep;
			account.commitment = leaf.commitment;
		}
	}

	function _create(address owner, uint96 batch, uint256 rep, uint256 commitment, uint256 price, uint256 remainingCommitment) private returns (uint96 id) {
		require(owner != address(0) && commitment != 0, 'Invalid commitment position');
		require(lastPositionId != type(uint96).max, 'Commitment IDs exhausted');
		id = ++lastPositionId;
		uint256 node = ++lastNode;
		nodes[node] = Node({parent: 0, left: 0, right: 0, rep: rep, commitment: commitment, ethFees: 0, repFees: 0, price: price, maximumPrice: price, positionId: id, height: 0, retired: false, healthEpoch: 0, retainedCommitment: remainingCommitment});
		positions[id] = Position({owner: owner, batch: batch, node: node, releasedRep: 0, retiredRepClaimed: false, healthyMutationEpoch: healthObservationEpoch, remainingCommitment: remainingCommitment});
		_insert(batch, node);
		if (batch != 0) {
			_assignRetirementOrder(id);
			_syncReservation(id, commitment - remainingCommitment);
		}
	}

	/// @dev Takeovers transfer requested exits first. Only commitment beyond the
	/// source's queued reduction carries residual intent to the receiver, keeping
	/// the closed cohort's aggregate requested reduction unchanged.
	function _transferRemaining(Position storage source, uint256 commitment) private returns (uint256 transferred) {
		if (source.remainingCommitment > commitment) {
			transferred = source.remainingCommitment - commitment;
			source.remainingCommitment = commitment;
		}
	}

	/// @dev The leaf must be detached before changing its active membership.
	/// Forced reductions can also fulfill a pending voluntary residual goal.
	function _reinsert(Position storage position) private {
		Node storage leaf = nodes[position.node];
		if (position.remainingCommitment != 0 && leaf.commitment <= position.remainingCommitment) {
			position.remainingCommitment = 0;
			position.batch = 0;
		}
		leaf.retainedCommitment = position.remainingCommitment;
		if (leaf.commitment != 0) _insert(position.batch, position.node);
		_syncReservation(leaf.positionId, position.batch == 0 || leaf.commitment == 0 ? 0 : leaf.commitment - position.remainingCommitment);
	}

	function _promote() private {
		if (currentBatch != 0 && roots[currentBatch] != 0) return;
		currentBatch = 0;
		if (roots[nextBatch] == 0) return;
		currentBatch = nextBatch;
		require(lastBatch != type(uint96).max, 'Retirement batch IDs exhausted');
		nextBatch = ++lastBatch;
	}
}
