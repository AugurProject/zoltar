// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

interface ITestForkInitializer {
	function activateOrigin() external;
	function securityPoolTime(uint248 universeId) external view returns (uint48);
	function forkSecurityPoolTime(uint248 universeId) external view returns (uint48);
	function getForkRecapitalizationDeadline(uint248 universeId) external view returns (uint256);
}

import { WETH9 } from '../../statoblast/WETH9.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { Zoltar } from '../../Zoltar.sol';
import { IQuestionLedger } from '../../statoblast/interfaces/IQuestionLedger.sol';
import { SecurityPoolCapitalLedger } from '../../statoblast/securityPool/capital/SecurityPoolCapitalLedger.sol';
import { ICapitalFeeStreams } from '../../statoblast/interfaces/ICapitalAccounting.sol';
import { SecurityPoolSettlement } from '../../statoblast/securityPool/settlement/SecurityPoolSettlement.sol';
import { SecurityPoolSettlementBook } from '../../statoblast/securityPool/settlement/SecurityPoolSettlementBook.sol';
import { SecurityPoolReporterLedger } from '../../statoblast/securityPool/reporting/SecurityPoolReporterLedger.sol';
import { CapitalLedgerTestComponents } from './CapitalLedgerHarness.sol';

/// @dev Native migration is independently tested against Zoltar. This substitute
/// gives the composed security pool tests explicit fork times and exact child mints.
contract SecurityPoolForkZoltarMock {
	struct Universe {
		uint256 forkTime;
		uint256 forkQuestionId;
		uint256 outcome;
		ReputationToken token;
		uint248 parent;
	}
	mapping(uint248 => Universe) public universes;
	mapping(address => mapping(uint248 => uint256)) private migration;
	mapping(address => mapping(uint248 => uint256)) private minted;
	constructor() {
		ReputationToken token = new ReputationToken(address(this));
		token.initialize(1, 11_000_000e18, 1);
		universes[0].token = token;
	}
	function getRepToken(uint248 u) external view returns (ReputationToken) {
		return universes[u].token;
	}
	function genesisReputationToken() external view returns (ReputationToken) {
		return universes[0].token;
	}
	function getForkTime(uint248 u) external view returns (uint256) {
		return universes[u].forkTime;
	}
	function getChildUniverseId(uint248 u, uint256 outcome) public pure returns (uint248) {
		return uint248(uint256(keccak256(abi.encode(u, outcome))));
	}
	function ensureChild(uint248 u, uint256 outcome) public returns (uint248 child) {
		child = getChildUniverseId(u, outcome);
		if (address(universes[child].token) != address(0)) return child;
		require(universes[u].forkTime != 0 && outcome < 3, 'Invalid native child');
		ReputationToken token = new ReputationToken(address(this));
		token.initialize(child, 11_000_000e18, 2);
		universes[child] = Universe(0, 0, outcome, token, u);
	}
	function mint(uint248 u, address recipient, uint256 amount) external {
		universes[u].token.mint(recipient, amount);
	}
	function setFork(uint248 u, uint256 q) external {
		require(universes[u].forkTime == 0, 'Already forked');
		universes[u].forkTime = block.timestamp;
		universes[u].forkQuestionId = q;
	}
	function setForkTimestamp(uint248 u, uint256 timestamp) external {
		require(universes[u].forkTime != 0 && timestamp <= block.timestamp, 'Invalid test fork time');
		universes[u].forkTime = timestamp;
	}
	function burnRep(uint248 u, uint256 amount) external {
		universes[u].token.burn(msg.sender, amount);
	}
	function addRepToMigrationBalance(uint248 u, uint256 amount) external {
		universes[u].token.burn(msg.sender, amount);
		migration[msg.sender][u] += amount;
	}
	function getMigrationRepBalanceAttoRep(address owner, uint248 u) external view returns (uint256) {
		return migration[owner][u];
	}
	function splitMigrationRep(uint248 u, uint256 amount, uint256[] calldata outcomes, uint256 preparation) external {
		require(preparation == 0, 'Mock split does not prepare');
		for (uint256 i; i < outcomes.length; i++) {
			uint248 child = ensureChild(u, outcomes[i]);
			require(amount + minted[msg.sender][child] <= migration[msg.sender][u], 'Migration exceeds prepared');
			minted[msg.sender][child] += amount;
			universes[child].token.mint(msg.sender, amount);
		}
	}
}

contract SecurityPoolForkRecoverySharesMock {
	mapping(uint248 => mapping(address => uint256)) public holdings;
	mapping(uint248 => mapping(address => uint256)) public claimed;
	function setHolding(uint248 u, address owner, uint256 amount) external {
		holdings[u][owner] = amount;
	}
	function consumeSecurityPoolRecoveryCompleteSets(uint248 u, address owner, uint256 amount) external returns (uint256 total) {
		require(amount != 0, 'Recovery amount is zero');
		total = claimed[u][owner] + amount;
		require(total <= holdings[u][owner], 'Recovery exceeds holdings');
		claimed[u][owner] = total;
	}
}
contract SecurityPoolForkQuestionMock {
	SecurityPoolForkRecoverySharesMock public immutable shareToken;
	constructor(SecurityPoolForkRecoverySharesMock token) {
		shareToken = token;
	}
}

contract SecurityPoolForkHarness {
	WETH9 public collateralToken;
	uint256 public constant minimumReportCollateral = 1e16;
	SecurityPoolForkZoltarMock public immutable zoltar;
	CapitalLedgerTestComponents private immutable components;
	uint248 public constant originUniverseId = 0;
	SecurityPoolSettlement public settlement;
	SecurityPoolReporterLedger public reporters;
	address public forkController;
	address public immutable repairAuctionImplementation;
	uint256 public constant minimumCommitmentAttoEth = 1e15;
	uint256 public constant initialReportPriorityFeeAttoEthPerGas = 2e9;
	mapping(uint248 => bool) private knownUniverses;
	mapping(uint248 => SecurityPoolCapitalLedger) public capitalLedger;
	mapping(uint248 => mapping(uint256 => IQuestionLedger)) private pools;

	constructor(SecurityPoolForkZoltarMock protocol, CapitalLedgerTestComponents capitalComponents, address repairAuction) {
		collateralToken = new WETH9();
		zoltar = protocol;
		components = capitalComponents;
		repairAuctionImplementation = repairAuction;
		knownUniverses[0] = true;
	}
	receive() external payable {}
	/// @dev Settlement keeps the collected fees, owed to the universe's capital ledger.
	function _creditFees(uint248 u, uint256 amount) private {
		capitalLedger[u].creditDeferredTimedFees(amount);
	}

	function initialize(SecurityPoolSettlement engine, SecurityPoolSettlementBook book, SecurityPoolReporterLedger reporter, address coordinator) external {
		require(forkController == address(0), 'Already initialized');
		settlement = engine;
		reporters = reporter;
		forkController = coordinator;
		settlement.initialize(book, address(this), 0, uint48(block.timestamp));
		reporters.initialize(0);
		_createCapital(0);
		ITestForkInitializer(coordinator).activateOrigin();
	}
	/// @dev Like the production root, the coordinator owns every universe clock.
	function securityPoolTime(uint248 u) public view returns (uint48) {
		return ITestForkInitializer(forkController).securityPoolTime(u);
	}
	function forkSecurityPoolTime(uint248 u) external view returns (uint48) {
		return ITestForkInitializer(forkController).forkSecurityPoolTime(u);
	}
	function _createCapital(uint248 u) private returns (SecurityPoolCapitalLedger capital) {
		capital = components.createCapital(address(this), Zoltar(address(zoltar)), u, 10_500, minimumCommitmentAttoEth, forkController);
		capital.initialize(components.createIndex(address(capital)), components.createStreams(address(capital)));
		capitalLedger[u] = capital;
	}
	function prepareForkChild(uint248 source, uint256 outcome) external {
		require(msg.sender == forkController, 'Only fork coordinator');
		uint248 child = zoltar.ensureChild(source, outcome);
		require(!knownUniverses[child], 'Child exists');
		knownUniverses[child] = true;
		_createCapital(child).beginForkImport();
	}
	function activateForkChild(uint248 u) external view {
		require(msg.sender == forkController && knownUniverses[u], 'Only fork coordinator');
	}
	function setPrice(uint248 u, uint256 price, uint48 expiry) external {
		capitalLedger[u].acceptPrice(price, expiry, 1, 0);
	}
	function priceFeed(uint248) external view returns (address) {
		return address(this);
	}
	function validateExposure() external pure {}
	function acceptedRepExposureLimitAttoRep() external pure returns (uint256) {
		return type(uint256).max;
	}
	function services() external view returns (address) {
		return address(this);
	}
	function setQuestionFee(uint248 u, uint256 q, uint128 rate, uint48 end) external {
		settlement.setFeesEnabled(u, true, securityPoolTime(u));
		settlement.replaceFeeStream(address(pools[u][q]), rate, end, securityPoolTime(u));
	}
	/// @dev Plays services; tests enable fee accrual explicitly with `setQuestionFee`.
	function activateFees(uint248) external {}
	function checkpointCapitalFees(uint248 u, uint48) external {
		require(msg.sender == address(capitalLedger[u]), 'Only capital');
		uint64 book = settlement.bookIds(u);
		if (book == 0) return;
		(, , , , bool isSealed, ) = settlement.ledger().totals(book);
		if (isSealed) return;
		(uint256 fees, uint256 demand) = settlement.checkpointUniverse(u, securityPoolTime(u));
		if (fees != 0) _creditFees(u, fees);
		capitalLedger[u].synchronizeDemand(demand);
	}
	function registerQuestion(uint248 u, uint256 q, IQuestionLedger pool) external {
		pools[u][q] = pool;
		settlement.registerQuestion(address(pool), u, q);
	}
	function getQuestionLedger(uint256 q, uint248 u) external view returns (IQuestionLedger) {
		return pools[u][q];
	}
	function mintQuestion(uint256 q) external payable {
		capitalLedger[0].setDemand(capitalLedger[0].demandAttoEth() + msg.value);
		collateralToken.deposit{value: msg.value}();
		require(collateralToken.transfer(address(settlement), msg.value), 'Settlement funding failed');
		settlement.mint(address(pools[0][q]), msg.value, securityPoolTime(0));
	}
	function redeemQuestion(uint248 u, uint256 q, uint256 shares, address recipient) external {
		settlement.redeem(address(pools[u][q]), recipient, shares, securityPoolTime(u));
		(uint256 fees, uint256 demand) = settlement.checkpointUniverse(u, securityPoolTime(u));
		if (fees != 0) _creditFees(u, fees);
		capitalLedger[u].synchronizeDemand(demand);
	}
	function scheduleQuestionFinality(uint248 u, uint256 q, uint48 finalAfter) external {
		settlement.scheduleFinality(address(pools[u][q]), finalAfter, securityPoolTime(u), 0);
	}
}
