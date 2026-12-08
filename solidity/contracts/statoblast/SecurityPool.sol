// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Constants } from '../Constants.sol';
import { CheckedCast } from '../CheckedCast.sol';

import { IQuestionLedger, ISecurityPoolFactory } from './interfaces/IQuestionLedger.sol';
import { ISecurityPoolQuestionAdmissionPolicy } from './interfaces/ISecurityPoolQuestionAdmissionPolicy.sol';
import { ISecurityPool } from './interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from './interfaces/ISecurityPoolForkCoordinator.sol';
import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { Zoltar } from '../Zoltar.sol';
import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { ICapitalFeeStreams } from './interfaces/ICapitalAccounting.sol';
import { SecurityPoolCommitmentIndex } from './SecurityPoolCommitmentIndex.sol';
import { SecurityPoolSettlement } from './SecurityPoolSettlement.sol';
import { SecurityPoolSettlementBook } from './SecurityPoolSettlementBook.sol';
import { SecurityPoolReporterLedger } from './SecurityPoolReporterLedger.sol';
import { SecurityPoolServices } from './SecurityPoolServices.sol';
import { SecurityPoolBoundClones } from './SecurityPoolBoundClones.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { SecurityPoolUtils } from './SecurityPoolUtils.sol';

interface ISecurityPoolReporterIdentity {
	function questionLedger() external view returns (IQuestionLedger);
	function forkContinuation() external view returns (bool);
	function forkCarryInitialized() external view returns (bool);
}

/// @notice Shared REP custody and aggregate settlement with personal vault commitments.
contract SecurityPool is ISecurityPool {
	using SafeERC20Ops for IERC20;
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
	/// its fee vests over, so above the minimum purchase fee neither one pays providers faster than the holding rate.
	struct EconomicsConfig {
		uint256 annualFeeBps;
		uint256 minimumPurchaseFeeAttoEth;
		uint256 minimumCommitmentAttoEth;
		uint256 minimumOutcomeRate;
		uint48 purchaseFeePeriod;
		uint48 resolutionFeePeriod;
	}
	/// @dev Shared implementations, each deployed once with the factory. Every security pool
	/// module is a clone of one of them with the pool's own bindings appended to its code.
	struct Modules {
		address capital;
		address capitalLifecycle;
		address capitalRepairAuction;
		address commitments;
		address fees;
		address books;
		address settlement;
		address reporters;
		address forks;
		address services;
		address repairAuction;
	}
	ISecurityPoolFactory public immutable factory;

	Zoltar public immutable zoltar;
	uint248 public immutable originUniverseId;
	ISecurityPoolQuestionAdmissionPolicy public immutable questionAdmissionPolicy;
	uint256 public immutable statoblastSecurityMultiplierBps;
	IERC20 public immutable collateralToken;
	uint256 public immutable minimumReportCollateral;
	uint256 public immutable initialReportPriorityFeeAttoEthPerGas;
	uint256 public immutable maximumQuestionHorizonSeconds;
	uint256 public immutable annualFeeBps;
	uint256 public immutable minimumPurchaseFeeAttoEth;
	uint256 public immutable minimumCommitmentAttoEth;
	uint256 public immutable minimumOutcomeRate;
	uint48 private constant MINIMUM_PURCHASE_FEE_PERIOD = 1 days;
	/// @dev An undisputed report resolves after the activation delay, so the resolution fee covers at least that.
	uint48 private constant MINIMUM_RESOLUTION_FEE_PERIOD = Constants.FORK_RESPONSE_DELAY;
	uint48 private constant MAXIMUM_FEE_PERIOD = 30 days;
	/// @dev Settlement scales raw collateral by 1e9 and bounds question principal below 2^128.
	/// Collateral with 6 to 18 decimals keeps that bound above any realistic question size and
	/// keeps one raw unit of rounding negligible.
	uint256 private constant MINIMUM_COLLATERAL_DECIMALS = 6;
	uint256 private constant MAXIMUM_COLLATERAL_DECIMALS = 18;
	/// @dev Fees can lower a question's value per share only to the minimum outcome rate, so
	/// principal per unit of new cash grows by at most 1e18 / rate. Flooring the rate at 0.001
	/// keeps the principal bound at least 1e-3 of its fresh-book size.
	uint256 private constant MINIMUM_OUTCOME_RATE = 1e15;
	uint48 public immutable purchaseFeePeriod;
	uint48 public immutable resolutionFeePeriod;
	address public immutable repairAuctionImplementation;
	SecurityPoolServices public immutable services;
	SecurityPoolSettlement public immutable settlement;
	SecurityPoolReporterLedger public immutable reporters;
	ISecurityPoolForkCoordinator public immutable forkController;
	// Implementations of the modules each fork child's capital ledger is cloned from.
	address private immutable capitalImplementation;
	address private immutable capitalLifecycleDelegate;
	address private immutable capitalRepairAuctionDelegate;
	address private immutable commitmentIndexImplementation;
	address private immutable feeStreamsImplementation;
	mapping(uint248 => SecurityPoolCapitalLedger) public capitalLedger;
	uint256[] private questions;
	bool private entered;

	event QuestionRegistered(uint256 indexed questionId, IQuestionLedger indexed pool);
	event CompleteSetsFunded(uint248 indexed universeId, uint256 indexed questionId, address indexed recipient, uint256 cashAttoEth, uint256 shares, uint256 purchaseFeeAttoEth);
	event UniversePrepared(uint248 indexed universeId, address capitalLedger);

	/// @dev The canonical factory supplies itself and its pinned module implementations as
	/// the leading arguments; the creator chooses only the configuration that follows.
	/// The constructor creates and initializes every module except the shared price feed,
	/// whose bindings read this pool's configuration; `initialize` completes setup.
	constructor(ISecurityPoolFactory _factory, Modules memory deployment, OriginConfig memory origin, uint256 horizon, ISecurityPoolQuestionAdmissionPolicy admission, EconomicsConfig memory config) {
		require(address(admission).code.length != 0, 'Admission policy has no code');
		require(config.minimumPurchaseFeeAttoEth <= type(uint128).max, 'Minimum purchase fee exceeds fee stream capacity');
		require(config.annualFeeBps <= 10_000 && config.minimumCommitmentAttoEth > 0, 'Invalid security pool economics');
		require(config.minimumOutcomeRate >= MINIMUM_OUTCOME_RATE && config.minimumOutcomeRate <= 1e18, 'Invalid minimum exchange rate');
		require(deployment.capital.code.length != 0 && deployment.capitalLifecycle.code.length != 0 && deployment.capitalRepairAuction.code.length != 0 && deployment.commitments.code.length != 0 && deployment.fees.code.length != 0 && deployment.books.code.length != 0 && deployment.settlement.code.length != 0 && deployment.reporters.code.length != 0 && deployment.forks.code.length != 0 && deployment.services.code.length != 0 && deployment.repairAuction.code.length != 0, 'Security pool module has no code');
		require(config.purchaseFeePeriod >= MINIMUM_PURCHASE_FEE_PERIOD && config.purchaseFeePeriod <= MAXIMUM_FEE_PERIOD, 'Invalid purchase fee period');
		require(config.resolutionFeePeriod >= MINIMUM_RESOLUTION_FEE_PERIOD && config.resolutionFeePeriod <= MAXIMUM_FEE_PERIOD, 'Invalid resolution fee period');
		require(horizon > 0 && horizon <= type(uint48).max, 'Invalid security pool duration');
		require(origin.reportPriorityFeeAttoEthPerGas > 0, 'Initial priority fee zero');
		require(origin.reportPriorityFeeAttoEthPerGas <= _factory.maximumReportPriorityFeeAttoEthPerGas(), 'Initial report priority fee exceeds OpenOracle limits');
		require(origin.securityMultiplierBps >= SecurityPoolUtils.MINIMUM_SECURITY_MULTIPLIER_BPS, 'Multiplier must be at least 10500 BPS');
		require(origin.securityMultiplierBps <= uint256(Constants.MAX_ATTO_REP) * 10_000, 'Security multiplier exceeds REP supply');
		uint256 a = origin.securityMultiplierBps;
		uint256 b = 10_000;
		while (b != 0) (a, b) = (b, a % b);
		require(origin.securityMultiplierBps / a <= Constants.MAX_ATTO_REP, 'Repair grid exceeds REP supply');
		factory = _factory;
		zoltar = _factory.zoltar();
		originUniverseId = origin.universeId;
		require(address(zoltar.getRepToken(origin.universeId)) != address(0), 'Universe REP token missing');
		require(zoltar.getForkTime(origin.universeId) == 0, 'Origin universe forked');
		questionAdmissionPolicy = admission;
		maximumQuestionHorizonSeconds = horizon;
		statoblastSecurityMultiplierBps = origin.securityMultiplierBps;
		address token = address(origin.collateralToken);
		require(token.code.length != 0, 'Collateral token missing');
		// Canonical REP must remain distinct from collateral in every branch's oracle and custody accounting.
		require(token != address(zoltar.getRepToken(0)), 'REP cannot be security pool collateral');
		(bool hasDecimals, bytes memory encodedDecimals) = token.staticcall{gas: 30_000}(abi.encodeWithSignature('decimals()'));
		require(hasDecimals && encodedDecimals.length == 32, 'Collateral decimals unavailable');
		uint256 collateralDecimals = abi.decode(encodedDecimals, (uint256));
		require(collateralDecimals >= MINIMUM_COLLATERAL_DECIMALS && collateralDecimals <= MAXIMUM_COLLATERAL_DECIMALS, 'Collateral decimals out of range');
		(bool hasUniverse, bytes memory encodedUniverse) = token.staticcall{gas: 30_000}(abi.encodeWithSignature('universeId()'));
		if (hasUniverse && encodedUniverse.length == 32) {
			uint256 tokenUniverse = abi.decode(encodedUniverse, (uint256));
			require(tokenUniverse > type(uint248).max || token != address(zoltar.getRepToken(uint248(tokenUniverse))), 'REP cannot be security pool collateral');
		}
		require(origin.minimumReportCollateral > 0 && origin.minimumReportCollateral <= _factory.maximumReportCollateral(), 'Invalid report collateral floor');
		require(config.minimumCommitmentAttoEth <= 100 * (uint256(type(uint128).max) - origin.minimumReportCollateral), 'Minimum commitment exceeds report exposure');
		collateralToken = origin.collateralToken;
		minimumReportCollateral = origin.minimumReportCollateral;
		initialReportPriorityFeeAttoEthPerGas = origin.reportPriorityFeeAttoEthPerGas;
		annualFeeBps = config.annualFeeBps;
		minimumPurchaseFeeAttoEth = config.minimumPurchaseFeeAttoEth;
		minimumCommitmentAttoEth = config.minimumCommitmentAttoEth;
		minimumOutcomeRate = config.minimumOutcomeRate;
		purchaseFeePeriod = config.purchaseFeePeriod;
		resolutionFeePeriod = config.resolutionFeePeriod;
		repairAuctionImplementation = deployment.repairAuction;
		capitalImplementation = deployment.capital;
		capitalLifecycleDelegate = deployment.capitalLifecycle;
		capitalRepairAuctionDelegate = deployment.capitalRepairAuction;
		commitmentIndexImplementation = deployment.commitments;
		feeStreamsImplementation = deployment.fees;
		services = SecurityPoolServices(payable(SecurityPoolBoundClones.create(deployment.services, abi.encode(address(this)))));
		settlement = SecurityPoolSettlement(SecurityPoolBoundClones.create(deployment.settlement, abi.encode(address(this), token)));
		reporters = SecurityPoolReporterLedger(SecurityPoolBoundClones.create(deployment.reporters, abi.encode(address(this), zoltar)));
		forkController = ISecurityPoolForkCoordinator(SecurityPoolBoundClones.create(deployment.forks, abi.encode(address(this), zoltar, origin.universeId)));
		SecurityPoolSettlementBook book = SecurityPoolSettlementBook(SecurityPoolBoundClones.create(deployment.books, abi.encode(address(settlement), config.minimumOutcomeRate)));
		settlement.initialize(book, address(services), origin.universeId, CheckedCast.toUint48(block.timestamp));
		reporters.initialize(origin.universeId);
		_createCapital(origin.universeId);
	}

	modifier nonReentrant() {
		require(!entered, 'Security pool operation active');
		entered = true;
		_;
		entered = false;
	}
	modifier onlyServices() {
		require(msg.sender == address(services), 'Only security pool services');
		_;
	}
	modifier onlyForkController() {
		require(msg.sender == address(forkController), 'Only fork coordinator');
		_;
	}
	/// @notice Opens this pool's shared price feed namespace and activates the origin universe.
	/// @dev The factory calls this once, in the transaction that creates the pool, so no one
	/// can use or fund the pool before setup completes.
	function initialize() external {
		require(msg.sender == address(factory), 'Only security pool factory');
		require(!forkController.isReady(originUniverseId), 'Security pool initialized');
		factory.initializeSecurityPoolPriceFeed(originUniverseId, initialReportPriorityFeeAttoEthPerGas);
		forkController.activateOrigin();
	}
	function questionCount() external view returns (uint256) {
		return questions.length;
	}
	function getQuestions(uint256 start, uint256 count) external view returns (uint256[] memory page) {
		require(start <= questions.length, 'Invalid question page');
		count = Math.min(count, questions.length - start);
		page = new uint256[](count);
		for (uint256 i; i < count; i++) page[i] = questions[start + i];
	}
	/// @notice This pool's canonical ledger of `questionId` in `universeId`, from the factory's registry.
	function getQuestionLedger(uint256 questionId, uint248 universeId) public view returns (IQuestionLedger pool) {
		pool = factory.getQuestionLedger(address(this), questionId, universeId);
		if (address(pool) != address(0)) return pool;
		require(address(factory.getQuestionLedger(address(this), questionId, originUniverseId)) != address(0), 'Question not registered');
		revert('Question pool unavailable');
	}
	function priceFeed(uint248 universeId) external view returns (address) {
		return factory.sharedPriceFeeds(address(this), universeId);
	}
	function oracleExposure(uint248 universeId) external view returns (uint256) {
		(, uint256 commitment, ) = capitalLedger[universeId].totals();
		(uint256 repairAuctionCommitment, ) = forkController.repairAuctionExposure(universeId);
		return Math.max(Math.max(commitment, repairAuctionCommitment), capitalLedger[universeId].demandAttoEth());
	}
	function oracleRepExposure(uint248 universeId) external view returns (uint256 rep) {
		(, rep) = forkController.repairAuctionExposure(universeId);
		(uint256 pledged, , ) = capitalLedger[universeId].totals();
		rep += pledged;
	}
	function prepareForkChild(uint248 parent, uint256 outcome) external onlyForkController {
		uint248 child = zoltar.ensureChild(parent, outcome);
		require(address(capitalLedger[child]) == address(0), 'Child already prepared');
		_createCapital(child).beginForkImport();
	}
	function activateForkChild(uint248 child) external onlyForkController {
		factory.initializeSecurityPoolPriceFeedForUniverse(child);
		if (zoltar.getForkTime(child) == 0 && capitalLedger[child].isPriceValid()) services.activateFees(child);
	}
	function addQuestion(uint256 questionId) public returns (IQuestionLedger pool) {
		_requireAdmitted(questionId);
		pool = factory.getQuestionLedger(address(this), questionId, originUniverseId);
		if (address(pool) != address(0)) return pool;
		require(zoltar.getForkTime(originUniverseId) == 0, 'Origin universe forked');
		pool = factory.deploySecurityPoolQuestionLedger(originUniverseId, questionId, statoblastSecurityMultiplierBps, initialReportPriorityFeeAttoEthPerGas);
		// The factory rejects a question that has already ended.
		require(pool.questionData().getQuestionEndDate(questionId) - block.timestamp <= maximumQuestionHorizonSeconds, 'Question outside security pool horizon');
		questions.push(questionId);
		_registerPool(pool, originUniverseId, questionId);
		emit QuestionRegistered(questionId, pool);
	}
	function _requireAdmitted(uint256 questionId) private view {
		require(questionAdmissionPolicy.isQuestionAllowed(address(this), originUniverseId, questionId), 'Question rejected by admission policy');
	}
	/// @dev `pool` is the unregistered canonical ledger of `questionId` in `universeId`, created in this
	/// transaction. Settlement registers it before its first synchronization.
	function _registerPool(IQuestionLedger pool, uint248 universeId, uint256 questionId) private {
		settlement.registerQuestion(address(pool), universeId, questionId);
		pool.initializeSettlement();
	}
	function registerChildQuestionLedger(IQuestionLedger pool) external {
		uint248 universeId = pool.universeId();
		forkController.ensureReady(universeId);
		uint256 questionId = pool.questionId();
		require(address(getQuestionLedger(questionId, universeId)) == address(pool), 'Pool is not canonical');
		if (!_isRegistered(address(pool))) _registerPool(pool, universeId, questionId);
	}
	function prepareQuestionUniverse(uint248 universeId) external {
		forkController.ensureReady(universeId);
	}
	/// @dev Settlement's question registry holds exactly the ledgers `_registerPool` registered.
	function _isRegistered(address pool) private view returns (bool registered) {
		(, , registered) = settlement.questions(pool);
	}
	function _pool(address caller) private view returns (IQuestionLedger pool) {
		require(_isRegistered(caller), 'Unknown question callback');
		return IQuestionLedger(payable(caller));
	}
	function createCompleteSet(uint248 universeId, uint256 questionId, uint256 mintAttoEth, address recipient, uint256 minimumShares, uint256 maximumFee) external nonReentrant returns (uint256) {
		(uint256 minted, uint256 fee) = services.purchase(msg.sender, universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee);
		emit CompleteSetsFunded(universeId, questionId, recipient, mintAttoEth, minted, fee);
		return minted;
	}
	function prepareServicePurchase(uint248 universeId, uint256 questionId) external onlyServices returns (IQuestionLedger pool) {
		forkController.ensureReady(universeId);
		if (universeId != originUniverseId) _requireAdmitted(questionId);
		pool = universeId == originUniverseId ? addQuestion(questionId) : getQuestionLedger(questionId, universeId);
	}

	function registerReporterGame(address game) external {
		ISecurityPoolReporterIdentity identity = ISecurityPoolReporterIdentity(game);
		IQuestionLedger pool = identity.questionLedger();
		_pool(address(pool));
		require(address(pool.escalationGame()) == game, 'Reporter game is not canonical');
		// A continuation without its inherited carry must not replace the parent's game as reporter source.
		require(!identity.forkContinuation() || identity.forkCarryInitialized(), 'Reporter fork carry missing');
		reporters.registerGame(pool.universeId(), pool.questionId(), game);
	}
	function onQuestionFinalityChanged(uint48 nativeFinalAfter) external {
		IQuestionLedger pool = ISecurityPoolReporterIdentity(msg.sender).questionLedger();
		_pool(address(pool));
		require(address(pool.escalationGame()) == msg.sender, 'Finality caller is not canonical');
		services.onQuestionFinalityChanged(pool, nativeFinalAfter);
	}

	function freezeForFork() external {
		IQuestionLedger pool = _pool(msg.sender);
		forkController.freeze(pool.universeId());
	}
	/// @dev `payer` funds any fork admission shortfall; only the canonical forker supplies it, as its own caller.
	function forkWithReporterQuestion(IQuestionLedger pool, address payer) external {
		_pool(address(pool));
		require(msg.sender == pool.questionForker(), 'Only canonical native forker');
		require(pool.escalationGame().canTriggerOwnFork(), 'Reporter game cannot fork');
		uint248 universeId = pool.universeId();
		reporters.triggerFork(universeId, pool.questionId(), payer);
	}
	function _createCapital(uint248 universeId) private returns (SecurityPoolCapitalLedger capital) {
		address rep = address(zoltar.getRepToken(universeId));
		require(rep != address(0), 'Capital REP unavailable');
		capital = SecurityPoolCapitalLedger(SecurityPoolBoundClones.create(capitalImplementation, abi.encode(universeId, rep, address(this), zoltar, statoblastSecurityMultiplierBps, minimumCommitmentAttoEth, capitalLifecycleDelegate, capitalRepairAuctionDelegate)));
		bytes memory bindings = abi.encode(address(capital));
		capital.initialize(SecurityPoolCommitmentIndex(SecurityPoolBoundClones.create(commitmentIndexImplementation, bindings)), ICapitalFeeStreams(SecurityPoolBoundClones.create(feeStreamsImplementation, bindings)), purchaseFeePeriod, resolutionFeePeriod, address(forkController), address(services));
		capitalLedger[universeId] = capital;
		emit UniversePrepared(universeId, address(capital));
	}
}
