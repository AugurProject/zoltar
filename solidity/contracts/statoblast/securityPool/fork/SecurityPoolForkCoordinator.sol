// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { SecurityPoolRepairAuctionBindings } from '../../libraries/bindings/SecurityPoolRepairAuctionBindings.sol';
import { SecurityPoolForkCoordinatorBindings } from '../../libraries/bindings/SecurityPoolForkCoordinatorBindings.sol';

import { CheckedCast } from '../../../CheckedCast.sol';

import { SecurityPoolBoundClones } from '../../libraries/SecurityPoolBoundClones.sol';
import { Zoltar } from '../../../Zoltar.sol';
import { Collateral } from '../../../Collateral.sol';
import { IERC20 } from '../../../IERC20.sol';
import { SafeERC20Ops } from '../../../SafeERC20Ops.sol';
import { IQuestionLedger } from '../../interfaces/IQuestionLedger.sol';
import { SecurityPoolCapitalLedger } from '../capital/SecurityPoolCapitalLedger.sol';
import { SecurityPoolSettlement } from '../settlement/SecurityPoolSettlement.sol';
import { SecurityPoolSettlementBook } from '../settlement/SecurityPoolSettlementBook.sol';
import { SecurityPoolReporterLedger } from '../reporting/SecurityPoolReporterLedger.sol';
import { SecurityPoolQuestionMap } from '../commitments/SecurityPoolQuestionMap.sol';
import { SecurityPoolRepairAuction } from '../repair/SecurityPoolRepairAuction.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from '../../interfaces/ISecurityPoolForkCoordinator.sol';
import { Math } from '../../openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';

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
	bool private entered;
	/// @dev Security pool time is the one clock reporting, settlement and finality use. The origin's equals
	/// native time. Every universe's clock stops at its native fork. A child starts at its parent's
	/// clock at that fork (`inheritedTime`) and stays there until its branch activates; activation
	/// resumes it one second past `inheritedTime`, so a deadline equal to `inheritedTime` (the
	/// question the parent forked on) is already past from the branch's first block.
	struct UniverseClock {
		uint48 inheritedTime;
		uint48 activatedAt;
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
		return ISecurityPool(SecurityPoolForkCoordinatorBindings.read().securityPool);
	}
	function zoltar() public view returns (Zoltar) {
		return Zoltar(SecurityPoolForkCoordinatorBindings.read().zoltar);
	}
	function originUniverseId() public view returns (uint248) {
		return SecurityPoolForkCoordinatorBindings.read().originUniverseId;
	}
	modifier nonReentrant() {
		require(!entered, 'Fork operation active');
		entered = true;
		_;
		entered = false;
	}

	/// @notice Marks the origin universe's clock operational once the security pool is set up.
	function activateOrigin() external {
		require(msg.sender == address(securityPool()), 'Origin activation unavailable');
		clocks[originUniverseId()].ready = true;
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
		// The origin's activation time is zero; a child's is when its branch activated.
		return Math.max(forkTime, clock.activatedAt) + FORK_CHOICE_TIME;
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
	/// @notice The security pool clock used for settlement, reporting and finality.
	function securityPoolTime(uint248 universeId) public view returns (uint48) {
		uint256 forkTime = zoltar().getForkTime(universeId);
		return
			_securityPoolTimeAt(universeId, forkTime == 0 ? block.timestamp : Math.min(forkTime, block.timestamp), true);
	}
	/// @notice The clock's value at this universe's native fork, where it stops.
	function forkSecurityPoolTime(uint248 universeId) external view returns (uint48) {
		uint256 forkTime = zoltar().getForkTime(universeId);
		require(forkTime != 0, 'Universe has not forked');
		return _securityPoolTimeAt(universeId, forkTime, true);
	}
	/// @notice Converts a native timestamp the protocol records in native time (price validity, fee checkpoints).
	/// A native time before a branch's activation maps to its inherited time.
	function securityPoolTimeForNative(uint248 universeId, uint48 timestamp) external view returns (uint48) {
		return _securityPoolTimeAt(universeId, timestamp, false);
	}
	/// @notice Display only: the native time at which an operational, unforked universe's clock reaches
	/// `timestamp`, the inverse of `securityPoolTimeForNative`. An active branch maps linearly, so a time before its
	/// inherited time, such as an inherited game's start, maps to the matching earlier native time. A branch still in
	/// preparation reads its inherited time until its earliest activation, so earlier times map there.
	/// Protocol decisions never read this.
	function nativeTimeForSecurityPoolTime(uint248 universeId, uint48 timestamp) external view returns (uint48) {
		UniverseClock memory clock = _knownClock(universeId);
		if (universeId == originUniverseId()) return timestamp;
		// An active branch's base, the native second before activation, is after its parent universe's fork, whose
		// security pool time it inherited, so `base - inheritedTime` cannot underflow.
		uint256 base = clock.ready ? clock.activatedAt - 1 : _recapitalizationDeadline(branches[universeId].parent);
		uint256 wall = !clock.ready && timestamp <= clock.inheritedTime ? base : base - clock.inheritedTime + timestamp;
		require(wall <= type(uint48).max, 'Native clock exhausted');
		return uint48(wall);
	}
	/// @dev `atActivation` reads a native time before an operational branch's activation (a native fork that
	/// preceded it) as its first second; otherwise such a time maps to the inherited time.
	function _securityPoolTimeAt(uint248 universeId, uint256 wall, bool atActivation) private view returns (uint48) {
		UniverseClock memory clock = _knownClock(universeId);
		uint256 time;
		if (universeId == originUniverseId()) time = wall;
		else if (!clock.ready || (wall < clock.activatedAt && !atActivation)) time = clock.inheritedTime;
		else time = clock.inheritedTime + 1 + (wall > clock.activatedAt ? wall - clock.activatedAt : 0);
		require(time <= type(uint48).max, 'Security pool clock exhausted');
		return uint48(time);
	}
	/// @dev The origin's clock exists once it is ready; a child's once its branch is prepared.
	function _knownClock(uint248 universeId) private view returns (UniverseClock memory clock) {
		clock = clocks[universeId];
		require(clock.ready || branches[universeId].prepared, 'Unknown security pool universe');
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
		return fixer == 0 ? 0 : clocks[uint248(fixer - 1)].inheritedTime;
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
		(fork.cash, fork.units) = securityPool().settlement().sealUniverse(universeId, _securityPoolTimeAt(universeId, forkTime, true));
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
		// Every caller froze the parent first, so its fork schedule exists; the child's preparation clock reads it.
		clocks[child].inheritedTime = _securityPoolTimeAt(parent, zoltar().getForkTime(parent), true);
		branch.parent = parent;
		branch.outcome = outcome;
		branch.prepared = true;
		securityPool().prepareForkChild(parent, outcome);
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
			SecurityPoolRepairAuction(SecurityPoolBoundClones.create(pool.repairAuctionImplementation(), SecurityPoolRepairAuctionBindings.encode(SecurityPoolRepairAuctionBindings.Config({forkAuthority: address(this), securityPool: address(pool), universeId: child, closesAt: closesAt, inventoryAttoRep: inventoryAttoRep, shortfallAttoEth: shortfallAttoEth, capital: address(capital), collateralToken: address(pool.collateralToken()), minimumLotAttoEth: pool.minimumCommitmentAttoEth(), securityMultiplierBps: multiplier, repGrid: SecurityPoolUtils.repairRepGrid(multiplier)}))));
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
		clocks[child].activatedAt = CheckedCast.toUint48(block.timestamp);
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
			// The fork decided this question here; activation starts the clock past this deadline.
			finalAfter = clocks[child].inheritedTime;
		}
		// The fee clock follows the security pool clock, which reads `inheritedTime + 1` at activation.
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
