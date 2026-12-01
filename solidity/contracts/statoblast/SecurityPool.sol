// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { Constants } from '../Constants.sol';
import { CheckedCast } from '../CheckedCast.sol';

import { IQuestionLedger, ISecurityPoolFactory } from './interfaces/IQuestionLedger.sol';
import { ISecurityPoolQuestionAdmissionPolicy } from './interfaces/ISecurityPoolQuestionAdmissionPolicy.sol';
import { ISecurityPoolSettlement } from './interfaces/ISecurityPoolSettlement.sol';
import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { Zoltar } from '../Zoltar.sol';
import { SecurityPoolCapitalLedger } from './SecurityPoolCapitalLedger.sol';
import { ICapitalFeeStreams } from './interfaces/ICapitalAccounting.sol';
import { SecurityPoolSettlement } from './SecurityPoolSettlement.sol';
import { SecurityPoolReporterLedger } from './SecurityPoolReporterLedger.sol';
import { SecurityPoolPurchase } from './SecurityPoolPurchase.sol';
import { SecurityPoolServices } from './SecurityPoolServices.sol';
import {
	SecurityPoolCapitalLedgerDeployer,
	SecurityPoolCommitmentIndexDeployer,
	SecurityPoolCapitalFeeStreamsDeployer,
	SecurityPoolSettlementBookDeployer,
	SecurityPoolSettlementDeployer,
	SecurityPoolServicesDeployer,
	SecurityPoolReporterLedgerDeployer
} from './SecurityPoolModuleDeployers.sol';
import { Math } from './openOracle/openzeppelin/contracts/utils/math/Math.sol';
import { SecurityPoolUtils } from './SecurityPoolUtils.sol';

interface ISecurityPoolForkCoordinator {
	function initialize(uint248 origin) external;
	function activateOrigin(uint248 origin) external;
	function clocks(uint248 universeId) external view returns (uint48, uint48, bool, bool);
	function isReady(uint248 universeId) external view returns (bool);
	function isPriceReportingOpen(uint248 universeId) external view returns (bool);
	function repairAuctionExposure(uint248 universeId) external view returns (uint256 commitment, uint256 rep);
	function securityPoolTime(uint248 universeId) external view returns (uint48);
	function forkSecurityPoolTime(uint248 universeId) external view returns (uint48);
	function nativeTimeForSecurityPoolTime(uint248 universeId, uint48 timestamp) external view returns (uint48);
	function securityPoolTimeForNative(uint248 universeId, uint48 timestamp) external view returns (uint48);
	function ensureReady(uint248 universeId) external;
	function freeze(uint248 universeId) external;
	function inheritedFixedOutcome(uint248 universeId, uint256 questionId) external view returns (bool, uint256);
}
interface ISecurityPoolRepairAuctionDeployer {
	function create(address authority, address securityPool, uint248 child, uint256 close, uint256 inventory, uint256 shortfall) external returns (address);
}
interface ISecurityPoolForkCoordinatorDeployer {
	function create(address authority, Zoltar zoltar) external returns (address);
}
interface ISecurityPoolReporterIdentity {
	function questionLedger() external view returns (IQuestionLedger);
	function forkContinuation() external view returns (bool);
	function forkCarrySnapshotInitialized() external view returns (bool);
}

/// @notice Shared REP custody and aggregate settlement with personal vault commitments.
contract SecurityPool is ISecurityPoolSettlement {
	using SafeERC20Ops for IERC20;
	struct OriginConfig {
		IERC20 collateralToken;
		uint256 minimumReportCollateral;
		uint248 universeId;
		uint256 securityMultiplierBps;
		uint256 reportPriorityFeeAttoEthPerGas;
	}
	struct EconomicsConfig {
		uint256 purchaseFeeBps;
		uint256 annualFeeBps;
		uint256 minimumPurchaseFeeAttoEth;
		uint256 minimumCommitmentAttoEth;
		uint256 minimumOutcomeRate;
		uint48 rewardVestingSeconds;
	}
	struct Deployers {
		SecurityPoolCapitalLedgerDeployer capital;
		SecurityPoolCommitmentIndexDeployer commitments;
		SecurityPoolCapitalFeeStreamsDeployer fees;
		SecurityPoolSettlementBookDeployer books;
		SecurityPoolSettlementDeployer settlement;
		SecurityPoolReporterLedgerDeployer reporters;
		ISecurityPoolForkCoordinatorDeployer forks;
		SecurityPoolServicesDeployer services;
		ISecurityPoolRepairAuctionDeployer repairAuctions;
	}
	/// @dev The deployers used after construction. Services is created in the constructor and the
	/// repair auction deployer is the `repairAuctionDeployer` immutable.
	struct LaterDeployers {
		SecurityPoolCapitalLedgerDeployer capital;
		SecurityPoolCommitmentIndexDeployer commitments;
		SecurityPoolCapitalFeeStreamsDeployer fees;
		SecurityPoolSettlementBookDeployer books;
		SecurityPoolSettlementDeployer settlement;
		SecurityPoolReporterLedgerDeployer reporters;
		ISecurityPoolForkCoordinatorDeployer forks;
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
	uint256 public immutable purchaseFeeBps;
	uint256 public immutable annualFeeBps;
	uint256 public immutable minimumPurchaseFeeAttoEth;
	uint256 public immutable minimumCommitmentAttoEth;
	uint256 public immutable minimumOutcomeRate;
	uint48 private constant MAXIMUM_REWARD_VESTING_SECONDS = 3650 days;
	uint48 public immutable rewardVestingSeconds;
	ISecurityPoolRepairAuctionDeployer public immutable repairAuctionDeployer;
	SecurityPoolPurchase public immutable quoteHelper;
	SecurityPoolServices public immutable services;
	SecurityPoolSettlement public settlement;
	SecurityPoolReporterLedger public reporters;
	address public forkController;
	// setupStage names the next operation; completion is terminal and idempotent.
	uint8 private constant SETUP_SETTLEMENT = 0;
	uint8 private constant SETUP_REPORTERS_AND_FORKS = 1;
	uint8 private constant SETUP_CAPITAL = 2;
	uint8 private constant SETUP_PRICE_FEED = 3;
	uint8 private constant SETUP_COMPLETE = 4;
	uint8 public setupStage;
	LaterDeployers private deployers;
	SecurityPoolCapitalLedger public capitalImplementation;
	mapping(uint248 => SecurityPoolCapitalLedger) public capitalLedger;
	mapping(uint256 => bytes32) public questionOriginIds;
	mapping(address => bool) public registeredLedgers;
	uint256[] private questions;
	bool private entered;

	event QuestionRegistered(uint256 indexed questionId, bytes32 indexed originId, IQuestionLedger indexed pool);
	event CompleteSetsFunded(uint248 indexed universeId, uint256 indexed questionId, address indexed recipient, uint256 cashAttoEth, uint256 shares, uint256 purchaseFeeAttoEth);
	event UniversePrepared(uint248 indexed universeId, address capitalLedger);
	event SetupAdvanced(uint8 stage);

	/// @dev The canonical factory supplies itself and its pinned module deployers as
	/// the leading arguments; the creator chooses only the configuration that follows.
	constructor(ISecurityPoolFactory _factory, Deployers memory deployment, OriginConfig memory origin, uint256 horizon, ISecurityPoolQuestionAdmissionPolicy admission, EconomicsConfig memory config) {
		require(address(admission).code.length != 0, 'Admission policy has no code');
		require(config.minimumPurchaseFeeAttoEth <= type(uint128).max, 'Minimum purchase fee exceeds fee stream capacity');
		require(config.purchaseFeeBps <= 10_000 && config.annualFeeBps <= 10_000 && config.minimumCommitmentAttoEth > 0, 'Invalid security pool economics');
		require(address(deployment.repairAuctions).code.length != 0, 'Auction deployer has no code');
		require(config.minimumOutcomeRate > 0 && config.minimumOutcomeRate <= 1e18, 'Invalid minimum exchange rate');
		require(address(deployment.capital).code.length != 0 && address(deployment.commitments).code.length != 0 && address(deployment.fees).code.length != 0 && address(deployment.books).code.length != 0 && address(deployment.settlement).code.length != 0 && address(deployment.reporters).code.length != 0 && address(deployment.forks).code.length != 0 && address(deployment.services).code.length != 0, 'Security pool deployer has no code');
		// A fee stream ends one vesting duration after its funding time and must fit the uint48 clock.
		require(config.rewardVestingSeconds >= 1 days && config.rewardVestingSeconds <= MAXIMUM_REWARD_VESTING_SECONDS && horizon > 0 && horizon <= type(uint48).max, 'Invalid security pool duration');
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
		purchaseFeeBps = config.purchaseFeeBps;
		annualFeeBps = config.annualFeeBps;
		minimumPurchaseFeeAttoEth = config.minimumPurchaseFeeAttoEth;
		minimumCommitmentAttoEth = config.minimumCommitmentAttoEth;
		minimumOutcomeRate = config.minimumOutcomeRate;
		rewardVestingSeconds = config.rewardVestingSeconds;
		repairAuctionDeployer = deployment.repairAuctions;
		deployers = LaterDeployers({capital: deployment.capital, commitments: deployment.commitments, fees: deployment.fees, books: deployment.books, settlement: deployment.settlement, reporters: deployment.reporters, forks: deployment.forks});
		quoteHelper = new SecurityPoolPurchase(address(this));
		services = deployment.services.create(address(this));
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
		require(msg.sender == forkController, 'Only fork coordinator');
		_;
	}
	/// @notice Advance one fixed setup stage without exceeding the transaction gas limit.
	/// No caller can change the constructor configuration or replace an existing module.
	function prepareNext() external nonReentrant {
		if (setupStage == SETUP_COMPLETE) return;
		require(zoltar.getForkTime(originUniverseId) == 0, 'Origin universe forked');
		if (setupStage == SETUP_SETTLEMENT) {
			settlement = deployers.settlement.create(address(this));
			settlement.initialize(deployers.books.create(address(settlement), minimumOutcomeRate));
			settlement.authorizeServices(address(services));
			settlement.registerUniverse(originUniverseId, CheckedCast.toUint48(block.timestamp));
			services.registerUniverse(originUniverseId);
		} else if (setupStage == SETUP_REPORTERS_AND_FORKS) {
			reporters = deployers.reporters.create(address(this), zoltar);
			reporters.registerUniverse(originUniverseId);
			forkController = deployers.forks.create(address(this), zoltar);
			ISecurityPoolForkCoordinator(forkController).initialize(originUniverseId);
		} else if (setupStage == SETUP_CAPITAL) {
			capitalImplementation = deployers.capital.createImplementation(zoltar, statoblastSecurityMultiplierBps, minimumCommitmentAttoEth, deployers.fees);
			_createCapital(originUniverseId);
		} else if (setupStage == SETUP_PRICE_FEED) {
			factory.initializeSecurityPoolPriceFeed(originUniverseId, initialReportPriorityFeeAttoEthPerGas);
			ISecurityPoolForkCoordinator(forkController).activateOrigin(originUniverseId);
		}
		setupStage++;
		emit SetupAdvanced(setupStage);
	}
	function reporterLedger(uint248) external view returns (address) {
		return address(reporters);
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
	function getQuestionLedger(uint256 questionId, uint248 universeId) public view returns (IQuestionLedger pool) {
		bytes32 origin = questionOriginIds[questionId];
		require(origin != bytes32(0), 'Question not registered');
		pool = factory.getQuestionLedger(origin, universeId);
		require(address(pool) != address(0), 'Question pool unavailable');
	}
	function priceFeed(uint248 universeId) external view returns (address) {
		return factory.sharedPriceFeeds(address(this), universeId);
	}
	function oracleExposure(uint248 universeId) external view returns (uint256) {
		(, uint256 commitment, ) = capitalLedger[universeId].totals();
		(uint256 repairAuctionCommitment, ) = ISecurityPoolForkCoordinator(forkController).repairAuctionExposure(universeId);
		return Math.max(Math.max(commitment, repairAuctionCommitment), capitalLedger[universeId].demandAttoEth());
	}
	function oracleRepExposure(uint248 universeId) external view returns (uint256 rep) {
		(, rep) = ISecurityPoolForkCoordinator(forkController).repairAuctionExposure(universeId);
		(uint256 pledged, , ) = capitalLedger[universeId].totals();
		rep += pledged;
	}
	function availableMintCapacity(uint248 universeId) external view returns (uint256) {
		return quoteHelper.availableMintCapacity(universeId);
	}
	function clocks(uint248 universeId) external view returns (uint48, uint48, bool, bool) {
		return ISecurityPoolForkCoordinator(forkController).clocks(universeId);
	}
	function isPriceReportingOpen(uint248 universeId) external view returns (bool) {
		return ISecurityPoolForkCoordinator(forkController).isPriceReportingOpen(universeId);
	}
	function securityPoolTime(uint248 universeId) public view returns (uint48) {
		return ISecurityPoolForkCoordinator(forkController).securityPoolTime(universeId);
	}
	function forkSecurityPoolTime(uint248 universeId) external view returns (uint48) {
		return ISecurityPoolForkCoordinator(forkController).forkSecurityPoolTime(universeId);
	}
	function nativeTimeForSecurityPoolTime(uint248 universeId, uint48 timestamp) external view returns (uint48) {
		return ISecurityPoolForkCoordinator(forkController).nativeTimeForSecurityPoolTime(universeId, timestamp);
	}
	function securityPoolTimeForNative(uint248 universeId, uint48 timestamp) external view returns (uint48) {
		return ISecurityPoolForkCoordinator(forkController).securityPoolTimeForNative(universeId, timestamp);
	}
	function sourceGame(uint248 universeId, uint256 questionId) external view returns (address) {
		(SecurityPoolReporterLedger.Question memory question, ) = reporters.question(universeId, questionId);
		return question.sourceGame;
	}
	function inheritedFixedOutcome(uint248 universeId, uint256 questionId) external view returns (bool fixedOutcome, uint256 outcome) {
		return ISecurityPoolForkCoordinator(forkController).inheritedFixedOutcome(universeId, questionId);
	}
	function prepareForkChild(uint248 parent, uint256 outcome) external onlyForkController returns (SecurityPoolCapitalLedger capital) {
		uint248 child = zoltar.getChildUniverseId(parent, outcome);
		require(address(capitalLedger[child]) == address(0), 'Child already prepared');
		if (address(zoltar.getRepToken(child)) == address(0)) zoltar.deployChild(parent, outcome);
		capital = _createCapital(child);
		capital.beginForkImport();
	}
	function activateForkChild(uint248 child) external onlyForkController {
		factory.initializeSecurityPoolPriceFeedForUniverse(child);
		if (zoltar.getForkTime(child) == 0 && capitalLedger[child].isPriceValid()) services.activateFees(child);
	}
	function addQuestion(uint256 questionId) public returns (IQuestionLedger pool) {
		require(setupStage == SETUP_COMPLETE, 'Security pool setup incomplete');
		_requireAdmitted(questionId);
		bytes32 origin = questionOriginIds[questionId];
		if (origin != bytes32(0)) return factory.getQuestionLedger(origin, originUniverseId);
		require(zoltar.getForkTime(originUniverseId) == 0, 'Origin universe forked');
		origin = factory.getQuestionOriginId(address(this), originUniverseId, questionId, statoblastSecurityMultiplierBps, initialReportPriorityFeeAttoEthPerGas);
		pool = factory.deploySecurityPoolQuestionLedger(originUniverseId, questionId, statoblastSecurityMultiplierBps, initialReportPriorityFeeAttoEthPerGas);
		uint256 end = pool.questionData().getQuestionEndDate(questionId);
		require(end > block.timestamp && end - block.timestamp <= maximumQuestionHorizonSeconds, 'Question outside security pool horizon');
		questionOriginIds[questionId] = origin;
		questions.push(questionId);
		_registerPool(pool);
		emit QuestionRegistered(questionId, origin, pool);
	}
	function _requireAdmitted(uint256 questionId) private view {
		require(questionAdmissionPolicy.isQuestionAllowed(address(this), originUniverseId, questionId), 'Question rejected by admission policy');
	}
	function _registerPool(IQuestionLedger pool) private {
		require(factory.securityPoolOf(pool) == address(this), 'Pool belongs to another security pool');
		// A factory-deployed ledger's universe and question are immutable.
		uint248 universeId = pool.universeId();
		uint256 questionId = pool.questionId();
		require(address(getQuestionLedger(questionId, universeId)) == address(pool), 'Pool is not canonical');
		if (registeredLedgers[address(pool)]) return;
		registeredLedgers[address(pool)] = true;
		settlement.registerQuestion(address(pool), universeId, questionId);
		pool.setSecurityPoolCustody(address(capitalLedger[universeId]));
	}
	function registerChildQuestionLedger(IQuestionLedger pool) external {
		ISecurityPoolForkCoordinator(forkController).ensureReady(pool.universeId());
		_registerPool(pool);
	}
	function prepareQuestionUniverse(uint248 universeId) external {
		ISecurityPoolForkCoordinator(forkController).ensureReady(universeId);
	}
	function _pool(address caller) private view returns (IQuestionLedger pool) {
		require(registeredLedgers[caller], 'Unknown question callback');
		return IQuestionLedger(payable(caller));
	}
	function purchaseFee(uint256 mintAttoEth) public view returns (uint256) {
		return quoteHelper.purchaseFee(mintAttoEth);
	}
	function purchaseQuote(uint248 universeId, uint256 questionId, uint256 mintAttoEth) external view returns (uint256 fee, uint256 premium) {
		return quoteHelper.purchaseQuote(universeId, questionId, mintAttoEth);
	}
	function quoteMintRecoveryRep(uint248 universeId, uint256 questionId, uint256 mintAttoEth) external view returns (uint256) {
		return quoteHelper.quoteMintRecoveryRep(universeId, questionId, mintAttoEth);
	}
	function createCompleteSet(uint248 universeId, uint256 questionId, uint256 mintAttoEth, address recipient, uint256 minimumShares, uint256 maximumFee) external nonReentrant returns (uint256) {
		return _purchase(universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee, 0);
	}
	/// @notice Buy into inherited recovery claims with an explicit REP spending limit.
	function createCompleteSetWithRecoveryRep(uint248 universeId, uint256 questionId, uint256 mintAttoEth, address recipient, uint256 minimumShares, uint256 maximumFee, uint256 maximumRecoveryAttoRep) external nonReentrant returns (uint256) {
		return
			_purchase(universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee, maximumRecoveryAttoRep);
	}
	function _purchase(uint248 universeId, uint256 questionId, uint256 mintAttoEth, address recipient, uint256 minimumShares, uint256 maximumFee, uint256 maximumRecoveryAttoRep) private returns (uint256 minted) {
		uint256 fee;
		(minted, fee) = services.purchase(msg.sender, universeId, questionId, mintAttoEth, recipient, minimumShares, maximumFee, maximumRecoveryAttoRep);
		emit CompleteSetsFunded(universeId, questionId, recipient, mintAttoEth, minted, fee);
	}
	function prepareServicePurchase(uint248 universeId, uint256 questionId) external onlyServices returns (IQuestionLedger pool) {
		require(setupStage == SETUP_COMPLETE, 'Security pool setup incomplete');
		ISecurityPoolForkCoordinator(forkController).ensureReady(universeId);
		if (universeId != originUniverseId) _requireAdmitted(questionId);
		pool = universeId == originUniverseId ? addQuestion(questionId) : getQuestionLedger(questionId, universeId);
	}

	/// @dev The root authenticates ledger identity; Services owns purchase authorization.
	function mintQuestionSettlement(uint256 cash) external returns (uint256, uint256, uint256) {
		IQuestionLedger pool = _pool(msg.sender);
		return services.mintQuestionSettlement(pool, cash);
	}
	function redeemQuestionSettlement(address recipient, uint256 burnedShares) external returns (uint256, uint256, uint256) {
		return services.redeemQuestionSettlement(_pool(msg.sender), recipient, burnedShares);
	}
	function checkpointQuestionSettlement() external returns (uint256, uint256, uint48) {
		return services.checkpointQuestionSettlement(_pool(msg.sender), false);
	}
	function refreshQuestionSettlement() external returns (uint256, uint256, uint48) {
		return services.checkpointQuestionSettlement(_pool(msg.sender), true);
	}
	function quoteQuestionSettlement(address pool, uint256 shares) external view returns (uint256) {
		uint248 universeId = _pool(pool).universeId();
		return settlement.quoteRedemptionAt(pool, shares, securityPoolTime(universeId));
	}
	function quoteQuestionRecoveryRep(address pool, uint256 shares) external view returns (uint256) {
		_pool(pool);
		return settlement.quoteRecoveryRep(pool, shares);
	}
	function quoteQuestionMint(address pool, uint256 cash) external view returns (uint256) {
		_pool(pool);
		return settlement.quoteMint(pool, cash);
	}
	function onSharedPriceAccepted(uint248 universeId, uint256 price, uint48 validUntil) external {
		require(msg.sender == factory.sharedPriceFeeds(address(this), universeId), 'Only canonical shared feed');
		require(ISecurityPoolForkCoordinator(forkController).isPriceReportingOpen(universeId), 'Security pool reporting window closed');
		capitalLedger[universeId].acceptPrice(price, validUntil);
		if (ISecurityPoolForkCoordinator(forkController).isReady(universeId)) services.activateFees(universeId);
	}
	function onQuestionRepIncome(uint256 amountAttoRep) external {
		IQuestionLedger pool = _pool(msg.sender);
		IERC20 token = IERC20(address(pool.repToken()));
		SecurityPoolCapitalLedger capital = capitalLedger[pool.universeId()];
		token.safeApprove(address(capital), amountAttoRep);
		capital.fundVestedFees(0, amountAttoRep);
	}
	function registerReporterGame(address game) external {
		ISecurityPoolReporterIdentity identity = ISecurityPoolReporterIdentity(game);
		IQuestionLedger pool = identity.questionLedger();
		_pool(address(pool));
		require(address(pool.escalationGame()) == game, 'Reporter game is not canonical');
		// Until every carried outcome is installed, the parent's game must remain
		// the authoritative source for the next permissionless materialization step.
		require(!identity.forkContinuation() || identity.forkCarrySnapshotInitialized(), 'Reporter fork snapshot incomplete');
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
		ISecurityPoolForkCoordinator(forkController).freeze(pool.universeId());
	}
	/// @dev `payer` funds any fork admission shortfall; only the canonical forker supplies it, as its own caller.
	function forkWithReporterQuestion(IQuestionLedger pool, address payer) external {
		_pool(address(pool));
		require(msg.sender == pool.questionForker(), 'Only canonical native forker');
		require(pool.escalationGame().canTriggerOwnFork(), 'Reporter game cannot fork');
		reporters.triggerFork(pool.universeId(), pool.questionId(), payer);
		ISecurityPoolForkCoordinator(forkController).freeze(pool.universeId());
	}
	function _createCapital(uint248 universeId) private returns (SecurityPoolCapitalLedger capital) {
		capital = deployers.capital.create(capitalImplementation, universeId);
		capital.initialize(deployers.commitments.create(address(capital)), ICapitalFeeStreams(address(deployers.fees.create(address(capital), CheckedCast.toUint48(block.timestamp), rewardVestingSeconds))), forkController, address(services));
		capitalLedger[universeId] = capital;
		emit UniversePrepared(universeId, address(capital));
	}
}
