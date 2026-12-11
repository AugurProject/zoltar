// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { SecurityPoolBoundClones } from '../../libraries/SecurityPoolBoundClones.sol';
import { Collateral } from '../../../Collateral.sol';
import { Constants } from '../../../Constants.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { IERC20 } from '../../../IERC20.sol';
import { SecurityPoolCapitalLedger } from '../capital/SecurityPoolCapitalLedger.sol';
import { requiredRepOf } from '../commitments/SecurityPoolCommitmentIndex.sol';
import { ISecurityPoolRepairAuctionCapital } from '../../interfaces/ISecurityPoolRepairAuctionCapital.sol';
import { Math } from '../../openOracle/openzeppelin/contracts/utils/math/Math.sol';

interface ICollateralRepairAuctionPriceFeed {
	function conservativePrice() external view returns (uint256);
	function priceValidUntil() external view returns (uint256);
	function lastSettlementTimestamp() external view returns (uint256);
	function acceptedExposureLimitAttoEth() external view returns (uint256);
	function acceptedRepExposureLimitAttoRep() external view returns (uint256);
}

/// @notice A fixed-deadline collateral repair auction of exact collateral lots whose winners
/// are funded underwriters. Lower REP-per-lot limits bid a higher price; every winning lot
/// pledges exactly the same clearing REP. Only newly forfeited backing is sold, and the
/// auction knows that REP inventory only as a number: the fork coordinator keeps the REP,
/// moves sold REP to the child capital ledger and burns the rest, including grid residue.
/// Chosen capital never enters this custody; missing demand or reports leave claims in runoff.
/// @dev Each auction is a clone of one shared implementation. The fork coordinator binds its
/// own address, the security pool, the child universe, the closing time, the REP inventory
/// and the collateral shortfall as ABI words, then calls `initialize` in the same transaction.
/// An AVL tree of bids freezes at closing and also counts claimed winning lots per subtree.
/// Bidding, clearing and claiming one winner use logarithmic paths, never scans.
contract SecurityPoolRepairAuction is ISecurityPoolRepairAuctionCapital {
	/// @dev The bidder's own address receives any winning lots in the capital
	/// ledger; the flags share the bidder's slot. `settled` records the refund,
	/// `claimed` the capital ledger's claim of the bid.
	struct Bid {
		address bidder;
		bool settled;
		bool claimed;
		uint256 lots;
		uint256 minimumAttoRepPerLot;
	}

	struct Clearing {
		uint256 attoRepPerLot;
		uint256 filledLots;
		uint256 raisedAttoEth;
		uint256 soldAttoRep;
		bool raiseLimitReached;
	}

	struct Fill {
		address bidder;
		uint256 filledLots;
		uint256 usedAttoEth;
		uint256 principalAttoRep;
		uint256 refundAttoEth;
	}

	struct Node {
		uint96 left;
		uint96 right;
		uint8 height;
		uint128 subtreeLots;
		uint128 claimedWinningLots;
	}

	/// @dev Each auction clone binds, as ABI words in this order: the fork coordinator, the security pool, the
	/// branch universe, the closing time, the REP inventory, the collateral shortfall, the branch's capital ledger,
	/// the collateral token, the minimum lot (the pool's minimum commitment), the security multiplier and the REP
	/// price grid derived from it. The coordinator encodes them in `_createBranchRepairAuctionIfNeeded`.
	uint256 private constant BINDING_WORDS = 11;
	uint256 private constant FORK_AUTHORITY_BINDING_INDEX = 0;
	uint256 private constant SECURITY_POOL_BINDING_INDEX = 1;
	uint256 private constant UNIVERSE_ID_BINDING_INDEX = 2;
	uint256 private constant CLOSES_AT_BINDING_INDEX = 3;
	uint256 private constant INVENTORY_ATTO_REP_BINDING_INDEX = 4;
	uint256 private constant SHORTFALL_ATTO_ETH_BINDING_INDEX = 5;
	uint256 private constant CAPITAL_BINDING_INDEX = 6;
	uint256 private constant COLLATERAL_TOKEN_BINDING_INDEX = 7;
	uint256 private constant MINIMUM_LOT_ATTO_ETH_BINDING_INDEX = 8;
	uint256 private constant SECURITY_MULTIPLIER_BPS_BINDING_INDEX = 9;
	uint256 private constant REP_GRID_BINDING_INDEX = 10;
	bool private constant REQUIRE_FRESH_QUOTE = true;
	bool private constant ALLOW_EXPIRED_QUOTE = false;

	bool public opened;
	bool public finalized;
	bool private entered;
	uint256 public lotAttoEth;
	uint256 public targetLots;
	uint256 public openingConservativePrice;
	uint256 public minimumCollateralAttoRepPerLot;
	uint256 public maximumBidAttoRepPerLot;
	uint256 public depositedAttoEth;
	uint256 public bidCount;
	Clearing public clearing;
	mapping(uint256 => Bid) public bids;
	mapping(address => uint256[]) private bidderIds;
	mapping(uint256 => Node) private nodes;
	uint96 private root;

	event RepairAuctionOpened(uint256 closesAt, uint256 lotAttoEth, uint256 targetLots, uint256 inventoryAttoRep, uint256 conservativePrice, uint256 minimumCollateralAttoRepPerLot, uint256 maximumBidAttoRepPerLot);
	event BidSubmitted(uint256 indexed bidId, address indexed bidder, uint256 lots, uint256 minimumAttoRepPerLot);
	event RepairAuctionFinalized(uint256 attoRepPerLot, uint256 filledLots, uint256 raisedAttoEth, uint256 soldAttoRep);
	event BidSettled(uint256 indexed bidId, address indexed bidder, uint256 filledLots, uint256 refundAttoEth);
	event BidClaimed(uint256 indexed bidId, address indexed bidder, uint256 filledLots);
	event RefundWithdrawn(address indexed bidder, address indexed recipient, uint256 amountAttoEth);

	function forkAuthority() public view returns (address) {
		return SecurityPoolBoundClones.boundAddress(FORK_AUTHORITY_BINDING_INDEX, BINDING_WORDS);
	}
	function securityPool() public view returns (ISecurityPool) {
		return ISecurityPool(SecurityPoolBoundClones.boundAddress(SECURITY_POOL_BINDING_INDEX, BINDING_WORDS));
	}
	function universeId() public view returns (uint248) {
		return uint248(SecurityPoolBoundClones.word(UNIVERSE_ID_BINDING_INDEX, BINDING_WORDS));
	}
	function closesAt() public view returns (uint256) {
		return SecurityPoolBoundClones.word(CLOSES_AT_BINDING_INDEX, BINDING_WORDS);
	}
	/// @notice REP the fork coordinator holds for this sale; it never enters this contract.
	function inventoryAttoRep() public view returns (uint256) {
		return SecurityPoolBoundClones.word(INVENTORY_ATTO_REP_BINDING_INDEX, BINDING_WORDS);
	}
	function shortfallAttoEth() public view returns (uint256) {
		return SecurityPoolBoundClones.word(SHORTFALL_ATTO_ETH_BINDING_INDEX, BINDING_WORDS);
	}
	function capital() public view returns (SecurityPoolCapitalLedger) {
		return SecurityPoolCapitalLedger(SecurityPoolBoundClones.boundAddress(CAPITAL_BINDING_INDEX, BINDING_WORDS));
	}
	function collateralToken() public view returns (IERC20) {
		return IERC20(SecurityPoolBoundClones.boundAddress(COLLATERAL_TOKEN_BINDING_INDEX, BINDING_WORDS));
	}
	function minimumLotAttoEth() public view returns (uint256) {
		return SecurityPoolBoundClones.word(MINIMUM_LOT_ATTO_ETH_BINDING_INDEX, BINDING_WORDS);
	}
	function securityMultiplierBps() public view returns (uint256) {
		return SecurityPoolBoundClones.word(SECURITY_MULTIPLIER_BPS_BINDING_INDEX, BINDING_WORDS);
	}
	/// @notice Bids and floors are multiples of this REP amount per lot.
	function repGrid() public view returns (uint256) {
		return SecurityPoolBoundClones.word(REP_GRID_BINDING_INDEX, BINDING_WORDS);
	}

	modifier nonReentrant() {
		require(!entered, 'Collateral repair auction operation active');
		entered = true;
		_;
		entered = false;
	}
	modifier onlyCapital() {
		require(msg.sender == address(capital()), 'Only auction capital');
		_;
	}

	/// @notice Sizes the lots before any price report so reports can reserve the maximum
	/// winning liability. The fork coordinator calls this once, right after creating the clone.
	function initialize() external {
		require(msg.sender == forkAuthority() && lotAttoEth == 0, 'Collateral repair auction initialization unavailable');
		uint256 minimumLot = minimumLotAttoEth();
		uint256 shortfall = shortfallAttoEth();
		(targetLots, lotAttoEth) = _coveringLots(shortfall, Math.max(1, shortfall / minimumLot), minimumLot);
	}

	/// @notice Opening needs a challenged quote covering the maximum possible
	/// winning commitments and the REP inventory before any bid is accepted.
	/// Bidding then runs until `closesAt`.
	function open() external nonReentrant {
		uint256 deadline = closesAt();
		uint256 inventory = inventoryAttoRep();
		require(!opened && block.timestamp < deadline, 'Collateral repair auction opening unavailable');
		require(deadline - block.timestamp >= 1 days, 'Collateral repair auction requires one day of bidding');
		require(targetLots != 0 && inventory != 0, 'Collateral repair auction has no saleable lots');
		ICollateralRepairAuctionPriceFeed feed = _priceFeed();
		require(address(feed) != address(0) && _fundedQuote(feed, block.timestamp, REQUIRE_FRESH_QUOTE), 'Collateral repair auction quote is not funded and fresh');
		uint256 price = feed.conservativePrice();
		openingConservativePrice = price;
		(uint256 required, uint256 floor) = _lotFloor(price);
		// Fewer, larger lots bound REP-grid rounding while still covering the
		// whole deficit. A single full-deficit lot is the liveness exception.
		while (targetLots > 1 && (floor - required) * 100 >= required) {
			(targetLots, lotAttoEth) = _coveringLots(shortfallAttoEth(), targetLots / 2, minimumLotAttoEth());
			(required, floor) = _lotFloor(price);
		}
		// A positive lot at a positive price needs at least one REP grid unit.
		minimumCollateralAttoRepPerLot = floor;
		require(floor <= inventory, 'Collateral repair auction inventory cannot back one lot');
		require(_fundedQuote(feed, block.timestamp, REQUIRE_FRESH_QUOTE), 'Collateral repair auction quote does not cover final lots');
		require(targetLots <= type(uint128).max / lotAttoEth, 'Auction ETH target is outside the supported range');
		require(inventory <= Constants.MAX_ATTO_REP, 'Auction REP inventory is outside the supported range');
		// The inventory backs at least one grid-aligned lot floor, so the maximum bid is positive.
		uint256 maximum = inventory - (inventory % repGrid());
		maximumBidAttoRepPerLot = maximum;
		opened = true;
		emit RepairAuctionOpened(deadline, lotAttoEth, targetLots, inventory, price, floor, maximum);
	}

	/// @notice Only the collateral purchase amount is paid upfront.
	/// The bid's minimum REP must back the commitment at the protocol floor at the
	/// opening price; a higher closing price raises every winning lot to that
	/// price's floor. Winning lots join the bidder's own capital account, whose
	/// owner chooses any higher health target after the auction. Bids are accepted
	/// only while open, and an empty bid is rejected. Finalization happens only at
	/// or after `closesAt`, so the open window excludes it.
	function submitBid(uint256 lots, uint256 minimumAttoRepPerLot) external nonReentrant returns (uint256 bidId) {
		require(minimumAttoRepPerLot >= minimumCollateralAttoRepPerLot, 'Auction bid does not back its lots');
		require(opened, 'Auction is not accepting bids');
		require(block.timestamp < closesAt(), 'Auction bidding window is closed');
		uint256 lot = lotAttoEth;
		require(lots > 0 && lots <= type(uint128).max / lot, 'Auction bid must fund exact whole ETH lots');
		require(lots * lot <= type(uint128).max - depositedAttoEth, 'Auction deposits exceed the supported range');
		require(minimumAttoRepPerLot > 0 && minimumAttoRepPerLot % repGrid() == 0, 'Auction bid must use the REP price grid');
		require(minimumAttoRepPerLot <= maximumBidAttoRepPerLot, 'Auction bid exceeds the REP inventory per lot');
		// Equal limits fill in submission order, so a new bid ranks after every equal one.
		require(!_isBidExcluded(minimumAttoRepPerLot), 'Better bids already exclude this bid');
		require(bidCount < type(uint96).max, 'Auction bid identifiers exhausted');
		depositedAttoEth += lots * lot;
		bidId = ++bidCount;
		bids[bidId] = Bid({bidder: msg.sender, settled: false, claimed: false, lots: lots, minimumAttoRepPerLot: minimumAttoRepPerLot});
		nodes[bidId].height = 1;
		nodes[bidId].subtreeLots = _amount128(lots);
		root = _insert(root, uint96(bidId));
		bidderIds[msg.sender].push(bidId);
		emit BidSubmitted(bidId, msg.sender, lots, minimumAttoRepPerLot);
		Collateral.pull(collateralToken(), msg.sender, address(this), lots * lot);
		capital().registerRepairAuctionBidder(msg.sender);
	}

	/// @notice Closing never requires a bidder transaction. The quote is tested
	/// at the immutable deadline, so a late closer cannot select a later price.
	/// A quote that no longer covers the exposure cancels the sale. A native fork of the child,
	/// even before the deadline, does not: the branch's own fork phases start at its activation,
	/// so winning lots join the child fork like any other position.
	/// `clearing` and `RepairAuctionFinalized` record the gross sale. The returned result is
	/// net: the raised collateral, capped at the shortfall, goes to the fork coordinator in the
	/// same call, and the coordinator moves `soldAttoRep` of its inventory to capital custody
	/// and burns the rest.
	function finalize() external nonReentrant returns (Clearing memory result) {
		address authority = forkAuthority();
		uint256 deadline = closesAt();
		require(msg.sender == authority, 'Only collateral repair auction fork authority');
		require(!finalized && block.timestamp >= deadline, 'Collateral repair auction closing unavailable');
		finalized = true;
		if (opened) {
			ICollateralRepairAuctionPriceFeed feed = _priceFeed();
			// A final-day observation survives short settlement delays, while an
			// unattended auction cannot silently reuse its week-old opening quote.
			bool eligible =
				_fundedQuote(feed, deadline, ALLOW_EXPIRED_QUOTE) &&
					deadline - feed.lastSettlementTimestamp() <= 1 days;
			// A higher closing price does not cancel the sale: one marginally higher
			// report would otherwise void every funded bid and leave the branch
			// impaired for good. Every winning lot instead receives at least the REP
			// that backs it at the closing conservative price, and fewer lots fill
			// when the inventory cannot provide that.
			uint256 floorAttoRepPerLot;
			if (eligible) (, floorAttoRepPerLot) = _lotFloor(feed.conservativePrice());
			result = _clear(eligible ? targetLots : 0, floorAttoRepPerLot);
			clearing = result;
		}
		emit RepairAuctionFinalized(result.attoRepPerLot, result.filledLots, result.raisedAttoEth, result.soldAttoRep);
		// Equal lots round up, so a full fill can exceed the deficit: by less
		// than one raw collateral unit per lot once the deficit spans at least one minimum
		// commitment, and otherwise by up to the minimum lot. The child book
		// accepts at most the deficit, and the surplus has no owner, so it is burned.
		uint256 shortfall = shortfallAttoEth();
		if (result.raisedAttoEth > shortfall) {
			Collateral.send(collateralToken(), Constants.BURN_ADDRESS, result.raisedAttoEth - shortfall);
			result.raisedAttoEth = shortfall;
		}
		Collateral.send(collateralToken(), authority, result.raisedAttoEth);
	}

	function bidPosition(uint256 bidId) public view returns (BidPosition memory position) {
		Bid storage bid = bids[bidId];
		if (!finalized) {
			// Before closing, a bid can settle only when it is permanently excluded.
			require(bid.settled, 'Auction has not been finalized');
			return BidPosition(bid.bidder, 0, bid.claimed);
		}
		Fill memory fill = previewBid(bidId);
		return BidPosition(fill.bidder, fill.filledLots, bid.claimed);
	}

	/// @notice The capital ledger claims each bid once; a repeated claim only reports it.
	/// Before closing only a refunded bid, which better bids exclude, can be claimed.
	/// A winning bid's lots leave the unclaimed count of every subtree on its path.
	/// @return position The bid as it was before this call, so `claimed` reports a repeat.
	function claimBid(uint256 bidId) external onlyCapital returns (BidPosition memory position) {
		position = bidPosition(bidId);
		if (position.claimed) return position;
		bids[bidId].claimed = true;
		uint256 filledLots = position.filledLots;
		emit BidClaimed(bidId, position.bidder, filledLots);
		if (filledLots == 0) return position;
		// Finalization froze the tree, so this path is the bid's permanent path.
		uint256 id = root;
		while (true) {
			nodes[id].claimedWinningLots += _amount128(filledLots);
			if (id == bidId) return position;
			id = _before(bidId, id) ? nodes[id].left : nodes[id].right;
		}
	}

	/// @notice The bidder takes back one bid's unused collateral to `recipient`: the whole
	/// bid once better bids exclude it before closing, or its unfilled lots after closing.
	/// Each bid settles once, so it pays at most once. Refunds and claims are independent
	/// and never scan bids. Before opening no bid exists, so every refund is rejected.
	function refundBid(uint256 bidId, address recipient) external nonReentrant returns (uint256 amountAttoEth) {
		Bid storage bid = bids[bidId];
		require(bid.bidder == msg.sender, 'Auction bid belongs to another bidder');
		require(!bid.settled, 'Auction bid has already been settled');
		require(recipient != address(0), 'Auction refund recipient is required');
		uint256 filledLots;
		if (finalized) {
			Fill memory fill = previewBid(bidId);
			filledLots = fill.filledLots;
			amountAttoEth = fill.refundAttoEth;
		} else {
			amountAttoEth = earlyRefundAttoEth(bidId);
			require(amountAttoEth != 0, 'Bid may still win');
		}
		require(amountAttoEth != 0, 'Auction bid has no refund');
		bid.settled = true;
		emit BidSettled(bidId, msg.sender, filledLots, amountAttoEth);
		emit RefundWithdrawn(msg.sender, recipient, amountAttoEth);
		Collateral.send(collateralToken(), recipient, amountAttoEth);
	}

	/// @notice Highest grid-aligned limit that a new bid can enter at this block.
	/// Inclusive demand gives every existing equal-price bid its submission priority.
	function maximumAdmissibleBidAttoRepPerLot() external view returns (uint256) {
		if (!opened || block.timestamp >= closesAt() || lotAttoEth > type(uint128).max - depositedAttoEth) return 0;
		uint256 grid = repGrid();
		uint256 low;
		uint256 high = maximumBidAttoRepPerLot / grid;
		while (low < high) {
			uint256 middle = low + (high - low + 1) / 2;
			if (_isBidExcluded(middle * grid)) high = middle - 1;
			else low = middle;
		}
		return low * grid;
	}

	/// @notice `floorAttoRepPerLot` is the least REP every winning lot must receive,
	/// whatever its bid accepted. It lowers the lots the inventory can fund and
	/// raises the clearing REP per lot, and never changes which bids rank first.
	/// Once finalized, this returns the recorded clearing.
	function previewFinalization(uint256 maximumFilledLots, uint256 floorAttoRepPerLot) external view returns (Clearing memory) {
		if (finalized) return clearing;
		return _clear(maximumFilledLots, floorAttoRepPerLot);
	}

	function previewBid(uint256 bidId) public view returns (Fill memory fill) {
		require(finalized, 'Auction has not been finalized');
		Bid storage bid = bids[bidId];
		require(bid.bidder != address(0), 'Auction bid does not exist');
		uint256 before = _bidPrefix(bidId);
		fill.bidder = bid.bidder;
		fill.filledLots = _acceptedPrefix(before + bid.lots) - _acceptedPrefix(before);
		fill.usedAttoEth = fill.filledLots * lotAttoEth;
		fill.principalAttoRep = fill.filledLots * clearing.attoRepPerLot;
		fill.refundAttoEth = (bid.lots - fill.filledLots) * lotAttoEth;
	}

	/// @notice Refund only a bid excluded by binding demand that ranks before it:
	/// a lower limit, or an equal limit submitted earlier. That demand never
	/// decreases: bids cannot be cancelled or repriced and later equal bids rank after. A
	/// refunded bid stays in the tree, permanently outside every winning prefix,
	/// so neither clearing nor claiming needs a deletion or a scan.
	function earlyRefundAttoEth(uint256 bidId) public view returns (uint256) {
		Bid storage bid = bids[bidId];
		// Only an opened auction records bidders.
		if (finalized || bid.bidder == address(0) || bid.settled) return 0;
		uint256 capacity = Math.min(targetLots, inventoryAttoRep() / bid.minimumAttoRepPerLot);
		if (_bidPrefix(bidId) < capacity) return 0;
		return bid.lots * lotAttoEth;
	}

	/// @notice Next unclaimed winning bid in price order, excluding afterBidId.
	/// Zero starts or ends a sweep. The frozen tree preserves cursors even after
	/// claims. Subtrees without unclaimed winning lots skip losers and claimed winners.
	function nextUnclaimedWinningBid(uint256 afterBidId) external view returns (uint256) {
		require(finalized, 'Auction has not been finalized');
		require(afterBidId <= bidCount, 'Auction cursor does not exist');
		uint256 cutoff = afterBidId == 0 ? 0 : _bidPrefix(afterBidId) + bids[afterBidId].lots;
		return _nextUnclaimedWinner(root, 0, cutoff);
	}

	function bidderBidCount(address bidder) external view returns (uint256) {
		return bidderIds[bidder].length;
	}

	function bidderBidId(address bidder, uint256 index) external view returns (uint256) {
		return bidderIds[bidder][index];
	}

	function _priceFeed() private view returns (ICollateralRepairAuctionPriceFeed) {
		return ICollateralRepairAuctionPriceFeed(securityPool().priceFeed(universeId()));
	}
	function _fundedQuote(ICollateralRepairAuctionPriceFeed feed, uint256 atTime, bool requireFresh) private view returns (bool) {
		uint256 settled = feed.lastSettlementTimestamp();
		return
			settled != 0 &&
			settled <= atTime &&
			(!requireFresh || feed.priceValidUntil() > atTime) &&
			feed.acceptedExposureLimitAttoEth() >= securityPool().oracleExposure(universeId()) &&
			feed.acceptedRepExposureLimitAttoRep() >= inventoryAttoRep();
	}
	/// @dev REP that backs one lot at the protocol floor at `price`, and that
	/// amount rounded up to the REP grid.
	function _lotFloor(uint256 price) private view returns (uint256 required, uint256 floor) {
		required = requiredRepOf(lotAttoEth, price, securityMultiplierBps(), SecurityPoolUtils.BPS_DENOMINATOR);
		uint256 grid = repGrid();
		floor = Math.ceilDiv(required, grid) * grid;
	}
	/// @dev Equal lots of at least the minimum commitment that together cover the
	/// whole deficit: at most `requestedLots` lots of ceil(deficit / requestedLots),
	/// trimmed so no lot lies entirely beyond the deficit. Divisibility is not required.
	function _coveringLots(uint256 shortfall, uint256 requestedLots, uint256 minimumLot) private pure returns (uint256 lots, uint256 lot) {
		lot = Math.max(minimumLot, Math.ceilDiv(shortfall, requestedLots));
		lots = Math.ceilDiv(shortfall, lot);
	}

	/// @dev Zero capacity cancels safely. Otherwise the winning prefix must
	/// fit the inventory at every winner's minimum collateral amount per lot.
	function _clear(uint256 maximumFilledLots, uint256 floorAttoRepPerLot) private view returns (Clearing memory result) {
		require(opened, 'Auction has not started');
		require(maximumFilledLots <= targetLots, 'Auction raise limit exceeds its target');
		require(floorAttoRepPerLot % repGrid() == 0, 'Auction floor must use the REP price grid');
		if (maximumFilledLots == 0) return result;
		result.filledLots = _fundedLots(maximumFilledLots, floorAttoRepPerLot);
		if (result.filledLots == 0) return result;
		uint256 marginal = bids[_lotAt(result.filledLots)].minimumAttoRepPerLot;
		result.raiseLimitReached = result.filledLots == maximumFilledLots;
		result.attoRepPerLot = Math.max(marginal, floorAttoRepPerLot);
		result.raisedAttoEth = result.filledLots * lotAttoEth;
		// Both bid limits and the floor are already REP-grid aligned.
		result.soldAttoRep = result.filledLots * result.attoRepPerLot;
	}

	function _isBidExcluded(uint256 minimum) private view returns (bool) {
		return _pricePrefix(minimum) >= Math.min(targetLots, inventoryAttoRep() / minimum);
	}

	function _nextUnclaimedWinner(uint256 id, uint256 start, uint256 cutoff) private view returns (uint256) {
		if (id == 0 || start + nodes[id].subtreeLots <= cutoff || _unclaimedWinningLots(id, start) == 0) return 0;
		Node storage node = nodes[id];
		uint256 found = _nextUnclaimedWinner(node.left, start, cutoff);
		if (found != 0) return found;
		uint256 before = start + nodes[node.left].subtreeLots;
		uint256 end = before + bids[id].lots;
		if (end > cutoff && !bids[id].claimed && _acceptedPrefix(end) > _acceptedPrefix(before)) return id;
		return _nextUnclaimedWinner(node.right, end, cutoff);
	}

	/// @dev Price-time priority: the tree orders equal limits by bid id, so the winning
	/// lots are exactly the first `filledLots` of the order. A late oversized bid at the
	/// marginal limit cannot crowd out equal bids submitted before it.
	function _acceptedPrefix(uint256 rawLots) private view returns (uint256) {
		return Math.min(rawLots, clearing.filledLots);
	}

	function _unclaimedWinningLots(uint256 id, uint256 start) private view returns (uint256) {
		Node storage node = nodes[id];
		return _acceptedPrefix(start + node.subtreeLots) - _acceptedPrefix(start) - node.claimedWinningLots;
	}

	/// @dev Lots of every bid whose limit is at most `minimumRepPerLot`.
	function _pricePrefix(uint256 minimumRepPerLot) private view returns (uint256 lots) {
		uint256 id = root;
		while (id != 0) {
			Node storage node = nodes[id];
			uint256 limit = bids[id].minimumAttoRepPerLot;
			if (limit <= minimumRepPerLot) {
				lots += nodes[node.left].subtreeLots + bids[id].lots;
				id = node.right;
			} else id = node.left;
		}
	}

	/// @dev A later bid has a weakly larger minimum and can only lower affordable
	/// capacity. Subtree lot sums locate the largest feasible prefix in one path.
	function _fundedLots(uint256 maximumFilledLots, uint256 floorAttoRepPerLot) private view returns (uint256 lots) {
		uint256 inventory = inventoryAttoRep();
		uint256 id = root;
		while (id != 0) {
			Node storage node = nodes[id];
			uint256 before = lots + nodes[node.left].subtreeLots;
			uint256 capacity = Math.min(maximumFilledLots, inventory / Math.max(bids[id].minimumAttoRepPerLot, floorAttoRepPerLot));
			if (capacity < before) id = node.left;
			else if (capacity <= before + bids[id].lots) return capacity;
			else {
				lots = before + bids[id].lots;
				id = node.right;
			}
		}
	}

	function _bidPrefix(uint256 target) private view returns (uint256 lots) {
		uint256 id = root;
		while (id != target) {
			Node storage node = nodes[id];
			if (_before(target, id)) id = node.left;
			else {
				lots += nodes[node.left].subtreeLots + bids[id].lots;
				id = node.right;
			}
		}
		return lots + nodes[nodes[id].left].subtreeLots;
	}

	function _lotAt(uint256 ordinal) private view returns (uint256 id) {
		id = root;
		while (true) {
			require(id != 0, 'Auction demand does not cover its clearing limit');
			Node storage node = nodes[id];
			uint256 left = nodes[node.left].subtreeLots;
			if (ordinal <= left) id = node.left;
			else if (ordinal <= left + bids[id].lots) return id;
			else {
				ordinal -= left + bids[id].lots;
				id = node.right;
			}
		}
	}

	function _before(uint256 a, uint256 b) private view returns (bool) {
		uint256 first = bids[a].minimumAttoRepPerLot;
		uint256 second = bids[b].minimumAttoRepPerLot;
		return first < second || (first == second && a < b);
	}

	function _refresh(uint256 id) private {
		Node storage node = nodes[id];
		uint8 leftHeight = nodes[node.left].height;
		uint8 rightHeight = nodes[node.right].height;
		node.height = (leftHeight > rightHeight ? leftHeight : rightHeight) + 1;
		node.subtreeLots = _amount128(uint256(nodes[node.left].subtreeLots) + bids[id].lots + nodes[node.right].subtreeLots);
	}

	function _rotateLeft(uint96 id) private returns (uint96 pivot) {
		pivot = nodes[id].right;
		nodes[id].right = nodes[pivot].left;
		nodes[pivot].left = id;
		_refresh(id);
		_refresh(pivot);
	}

	function _rotateRight(uint96 id) private returns (uint96 pivot) {
		pivot = nodes[id].left;
		nodes[id].left = nodes[pivot].right;
		nodes[pivot].right = id;
		_refresh(id);
		_refresh(pivot);
	}

	function _insert(uint96 id, uint96 added) private returns (uint96) {
		if (id == 0) return added;
		Node storage node = nodes[id];
		if (_before(added, id)) node.left = _insert(node.left, added);
		else node.right = _insert(node.right, added);
		_refresh(id);
		if (nodes[node.left].height > nodes[node.right].height + 1) {
			if (!_before(added, node.left)) node.left = _rotateLeft(node.left);
			return _rotateRight(id);
		}
		if (nodes[node.right].height > nodes[node.left].height + 1) {
			if (_before(added, node.right)) node.right = _rotateRight(node.right);
			return _rotateLeft(id);
		}
		return id;
	}

	// Lot counts are bounded by the uint128 deposit range at submission.
	function _amount128(uint256 value) private pure returns (uint128) {
		require(value <= type(uint128).max, 'Auction amount exceeds the supported range');
		return uint128(value);
	}
}
