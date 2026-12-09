// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { CheckedCast } from '../CheckedCast.sol';

import { SecurityPoolBoundClones } from './SecurityPoolBoundClones.sol';
import { Zoltar } from '../Zoltar.sol';
import { Collateral } from '../Collateral.sol';
import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { SecurityPoolSettlement } from './SecurityPoolSettlement.sol';
import { SecurityPoolSettlementBook } from './SecurityPoolSettlementBook.sol';
import { SecurityPoolReporterLedger } from './SecurityPoolReporterLedger.sol';
import { SecurityPoolQuestionMap } from './SecurityPoolQuestionMap.sol';
import { SecurityPoolRepairAuction } from './SecurityPoolRepairAuction.sol';
import { ISecurityPool } from './interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from './interfaces/ISecurityPoolForkCoordinator.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { SecurityPoolUtils } from './SecurityPoolUtils.sol';

interface ISecurityPoolRecoveryShares {
	function consumeSecurityPoolRecoveryCompleteSets(uint248 sourceUniverse, address holder, uint256 amount) external returns (uint256);
}

/// @notice One owner choice and one shared migration per actual native fork.
/// @dev No operation enumerates questions, owners, bidders or previous forks.
/// Principal outside pledged positions and old vested income remain in the parent.
contract SecurityPoolForkCoordinator is ISecurityPoolForkCoordinator {
	using SafeERC20Ops for IERC20;
	using SecurityPoolQuestionMap for SecurityPoolQuestionMap.Store;

	/// @dev Owners choose a branch for this long once a fork's phases start.
	uint256 private constant FORK_CHOICE_TIME = 8 weeks;
	/// @dev Branches recapitalize for this long after the choice deadline.
	uint256 private constant FORK_RECAPITALIZATION_TIME = 1 weeks;

	/// @dev Each coordinator clone binds its security pool, Zoltar and the origin universe as ABI words.
	uint256 private constant BINDING_WORDS = 3;
	bool private entered;
	/// @dev Security pool time freezes at a source fork. Each child inherits that time,
	/// then advances only when that branch becomes operational. All inherited games
	/// share that activation anchor. Native fee deadlines still use blockchain time.
	struct UniverseClock {
		uint48 securityPoolTimeAnchor;
		uint48 wallAnchor;
		bool registered;
		bool ready;
	}
	mapping(uint248 => UniverseClock) public clocks;

	struct Fork {
		uint256 backing;
		uint256 commitment;
		uint256 cash;
		uint256 units;
		uint256 assignedCash;
		uint256 neutralCash;
		uint256 recoveredUnits;
		bool frozen;
		bool recoveryFunded;
		bool migrationPrepared;
	}
	struct Branch {
		uint248 parent;
		uint256 outcome;
		uint256 chosenBacking;
		uint256 chosenCommitment;
		uint256 parentCash;
		// Prepared: child custody and inherited outcomes exist. Started: choice
		// window closed and backing migrated. The child's clock is ready once
		// settlement and imports are activated.
		bool prepared;
		bool started;
		SecurityPoolRepairAuction repairAuction;
		uint64 fixedRoot;
	}
	/// @dev Capital ledgers authenticate their branch's auction through this getter.
	function repairAuctions(uint248 universeId) external view returns (SecurityPoolRepairAuction) {
		return branches[universeId].repairAuction;
	}
	struct Choice {
		uint256 outcome;
		bool recorded;
	}
	mapping(uint248 => Fork) public forks;
	mapping(uint248 => Branch) public branches;
	mapping(uint248 => mapping(address => Choice)) public choices;
	mapping(uint248 => mapping(uint256 => uint256)) public recoveredQuestionShares;
	SecurityPoolQuestionMap.Store private fixedTree;

	event ForkFrozen(uint248 indexed universeId, uint256 backing, uint256 cash, uint256 units);
	event BranchChosen(uint248 indexed universeId, address indexed owner, uint256 indexed outcome, uint256 backing, uint256 commitment);
	event BranchStarted(uint248 indexed universeId, uint256 parentCash);
	event BranchActivated(uint248 indexed universeId, uint256 fundedCash);
	event NeutralCashRecovered(uint248 indexed universeId, uint256 indexed questionId, address indexed owner, uint256 shares, uint256 cash);

	function securityPool() public view returns (ISecurityPool) {
		return ISecurityPool(SecurityPoolBoundClones.boundAddress(0, BINDING_WORDS));
	}
	function zoltar() public view returns (Zoltar) {
		return Zoltar(SecurityPoolBoundClones.boundAddress(1, BINDING_WORDS));
	}
	function originUniverseId() public view returns (uint248) {
		return uint248(SecurityPoolBoundClones.word(2, BINDING_WORDS));
	}
	modifier nonReentrant() {
		require(!entered, 'Fork operation active');
		entered = true;
		_;
		entered = false;
	}

	/// @notice Registers the origin universe's clock and marks it operational once the security pool is set up.
	function activateOrigin() external {
		require(msg.sender == address(securityPool()), 'Origin activation unavailable');
		UniverseClock storage clock = clocks[originUniverseId()];
		clock.registered = true;
		clock.ready = true;
	}
	function isReady(uint248 universeId) external view returns (bool) {
		return clocks[universeId].ready;
	}

	/// @notice Returns when owners stop choosing branches for a universe's fork, or zero
	/// while the universe has not forked or its own branch is not yet operational.
	/// @dev Zoltar lets a child fork at any time, even before this security pool activates
	/// the child's branch. The fork's phases therefore start at the later of the native
	/// fork and the branch activation, so owners always get the whole choice window.
	function getForkChoiceDeadline(uint248 universeId) public view returns (uint256) {
		uint256 forkTime = zoltar().getForkTime(universeId);
		UniverseClock memory clock = clocks[universeId];
		if (forkTime == 0 || !clock.ready) return 0;
		// The origin's wall anchor is zero; a child's is its activation time.
		return Math.max(forkTime, clock.wallAnchor) + FORK_CHOICE_TIME;
	}
	/// @notice Returns the earliest time a branch of this universe's fork can activate, or zero
	/// when `getForkChoiceDeadline` is zero.
	function getForkRecapitalizationDeadline(uint248 universeId) public view returns (uint256) {
		uint256 choiceDeadline = getForkChoiceDeadline(universeId);
		return choiceDeadline == 0 ? 0 : choiceDeadline + FORK_RECAPITALIZATION_TIME;
	}
	/// @dev Every caller has frozen the source, which requires its branch to be operational.
	function _choiceDeadline(uint248 universeId) private view returns (uint256 deadline) {
		deadline = getForkChoiceDeadline(universeId);
		require(deadline != 0, 'Fork schedule unavailable');
	}
	function _recapitalizationDeadline(uint248 universeId) private view returns (uint256) {
		return _choiceDeadline(universeId) + FORK_RECAPITALIZATION_TIME;
	}
	/// @notice Preparation reports stop at the fixed closing time. The last
	/// accepted observation stays unchanged until branch activation, so delaying
	/// finalization cannot choose a different auction price or freshness cutoff.
	/// A native fork of the child does not close preparation reports: its repair auction still prices them.
	function isPriceReportingOpen(uint248 universeId) external view returns (bool) {
		Branch storage branch = branches[universeId];
		if (branch.started && !clocks[universeId].ready)
			return block.timestamp < _recapitalizationDeadline(branch.parent);
		return clocks[universeId].ready && zoltar().getForkTime(universeId) == 0;
	}
	/// @notice Reports reserve the maximum winning liability before bids begin.
	/// These budgets remain fixed until activation, including a delayed closing.
	function repairAuctionExposure(uint248 universeId) external view returns (uint256 commitment, uint256 rep) {
		Branch storage branch = branches[universeId];
		if (!branch.started || clocks[universeId].ready) return (0, 0);
		SecurityPoolRepairAuction repairAuction = branch.repairAuction;
		if (address(repairAuction) == address(0)) return (branch.chosenCommitment, 0);
		return (
			branch.chosenCommitment + repairAuction.targetLots() * repairAuction.lotAttoEth(),
			repairAuction.inventoryAttoRep()
		);
	}
	/// @notice The security pool clock used for settlement and finality, adjusted for fork pauses.
	function securityPoolTime(uint248 universeId) public view returns (uint48) {
		uint256 wall = zoltar().getForkTime(universeId);
		return _forkAwareTimeAt(universeId, wall == 0 ? block.timestamp : Math.min(wall, block.timestamp));
	}
	/// @dev A branch's activation itself counts as one second of security pool time, so the
	/// fork question it fixed (deadline: the branch's anchor) is final from activation. A child
	/// whose native fork came before its activation therefore freezes at that first second
	/// rather than at its anchor, and never needs its descendants to run for that question.
	function _forkAwareTimeAt(uint248 universeId, uint256 wall) private view returns (uint48) {
		UniverseClock memory clock = clocks[universeId];
		if (clock.ready && universeId != originUniverseId()) wall = Math.max(wall, clock.wallAnchor);
		return _securityPoolTimeAt(universeId, wall);
	}
	/// @dev The linear map between native and security pool time. An active child's map starts one
	/// second before its activation (see `_forkAwareTimeAt`).
	function _securityPoolTimeAt(uint248 universeId, uint256 wall) private view returns (uint48) {
		UniverseClock memory clock = clocks[universeId];
		require(clock.registered, 'Unknown security pool universe');
		uint256 wallAnchor = _effectiveWallAnchor(universeId, clock);
		uint256 securityPoolTimestamp =
			clock.securityPoolTimeAnchor +
				((clock.ready || universeId == originUniverseId()) && wall > wallAnchor ? wall - wallAnchor : 0);
		require(securityPoolTimestamp <= type(uint48).max, 'Security pool clock exhausted');
		return uint48(securityPoolTimestamp);
	}
	function _effectiveWallAnchor(uint248 universeId, UniverseClock memory clock) private view returns (uint256) {
		return clock.ready && universeId != originUniverseId() ? uint256(clock.wallAnchor) - 1 : clock.wallAnchor;
	}
	function forkSecurityPoolTime(uint248 universeId) external view returns (uint48) {
		uint256 forkTime = zoltar().getForkTime(universeId);
		require(forkTime != 0, 'Universe has not forked');
		return _forkAwareTimeAt(universeId, forkTime);
	}
	function securityPoolTimeForNative(uint248 universeId, uint48 timestamp) external view returns (uint48) {
		return _securityPoolTimeAt(universeId, timestamp);
	}
	function nativeTimeForSecurityPoolTime(uint248 universeId, uint48 timestamp) external view returns (uint48) {
		UniverseClock memory clock = clocks[universeId];
		require(clock.registered && timestamp >= clock.securityPoolTimeAnchor, 'Security pool time precedes universe');
		uint256 wall = _effectiveWallAnchor(universeId, clock) + timestamp - clock.securityPoolTimeAnchor;
		require(wall <= type(uint48).max, 'Native clock exhausted');
		return uint48(wall);
	}

	function inheritedFixedOutcome(uint248 universeId, uint256 questionId) external view returns (bool, uint256) {
		uint256 fixer = fixedTree.get(branches[universeId].fixedRoot, questionId);
		return fixer == 0 ? (false, uint256(0)) : (true, branches[uint248(fixer - 1)].outcome);
	}
	/// @notice The security pool time after which a fork-fixed question is final, or zero when no fork fixed it.
	/// @dev The only record of this deadline: the fork decided the question in the branch that fixed it, so it is
	/// final from that branch's first second, and unrelated later forks inherit it unchanged.
	function fixedQuestionFinalAfter(uint248 universeId, uint256 questionId) external view returns (uint48) {
		uint256 fixer = fixedTree.get(branches[universeId].fixedRoot, questionId);
		return fixer == 0 ? 0 : clocks[uint248(fixer - 1)].securityPoolTimeAnchor;
	}

	function freeze(uint248 universeId) external nonReentrant {
		_freeze(universeId);
	}
	function _freeze(uint248 universeId) private {
		Fork storage fork = forks[universeId];
		if (fork.frozen) return;
		uint256 forkTime = zoltar().getForkTime(universeId);
		require(forkTime != 0, 'Native fork missing');
		require(clocks[universeId].ready, 'Prepare source branch first');
		SecurityPoolCapitalLedger capital = securityPool().capitalLedger(universeId);
		(fork.backing, fork.commitment) = capital.freeze();
		(fork.cash, fork.units) = securityPool().settlement().sealUniverse(universeId, _forkAwareTimeAt(universeId, forkTime));
		capital.synchronizeDemand(fork.cash);
		securityPool().reporters().freezeFork(universeId);
		fork.frozen = true;
		// Capital.freeze checkpoints every pre-fork earned fee before weights freeze.
		emit ForkFrozen(universeId, fork.backing, fork.cash, fork.units);
	}

	function choose(uint248 source, uint256 outcome) external nonReentrant {
		_freeze(source);
		require(block.timestamp < _choiceDeadline(source), 'Fork choice window closed');
		require(!choices[source][msg.sender].recorded, 'Fork choice already recorded');
		uint248 child = _prepare(source, outcome);
		SecurityPoolCapitalLedger parentCapital = securityPool().capitalLedger(source);
		(SecurityPoolCapitalLedger.ChoicePosition memory position, uint256 target) = parentCapital.exportChoice(msg.sender);
		uint256 rep = position.rep;
		uint256 commitment = position.commitment;
		require(rep != 0, 'No pledged fork principal');
		Fork storage fork = forks[source];
		Branch storage branch = branches[child];
		uint256 previousCash = branch.parentCash;
		branch.chosenBacking += rep;
		branch.chosenCommitment += commitment;
		// Cash follows accepted liability. Excess personal collateral must not
		// move more ETH into a branch than its owners committed to underwrite.
		require(fork.commitment != 0, 'Fork commitment missing');
		branch.parentCash = Math.mulDiv(fork.cash, branch.chosenCommitment, fork.commitment);
		fork.assignedCash += branch.parentCash - previousCash;
		choices[source][msg.sender] = Choice(outcome, true);
		securityPool().capitalLedger(child).importChoice(msg.sender, position, target);
		emit BranchChosen(source, msg.sender, outcome, rep, commitment);
	}

	function _prepare(uint248 parent, uint256 outcome) private returns (uint248 child) {
		child = zoltar().getChildUniverseId(parent, outcome);
		Branch storage branch = branches[child];
		if (branch.prepared) return child;
		uint256 anchor = _recapitalizationDeadline(parent);
		require(anchor <= type(uint48).max, 'Fork clock exhausted');
		clocks[child] = UniverseClock({securityPoolTimeAnchor: _forkAwareTimeAt(parent, zoltar().getForkTime(parent)), wallAnchor: uint48(anchor), registered: true, ready: false});
		securityPool().prepareForkChild(parent, outcome);
		branch.parent = parent;
		branch.outcome = outcome;
		branch.prepared = true;
		uint64 root = branches[parent].fixedRoot;
		(, uint256 questionId, , , ) = zoltar().universes(parent);
		// A later fork cannot overwrite a question outcome already fixed in an ancestor. The map records the
		// branch that fixed it, whose outcome and anchor are the question's outcome and deadline everywhere below.
		if (fixedTree.get(root, questionId) == 0) root = fixedTree.set(root, questionId, uint256(child) + 1);
		branch.fixedRoot = root;
	}

	/// @notice Prepare custody separately from migration and auction deployment.
	/// This fixed setup step keeps a branch with no choosing owners deployable
	/// within the transaction gas limit, without processing any owner or bid list.
	function prepareBranch(uint248 parent, uint256 outcome) external nonReentrant returns (uint248 child) {
		_freeze(parent);
		return _prepare(parent, outcome);
	}
	/// @notice Reserve frozen source REP admission while owners are still choosing branches.
	function prepareSourceMigration(uint248 source) external nonReentrant {
		_freeze(source);
		_prepareSourceMigration(source, forks[source]);
	}
	function startBranch(uint248 parent, uint256 outcome) external nonReentrant returns (uint248 child) {
		_freeze(parent);
		child = _prepare(parent, outcome);
		_start(child);
	}
	function _start(uint248 child) private {
		Branch storage branch = branches[child];
		if (branch.started) return;
		require(block.timestamp >= _choiceDeadline(branch.parent), 'Fork choices still open');
		Fork storage fork = forks[branch.parent];
		branch.started = true;
		SecurityPoolCapitalLedger childCapital = securityPool().capitalLedger(child);
		uint256 migratingPrincipalAttoRep = _prepareSourceMigration(branch.parent, fork);
		if (migratingPrincipalAttoRep != 0) {
			uint256[] memory outcomes = new uint256[](1);
			outcomes[0] = branch.outcome;
			zoltar().splitMigrationRep(branch.parent, migratingPrincipalAttoRep, outcomes, 0);
		}
		IERC20 token = IERC20(address(zoltar().getRepToken(child)));
		if (branch.chosenBacking != 0) token.safeTransfer(address(childCapital), branch.chosenBacking);
		(, uint256 forkQuestionId, , , ) = zoltar().universes(branch.parent);
		// _prepare keeps the parent root exactly when the fork question was already fixed.
		securityPool().reporters().createChild(branch.parent, branch.outcome, forkQuestionId, branch.fixedRoot == branches[branch.parent].fixedRoot);
		// Backing that did not choose this branch is sold for collateral or burned; claims never hold REP.
		// An auction's inventory stays here until its branch settles.
		uint256 inventoryAttoRep = migratingPrincipalAttoRep - branch.chosenBacking;
		if (inventoryAttoRep != 0 && !_createBranchRepairAuctionIfNeeded(child, branch, fork, inventoryAttoRep))
			zoltar().burnRep(child, inventoryAttoRep);
		emit BranchStarted(child, branch.parentCash);
	}

	/// @return migratingPrincipalAttoRep The frozen backing that migrates to the children.
	function _prepareSourceMigration(uint248 sourceUniverseId, Fork storage fork) private returns (uint256 migratingPrincipalAttoRep) {
		migratingPrincipalAttoRep = fork.backing;
		if (!fork.migrationPrepared) {
			fork.migrationPrepared = true;
			securityPool().capitalLedger(sourceUniverseId).releaseForkBacking(migratingPrincipalAttoRep);
			if (migratingPrincipalAttoRep != 0) {
				IERC20 sourceToken = IERC20(address(zoltar().getRepToken(sourceUniverseId)));
				if (address(sourceToken) == address(zoltar().genesisReputationToken()))
					sourceToken.safeApprove(address(zoltar()), migratingPrincipalAttoRep);
				zoltar().addRepToMigrationBalance(sourceUniverseId, migratingPrincipalAttoRep);
			}
		}
	}
	/// @return created Whether an auction now sells the inventory; otherwise the caller burns it.
	function _createBranchRepairAuctionIfNeeded(uint248 child, Branch storage branch, Fork storage fork, uint256 inventoryAttoRep) private returns (bool created) {
		SecurityPoolSettlement settlement = securityPool().settlement();
		uint256 targetCash = settlement.ledger().requiredForkCash(settlement.bookIds(branch.parent));
		uint256 settlementShortfallAttoEth = targetCash - branch.parentCash;
		if (fork.units != 0 && settlementShortfallAttoEth >= securityPool().minimumCommitmentAttoEth()) {
			SecurityPoolRepairAuction repairAuction = _createRepairAuction(child, _recapitalizationDeadline(branch.parent), inventoryAttoRep, settlementShortfallAttoEth);
			repairAuction.initialize();
			branch.repairAuction = repairAuction;
			return true;
		}
	}

	/// @dev Binds the auction's configuration in `SecurityPoolRepairAuction`'s binding order.
	function _createRepairAuction(uint248 child, uint256 closesAt, uint256 inventoryAttoRep, uint256 shortfallAttoEth) private returns (SecurityPoolRepairAuction) {
		ISecurityPool pool = securityPool();
		SecurityPoolCapitalLedger capital = pool.capitalLedger(child);
		uint256 multiplier = capital.securityMultiplierBps();
		return
			SecurityPoolRepairAuction(SecurityPoolBoundClones.create(pool.repairAuctionImplementation(), abi.encode(address(this), pool, child, closesAt, inventoryAttoRep, shortfallAttoEth, capital, pool.collateralToken(), pool.minimumCommitmentAttoEth(), multiplier, SecurityPoolUtils.repairRepGrid(multiplier))));
	}

	function finalizeBranch(uint248 child) external nonReentrant {
		_finalize(child);
	}
	function _finalize(uint248 child) private {
		Branch storage branch = branches[child];
		require(branch.prepared, 'Fork branch unknown');
		if (clocks[child].ready) return;
		_start(child);
		// The earliest activation date remains fixed even when bids or quotes are missing.
		require(block.timestamp >= _recapitalizationDeadline(branch.parent), 'Fork activation window still open');
		uint256 raisedAttoEth = _settleBranchRepairAuction(child, branch);
		// No inherited reporting time elapses while the branch is in preparation.
		clocks[child].wallAnchor = CheckedCast.toUint48(block.timestamp);
		_initializeChildSettlement(child, branch, raisedAttoEth);
		securityPool().capitalLedger(child).finishForkImport(branch.parentCash + raisedAttoEth);
		clocks[child].ready = true;
		securityPool().activateForkChild(child);
		emit BranchActivated(child, branch.parentCash + raisedAttoEth);
	}

	function _settleBranchRepairAuction(uint248 child, Branch storage branch) private returns (uint256 raisedAttoEth) {
		SecurityPoolRepairAuction repairAuction = branch.repairAuction;
		if (address(repairAuction) != address(0)) {
			SecurityPoolRepairAuction.Clearing memory result = repairAuction.finalize();
			raisedAttoEth = result.raisedAttoEth;
			// Sold inventory enters capital custody for the winning lots. Claims are backed by
			// collateral only: REP that found no buyer, including any indivisible remainder,
			// is burned whether or not the sale raised the whole shortfall.
			uint256 unsoldAttoRep = repairAuction.inventoryAttoRep() - result.soldAttoRep;
			if (unsoldAttoRep != 0) zoltar().burnRep(child, unsoldAttoRep);
			if (result.filledLots != 0) {
				SecurityPoolCapitalLedger capital = securityPool().capitalLedger(child);
				IERC20(address(zoltar().getRepToken(child))).safeTransfer(address(capital), result.soldAttoRep);
				capital.installRepairAuctionCohort(address(repairAuction), result.filledLots, result.attoRepPerLot, repairAuction.lotAttoEth());
			}
		}
	}
	function _initializeChildSettlement(uint248 child, Branch storage branch, uint256 raisedAttoEth) private {
		SecurityPoolSettlement settlement = securityPool().settlement();
		securityPool().collateralToken().safeApprove(address(settlement), raisedAttoEth);
		uint256 nativeForkTime = zoltar().getForkTime(child);
		// _prepare replaces the parent root exactly when it fixes the fork question.
		uint256 forkQuestion;
		uint48 finalAfter;
		if (branch.fixedRoot != branches[branch.parent].fixedRoot) {
			(, forkQuestion, , , ) = zoltar().universes(branch.parent);
			// The fork decided this question here, so it is final from the branch's first second.
			finalAfter = clocks[child].securityPoolTimeAnchor;
		}
		// The fee clock follows the security pool clock, whose activation second starts one second earlier.
		settlement.createChildUniverse(branch.parent, child, branch.parentCash, raisedAttoEth, CheckedCast.toUint48(nativeForkTime == 0 ? block.timestamp - 1 : nativeForkTime), forkQuestion, finalAfter);
	}

	/// @notice Resolve only this actual fork, never recursively walk ancestors.
	/// @dev The origin is never a branch; it is ready once security pool setup completes.
	function ensureReady(uint248 child) external nonReentrant {
		if (child != originUniverseId()) {
			if (!branches[child].prepared) {
				(, , uint256 outcome, , uint248 parent) = zoltar().universes(child);
				require(address(zoltar().getRepToken(child)) != address(0), 'Native child not deployed');
				_freeze(parent);
				require(_prepare(parent, outcome) == child, 'Wrong native child');
			}
			_finalize(child);
		}
		require(clocks[child].ready, 'Child settlement not ready');
	}

	/// @notice Unassigned source cash requires complete sets, independently of
	/// every child token mint. Spending this right never burns branch entitlements.
	function recoverUnchosenCash(uint248 source, uint256 questionId, uint256 shares) external nonReentrant returns (uint256 cash) {
		_freeze(source);
		require(block.timestamp >= _choiceDeadline(source), 'Fork choices still open');
		SecurityPoolSettlementBook.Question memory question = _recoveryQuestion(source, questionId);
		IQuestionLedger pool = securityPool().getQuestionLedger(questionId, source);
		ISecurityPoolRecoveryShares(address(pool.shareToken())).consumeSecurityPoolRecoveryCompleteSets(source, msg.sender, shares);
		cash = _recordRecovery(source, questionId, question, shares);
		Collateral.send(securityPool().collateralToken(), msg.sender, cash);
		emit NeutralCashRecovered(source, questionId, msg.sender, shares, cash);
	}

	function _recoveryQuestion(uint248 source, uint256 questionId) private returns (SecurityPoolSettlementBook.Question memory question) {
		Fork storage fork = forks[source];
		SecurityPoolSettlement settlement = securityPool().settlement();
		if (!fork.recoveryFunded) {
			fork.recoveryFunded = true;
			fork.neutralCash = fork.cash - fork.assignedCash;
			if (fork.neutralCash != 0) settlement.withdrawForkRecoveryCash(source, fork.neutralCash);
		}
		SecurityPoolSettlementBook ledger = settlement.ledger();
		uint64 bookId = settlement.bookIds(source);
		(question, ) = ledger.scaledQuestion(bookId, questionId);
		require(ledger.hasLiveForkRecoveryRight(bookId, questionId, 0), 'No live source recovery right');
	}

	function _recordRecovery(uint248 source, uint256 questionId, SecurityPoolSettlementBook.Question memory question, uint256 shares) private returns (uint256 cash) {
		Fork storage fork = forks[source];
		uint256 beforeShares = recoveredQuestionShares[source][questionId];
		uint256 afterShares = beforeShares + shares;
		require(afterShares <= question.outcomeSupplyAttoShares, 'Recovery exceeds source supply');
		recoveredQuestionShares[source][questionId] = afterShares;
		uint256 units = SecurityPoolUtils.cumulativeShare(question.units, beforeShares, afterShares, question.outcomeSupplyAttoShares);
		// Apply the same cumulative allocation to the fixed neutral cash basket.
		if (fork.units != 0)
			cash = SecurityPoolUtils.cumulativeShare(fork.neutralCash, fork.recoveredUnits, fork.recoveredUnits + units, fork.units);
		fork.recoveredUnits += units;
	}
}
