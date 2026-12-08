// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { ZoltarQuestionData } from '../../ZoltarQuestionData.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { IQuestionLedger, ISecurityPoolFactory, SystemState } from '../interfaces/IQuestionLedger.sol';
import { OpenOracle } from '../openOracle/OpenOracle.sol';
import { Zoltar } from '../../Zoltar.sol';
import { ShareTokenFactory } from './ShareTokenFactory.sol';
import { IShareToken } from '../interfaces/IShareToken.sol';
import { SharedPoolPriceFeed } from '../SharedPoolPriceFeed.sol';
import { EscalationGameFactory } from './EscalationGameFactory.sol';
import { IQuestionForker } from '../interfaces/IQuestionForker.sol';
import { QuestionLedger } from '../QuestionLedger.sol';
import { SecurityPoolUtils } from '../SecurityPoolUtils.sol';
import { CreationCodeStorage } from '../CreationCodeStorage.sol';
import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

contract SecurityPoolFactory is ISecurityPoolFactory {
	ShareTokenFactory immutable shareTokenFactory;
	/// @dev Every shared price feed is a clone of this implementation, which holds the oracle configuration.
	SharedPoolPriceFeed public immutable sharedPriceFeedImplementation;
	Zoltar public immutable override zoltar;
	ZoltarQuestionData immutable questionData;
	IQuestionForker immutable questionForker;
	/// @notice Every question ledger is a CREATE2 clone of this implementation, which this constructor deploys.
	QuestionLedger public immutable questionLedgerImplementation;
	QuestionLedgerDeployment[] private questionLedgerDeployments;
	// Every caller that configured a security pool namespace, in registration order.
	address[] private securityPools;
	// The question ledger registry: security pool -> question -> universe -> canonical ledger.
	// `_deployQuestionLedger` is its only writer, together with `securityPoolOf` and the ledger's share token.
	mapping(address => mapping(uint256 => mapping(uint248 => IQuestionLedger))) private questionLedgers;
	/// @notice The security pool of each canonical question ledger; zero for every other address.
	mapping(IQuestionLedger => address) public securityPoolOf;
	mapping(address => mapping(uint248 => address)) public sharedPriceFeeds;
	// Security pool namespace -> report priority fee fixed by its single setup call; zero until configured.
	mapping(address => uint256) private securityPoolPriorityFees;
	/// @notice Hash of the only security pool creation code this factory deploys.
	bytes32 public immutable securityPoolCreationCodeHash;
	// Shared module implementations every security pool clones for its origin and for each fork child,
	// in the security pool constructor's `Modules` order.
	address[11] private securityPoolModules;
	uint256 private constant SECURITY_POOL_CONFIGURATION_BYTES = 13 * 32;
	/// @notice Security pools this factory deployed from the canonical creation code.
	/// Only they can open a pool namespace, so every registered pool belongs to one.
	mapping(address => bool) public isSecurityPool;
	mapping(address => uint256) private securityPoolCreationCount;

	event DeployQuestionLedger(IQuestionLedger indexed questionLedger, SharedPoolPriceFeed priceFeed, IShareToken shareToken, IQuestionLedger indexed parent, uint248 indexed universeId, uint256 questionId, uint256 statoblastSecurityMultiplierBps, uint256 initialReportPriorityFeeAttoEthPerGas);
	event SecurityPoolRegistered(address indexed securityPool, uint248 indexed originUniverseId);
	event SharedPriceFeedRegistered(address indexed securityPool, uint248 indexed universeId, address indexed priceFeed);
	event SecurityPoolDeployed(address indexed securityPool, address indexed creator);

	constructor(IQuestionForker _questionForker, ZoltarQuestionData _questionData, EscalationGameFactory _escalationGameFactory, OpenOracle _openOracle, Zoltar _zoltar, ShareTokenFactory _shareTokenFactory, SharedPoolPriceFeed _sharedPriceFeedImplementation, bytes32 _securityPoolCreationCodeHash, address[11] memory _securityPoolModules) {
		require(_securityPoolCreationCodeHash != bytes32(0), 'Security pool creation code hash missing');
		// The module implementations are deterministic addresses that may be deployed after this
		// factory. Every security pool constructor requires each of them to hold code.
		require(address(_sharedPriceFeedImplementation).code.length != 0 && address(_sharedPriceFeedImplementation.openOracle()) == address(_openOracle), 'Shared price feed implementation invalid');
		securityPoolCreationCodeHash = _securityPoolCreationCodeHash;
		securityPoolModules = _securityPoolModules;
		questionForker = _questionForker;
		shareTokenFactory = _shareTokenFactory;
		sharedPriceFeedImplementation = _sharedPriceFeedImplementation;
		zoltar = _zoltar;
		questionData = _questionData;
		// The implementation trusts its creator as the only factory that may initialize its clones.
		questionLedgerImplementation = new QuestionLedger(_zoltar, address(_questionForker), _questionData, _escalationGameFactory, _openOracle);
	}

	function questionLedgerDeploymentCount() external view returns (uint256) {
		return questionLedgerDeployments.length;
	}

	function securityPoolCount() external view returns (uint256) {
		return securityPools.length;
	}

	function securityPoolsRange(uint256 startIndex, uint256 count) external view returns (address[] memory page) {
		require(startIndex <= securityPools.length, 'Security pool range start out of bounds');
		require(count <= securityPools.length - startIndex, 'Security pool range count too large');
		page = new address[](count);
		for (uint256 index = 0; index < count; index++) {
			page[index] = securityPools[startIndex + index];
		}
	}

	/// @notice The canonical ledger of `securityPool`'s question in `universeId`, or zero.
	/// @dev Its CREATE2 salt is `keccak256(abi.encode(securityPool, questionId, universeId))`, and the question's
	/// share token, shared by every universe, is salted with `keccak256(abi.encode(securityPool, questionId))`.
	function getQuestionLedger(address securityPool, uint256 questionId, uint248 universeId) external view returns (IQuestionLedger) {
		return questionLedgers[securityPool][questionId][universeId];
	}

	function questionLedgerDeploymentsRange(uint256 startIndex, uint256 count) external view returns (QuestionLedgerDeployment[] memory deployments) {
		require(startIndex <= questionLedgerDeployments.length, 'Pool range start out of bounds');
		require(count <= questionLedgerDeployments.length - startIndex, 'Pool range count too large');
		deployments = new QuestionLedgerDeployment[](count);
		for (uint256 index = 0; index < count; index++) {
			deployments[index] = questionLedgerDeployments[startIndex + index];
		}
	}

	/// @notice Forker only: the fork child of a canonical `parent` in `universeId`, with the parent's
	/// security pool, question, share token and security multiplier.
	function deployChildQuestionLedger(IQuestionLedger parent, uint248 universeId) external returns (IQuestionLedger) {
		require(msg.sender == address(questionForker), 'Only question forker');
		address securityPool = securityPoolOf[parent];
		require(securityPool != address(0), 'Parent pool is not canonical');
		address priceFeed = sharedPriceFeeds[securityPool][universeId];
		require(priceFeed != address(0), 'Prepare shared child price feed');
		return
			_deployQuestionLedger(QuestionLedgerDeployment({questionLedger: IQuestionLedger(payable(address(0))), priceFeed: SharedPoolPriceFeed(payable(priceFeed)), shareToken: parent.shareToken(), parent: parent, universeId: universeId, questionId: parent.questionId(), statoblastSecurityMultiplierBps: parent.statoblastSecurityMultiplierBps(), initialReportPriorityFeeAttoEthPerGas: securityPoolPriorityFees[securityPool]}), securityPool);
	}

	/// @notice Maximum supported priority fee for a new oracle configuration.
	function maximumReportCollateral() external view override returns (uint256) {
		uint256 haltMultiplier = sharedPriceFeedImplementation.escalationHaltMultiplierBps();
		// The report uses floor(deposit * haltMultiplier / BPS).
		uint256 maximum = (uint256(type(uint128).max) + 1) * 10_000 - 1;
		maximum /= haltMultiplier;
		return maximum < type(uint128).max ? maximum : type(uint128).max;
	}

	function maximumReportPriorityFeeAttoEthPerGas() external view override returns (uint256) {
		return sharedPriceFeedImplementation.maximumReportPriorityFeeAttoEthPerGas();
	}

	/// @notice Deploys and sets up a security pool from the canonical creation code with this factory
	/// and its pinned module implementations. `configuration` is the ABI encoding of the origin
	/// configuration, question horizon, admission policy and economics, in that order.
	/// @dev A security pool's modules hold provider REP and trader collateral, and each fork
	/// child gets fresh clones of the same implementations. Fixing the code and the implementations
	/// here is what lets pools, the forker and exchanges trust a registered security pool.
	/// Setup completes in this transaction, so no one can use a partially set up pool.
	function deploySecurityPool(bytes calldata creationCode, bytes calldata configuration) external returns (address securityPool) {
		require(keccak256(creationCode) == securityPoolCreationCodeHash, 'Security pool creation code is not canonical');
		require(configuration.length == SECURITY_POOL_CONFIGURATION_BYTES, 'Security pool configuration length invalid');
		bytes memory initCode = abi.encodePacked(creationCode, abi.encode(address(this), securityPoolModules), configuration);
		// The address depends on the creator, so no other deployment can take it.
		bytes32 salt = keccak256(abi.encode(msg.sender, securityPoolCreationCount[msg.sender]++));
		securityPool = CreationCodeStorage.deploy2(initCode, salt);
		isSecurityPool[securityPool] = true;
		emit SecurityPoolDeployed(securityPool, msg.sender);
		ISecurityPool(securityPool).initialize();
	}

	/// @notice Deploy in the caller's own namespace; another caller can never add a ledger to it.
	/// @dev Only a canonical security pool has a configured namespace, and its `addQuestion` passes its
	/// validated multiplier and stored priority fee for its unforked origin universe, whose REP exists.
	function deploySecurityPoolQuestionLedger(uint248 universeId, uint256 questionId, uint256 statoblastSecurityMultiplierBps, uint256 initialReportPriorityFeeAttoEthPerGas) external returns (IQuestionLedger questionLedger) {
		address securityPool = msg.sender;
		// The caller's security pool namespace prevents another creator from reserving its question identity.
		require(securityPoolPriorityFees[securityPool] != 0, 'Security pool configuration missing');

		// Validate that the question exists
		require(questionData.questionCreatedTimestamp(questionId) > 0, 'Question does not exist');
		require(block.timestamp < questionData.getQuestionEndDate(questionId), 'Question has already ended');

		// Validate that it's a yes-no question (exactly 2 outcomes: Yes and No)
		string[] memory outcomes = questionData.getOutcomeLabels(questionId, 0, 3);
		require(outcomes.length == 2, 'Question must have two outcomes');
		require(keccak256(bytes(outcomes[0])) == keccak256(bytes('Yes')), 'First outcome must be Yes');
		require(keccak256(bytes(outcomes[1])) == keccak256(bytes('No')), 'Second outcome must be No');
		require(SecurityPoolUtils.nonDecisionThresholdAttoRep(zoltar.getForkThresholdAttoRep(universeId)) > SecurityPoolUtils.calculateInitialEscalationDepositAttoRep(zoltar.getUniverseTheoreticalSupplyAttoRep(universeId)), 'Escalation threshold too low');
		// Each question has one share token, shared by its ledgers in every universe.
		IShareToken shareToken = shareTokenFactory.deployShareToken(keccak256(abi.encode(securityPool, questionId)), questionId);
		return
			_deployQuestionLedger(QuestionLedgerDeployment({questionLedger: IQuestionLedger(payable(address(0))), priceFeed: _getOrCreateSharedPriceFeed(securityPool, universeId), shareToken: shareToken, parent: IQuestionLedger(payable(address(0))), universeId: universeId, questionId: questionId, statoblastSecurityMultiplierBps: statoblastSecurityMultiplierBps, initialReportPriorityFeeAttoEthPerGas: initialReportPriorityFeeAttoEthPerGas}), securityPool);
	}

	/// @dev The only writer of the question ledger registry. Clones the ledger implementation at the address
	/// fixed by its security pool, question and universe, and initializes it in the same call, so no one else
	/// can initialize it. The clone binds `securityPool` for life, in `QuestionLedger`'s binding order. The
	/// registry, `securityPoolOf` and the share token record the ledger as canonical in this same call.
	function _deployQuestionLedger(QuestionLedgerDeployment memory deployment, address securityPool) private returns (IQuestionLedger questionLedger) {
		mapping(uint248 => IQuestionLedger) storage universes = questionLedgers[securityPool][deployment.questionId];
		require(address(universes[deployment.universeId]) == address(0), 'Question ledger already deployed');
		bytes memory bindings = abi.encode(securityPool, deployment.parent, deployment.shareToken, deployment.priceFeed, zoltar.getRepToken(deployment.universeId), deployment.universeId, deployment.questionId, deployment.statoblastSecurityMultiplierBps);
		questionLedger = IQuestionLedger(payable(SecurityPoolBoundClones.create2(address(questionLedgerImplementation), bindings, keccak256(abi.encode(securityPool, deployment.questionId, deployment.universeId)))));
		QuestionLedger(address(questionLedger)).initialize();
		universes[deployment.universeId] = questionLedger;
		securityPoolOf[questionLedger] = securityPool;
		deployment.shareToken.registerQuestionLedger(deployment.universeId, questionLedger);
		deployment.questionLedger = questionLedger;
		questionLedgerDeployments.push(deployment);
		emit DeployQuestionLedger(questionLedger, deployment.priceFeed, deployment.shareToken, deployment.parent, deployment.universeId, deployment.questionId, deployment.statoblastSecurityMultiplierBps, deployment.initialReportPriorityFeeAttoEthPerGas);
	}

	/// @notice Initialize a security pool's oracle configuration without a standalone question pool.
	/// @dev Only a security pool this factory deployed can open a namespace, once, and the call registers it for enumeration.
	/// Its constructor validated the origin REP and priority fee and checked the origin is unforked, in this transaction.
	function initializeSecurityPoolPriceFeed(uint248 universeId, uint256 priorityFee) external returns (address) {
		require(isSecurityPool[msg.sender], 'Security pool is not canonical');
		require(securityPoolPriorityFees[msg.sender] == 0, 'Security pool already configured');
		securityPoolPriorityFees[msg.sender] = priorityFee;
		securityPools.push(msg.sender);
		emit SecurityPoolRegistered(msg.sender, universeId);
		return address(_getOrCreateSharedPriceFeed(msg.sender, universeId));
	}

	/// @notice Initialize a known branch from the caller's immutable origin configuration.
	function initializeSecurityPoolPriceFeedForUniverse(uint248 universeId) external returns (address) {
		// A canonical pool calls this only to activate a fork child it already prepared, with its clock and REP.
		require(securityPoolPriorityFees[msg.sender] != 0, 'Security pool configuration missing');
		return address(_getOrCreateSharedPriceFeed(msg.sender, universeId));
	}

	/// @notice Prepare child REP and its shared feed independently of the more expensive ledger migration.
	/// @dev Anyone may prepare; the canonical forked parent fixes all namespace and oracle configuration.
	function prepareSecurityPoolChildPriceFeed(IQuestionLedger parent, uint256 outcomeIndex) external returns (address) {
		uint248 parentUniverseId = parent.universeId();
		address securityPool = securityPoolOf[parent];
		require(securityPool != address(0), 'Parent pool is not canonical');
		require(parent.systemState() == SystemState.PoolForked, 'Parent not forked');
		uint248 universeId = zoltar.ensureChild(parentUniverseId, outcomeIndex);
		return address(_getOrCreateSharedPriceFeed(securityPool, universeId));
	}

	/// @notice Prepare one known security pool branch without materializing its ancestor questions.
	function prepareSecurityPoolPriceFeed(IQuestionLedger source, uint248 universeId) external returns (address) {
		address securityPool = securityPoolOf[source];
		require(securityPool != address(0), 'Source has no security pool');
		ISecurityPool(securityPool).forkController().securityPoolTime(universeId);
		// The feed deployment rejects a universe without REP.
		return address(_getOrCreateSharedPriceFeed(securityPool, universeId));
	}

	function _getOrCreateSharedPriceFeed(address securityPool, uint248 universeId) private returns (SharedPoolPriceFeed feed) {
		feed = SharedPoolPriceFeed(payable(sharedPriceFeeds[securityPool][universeId]));
		if (address(feed) == address(0)) {
			address rep = address(zoltar.getRepToken(universeId));
			require(rep != address(0), 'REP token missing');
			feed = SharedPoolPriceFeed(payable(SecurityPoolBoundClones.create2(address(sharedPriceFeedImplementation), abi.encode(address(this), securityPool, universeId, rep), keccak256(abi.encode(securityPool, universeId)))));
			sharedPriceFeeds[securityPool][universeId] = address(feed);
			emit SharedPriceFeedRegistered(securityPool, universeId, address(feed));
		}
	}
}
