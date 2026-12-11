// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC20 } from '../../IERC20.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { SafeERC20Ops } from '../../SafeERC20Ops.sol';
import { Zoltar } from '../../Zoltar.sol';
import { Constants } from '../../Constants.sol';
import { IShareToken } from '../interfaces/IShareToken.sol';
import { SharedPoolPriceFeed } from '../oracle/SharedPoolPriceFeed.sol';
import {
	IQuestionLedger,
	AccountingReason,
	SystemState,
	QuestionOutcome,
	ISecurityPoolFactory
} from '../interfaces/IQuestionLedger.sol';
import { OpenOracle } from '../openOracle/OpenOracle.sol';
import { SecurityPoolUtils } from '../securityPool/SecurityPoolUtils.sol';
import { EscalationGameFactory } from '../factories/EscalationGameFactory.sol';
import { CarriedDeposit } from '../escalation/EscalationGameTypes.sol';
import { ZoltarQuestionData } from '../../ZoltarQuestionData.sol';
import { IQuestionForker } from '../interfaces/IQuestionForker.sol';
import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from '../interfaces/ISecurityPoolForkCoordinator.sol';
import { EscalationGame } from '../escalation/EscalationGame.sol';
import { SecurityPoolSettlement } from '../securityPool/settlement/SecurityPoolSettlement.sol';
import { SecurityPoolBoundClones } from '../libraries/SecurityPoolBoundClones.sol';

/// @notice Question ledger for one question and one universe, settled in its security pool's collateral token.
/// @dev The security pool factory deploys this contract once as the shared implementation and gives
/// every ledger its own CREATE2 clone. A clone's code binds its identity as ABI words after the
/// EIP-1167 forwarder; its state lives in its own storage. Values every ledger shares are
/// implementation immutables. The implementation itself cannot be used: every bound read
/// requires clone code, and its constructor marks it initialized.
contract QuestionLedger {
	using SafeERC20Ops for IERC20;

	/// @notice Seconds between the first report and activation of an ordinary escalation game.
	uint256 public constant initialReportingResponseWindow = Constants.FORK_RESPONSE_DELAY;
	/// @dev Clone bindings, in order: security pool, parent, share token, price feed, REP token,
	/// universe, question and security multiplier.
	uint256 private constant BINDING_WORDS = 8;

	Zoltar public immutable zoltar;
	OpenOracle public immutable openOracle;
	EscalationGameFactory public immutable escalationGameFactory;
	ZoltarQuestionData public immutable questionData;
	address public immutable questionForker;
	ISecurityPoolFactory public immutable securityPoolFactory;

	// The three settlement fields describe the last synchronized mutation, not live quotes.
	// Accounting events expose that snapshot to indexers; keepers use its clock to decide
	// whether another checkpoint is needed. Live pricing reads the central settlement book.
	EscalationGame public escalationGame;
	uint256 public settlementCollateralAttoEth;
	uint256 public shareTokenSupplyAttoShares;
	/// @dev Security pool time returned by central settlement, not an accumulated fee amount.
	uint256 public lastSettlementSecurityPoolTime;
	SystemState public systemState;
	/// @dev Set at initialization for a fork child whose question carries a fixed fork outcome.
	bool private hasInheritedForkOutcome;
	bool private initialized;
	// Set when the forker activates this prepared child. An origin ledger starts operational and is never activated.
	bool private activated;
	uint256 public initialEscalationGameDepositAttoRep;

	event SystemStateSet(SystemState systemState);
	event QuestionAccountingCheckpoint(AccountingReason reason, uint256 settlementCollateralAttoEth, uint256 shareTokenSupplyAttoShares, uint256 lastSettlementSecurityPoolTime);
	event EscalationGameSet(EscalationGame escalationGame);
	event CompleteSetCreated(address indexed creator, uint256 settlementCollateralProvidedAttoEth, uint256 completeSetsMintedAttoShares, uint256 resultingShareTokenSupplyAttoShares, uint256 resultingSettlementCollateralAttoEth);
	event CompleteSetRedeemed(address indexed redeemer, uint256 completeSetsBurnedAttoShares, uint256 settlementCollateralRedeemedAttoEth, uint256 resultingShareTokenSupplyAttoShares, uint256 resultingSettlementCollateralAttoEth);
	event SharesRedeemed(address indexed redeemer, uint256 winningSharesBurnedAttoShares, uint256 settlementCollateralRedeemedAttoEth, uint256 resultingShareTokenSupplyAttoShares, uint256 resultingSettlementCollateralAttoEth);

	modifier isOperational() {
		// Once a universe forks, the parent pool freezes operational flows permanently.
		// Outcome child pools can re-enter `SystemState.Operational` after migration
		// completes. Finalized claim paths keep their own state
		// and finality guards so late unrelated forks do not block share or REP redemption.
		_requireUnforkedOperational(zoltar.getForkTime(universeId()));
		_;
	}

	modifier onlyForker() {
		require(msg.sender == questionForker, 'Only forker');
		_requireInitialized();
		_;
	}

	/// @dev Deployed by the security pool factory constructor, which every ledger clone trusts for initialization.
	constructor(Zoltar _zoltar, address _questionForker, ZoltarQuestionData _questionData, EscalationGameFactory _escalationGameFactory, OpenOracle _openOracle) {
		securityPoolFactory = ISecurityPoolFactory(msg.sender);
		zoltar = _zoltar;
		questionForker = _questionForker;
		questionData = _questionData;
		escalationGameFactory = _escalationGameFactory;
		openOracle = _openOracle;
		initialized = true;
	}

	/// @notice Factory only, once, in the transaction that creates this clone and before it registers it.
	/// @dev Fixes the opening escalation deposit from the universe's current REP supply. A fork child
	/// starts in fork migration and records whether its security pool carries a fixed outcome for it.
	/// Emits the `PoolInitialization` checkpoint at deployment: no settlement or shares yet, at the
	/// security pool time of the ledger's universe, whose clock is ready before any ledger deploys there.
	function initialize() external {
		require(msg.sender == address(securityPoolFactory), 'Only security pool factory');
		require(!initialized, 'Already initialized');
		initialized = true;
		uint248 universe = universeId();
		ISecurityPoolForkCoordinator forkController = securityPool().forkController();
		initialEscalationGameDepositAttoRep = SecurityPoolUtils.calculateInitialEscalationDepositAttoRep(zoltar.getUniverseTheoreticalSupplyAttoRep(universe));
		if (address(parent()) != address(0x0)) {
			systemState = SystemState.ForkMigration;
			(hasInheritedForkOutcome, ) = forkController.inheritedFixedOutcome(universe, questionId());
		}
		lastSettlementSecurityPoolTime = forkController.securityPoolTime(universe);
		_emitAccountingCheckpoint(AccountingReason.PoolInitialization);
	}

	/// @notice The canonical security pool that owns this ledger's settlement and capital.
	function securityPool() public view returns (ISecurityPool) {
		return ISecurityPool(SecurityPoolBoundClones.boundAddress(0, BINDING_WORDS));
	}

	/// @notice The ledger this fork child continues, or zero for an origin ledger.
	function parent() public view returns (IQuestionLedger) {
		return IQuestionLedger(SecurityPoolBoundClones.boundAddress(1, BINDING_WORDS));
	}

	function shareToken() public view returns (IShareToken) {
		return IShareToken(SecurityPoolBoundClones.boundAddress(2, BINDING_WORDS));
	}

	function priceFeed() public view returns (SharedPoolPriceFeed) {
		return SharedPoolPriceFeed(payable(SecurityPoolBoundClones.boundAddress(3, BINDING_WORDS)));
	}

	function repToken() public view returns (ReputationToken) {
		return ReputationToken(SecurityPoolBoundClones.boundAddress(4, BINDING_WORDS));
	}

	function universeId() public view returns (uint248) {
		return uint248(SecurityPoolBoundClones.word(5, BINDING_WORDS));
	}

	function questionId() public view returns (uint256) {
		return SecurityPoolBoundClones.word(6, BINDING_WORDS);
	}

	function statoblastSecurityMultiplierBps() public view returns (uint256) {
		return SecurityPoolBoundClones.word(7, BINDING_WORDS);
	}

	function _requireUnforkedOperational(uint256 forkTime) private view {
		require(forkTime == 0, 'Forked');
		_requireOperational();
	}

	/// @dev A clone of the shared implementation that the security pool factory did not create and initialize
	/// is bound to whatever pool, share token and REP its creator chose; it must never operate.
	function _requireInitialized() private view {
		require(initialized, 'Not initialized');
	}

	function _requireOperational() private view {
		_requireInitialized();
		require(systemState == SystemState.Operational, 'Pool inactive');
	}

	/// @notice Returns true when the pool inherited a fixed fork outcome or its escalation game has a final question outcome.
	/// @dev A child with an inherited fixed outcome stays operational for settlement and redemption,
	/// but its finalized question must still freeze collateralized operations.
	function isEscalationResolved() public view returns (bool) {
		return
			hasInheritedForkOutcome ||
			(address(escalationGame) != address(0x0) &&
				systemState == SystemState.Operational &&
				escalationGame.getFinalQuestionResolution() != BinaryOutcomes.BinaryOutcome.None);
	}

	/// @notice Escalation game only: burns REP the game already transferred here for settlement.
	function burnEscalationWinnerHaircut(uint256 amountAttoRep) external {
		require(msg.sender == address(escalationGame), 'Only escalation game');
		ReputationToken rep = repToken();
		if (address(rep) == address(zoltar.genesisReputationToken()))
			IERC20(address(rep)).safeApprove(address(zoltar), amountAttoRep);
		zoltar.burnRep(universeId(), amountAttoRep);
	}

	/// @notice Security pool only: the first settlement synchronization after it registers this ledger.
	/// @dev Registration follows deployment in the same transaction, so the sync normally reproduces the
	/// `PoolInitialization` figures and emits nothing. A fork child whose universe's book already holds
	/// this question's settlement, or whose book clock differs, gets one reconciliation checkpoint.
	/// A fork child whose universe has already forked then enters fork mode, after the factory's
	/// `DeployQuestionLedger`, so indexers that start from that log see the state change.
	function initializeSettlement() external {
		require(msg.sender == address(securityPool()), 'Only security pool');
		uint256 previousTime = lastSettlementSecurityPoolTime;
		_synchronizeSettlement(true);
		if (
			settlementCollateralAttoEth != 0 ||
			shareTokenSupplyAttoShares != 0 ||
			lastSettlementSecurityPoolTime != previousTime
		) _emitAccountingCheckpoint(AccountingReason.CollateralReconciliation);
		if (systemState == SystemState.ForkMigration && zoltar.getForkTime(universeId()) != 0) {
			systemState = SystemState.PoolForked;
			emit SystemStateSet(systemState);
		}
	}

	/// @notice Checkpoints the security pool settlement book; callable by anyone.
	/// @dev Mirrors the central book after accruing fees and reserving any matured claim for this question.
	function updateSettlementCollateral() public {
		uint256 previousTimestamp = lastSettlementSecurityPoolTime;
		_synchronizeSettlement(false);
		if (lastSettlementSecurityPoolTime != previousTimestamp) _emitAccountingCheckpoint(AccountingReason.Accrual);
	}

	/// @notice Refreshes the security pool's linear fee stream after a reporting change.
	function refreshSecurityPoolFees() public {
		_synchronizeSettlement(true);
	}

	function _synchronizeSettlement(bool refresh) private {
		uint48 securityPoolTime;
		(shareTokenSupplyAttoShares, settlementCollateralAttoEth, securityPoolTime) = securityPool().settlement().checkpointQuestionSettlement(refresh);
		lastSettlementSecurityPoolTime = securityPoolTime;
	}

	function _emitAccountingCheckpoint(AccountingReason reason) private {
		emit QuestionAccountingCheckpoint(reason, settlementCollateralAttoEth, shareTokenSupplyAttoShares, lastSettlementSecurityPoolTime);
	}

	/// @notice Additional collateral this question may mint, excluding its existing cash.
	function additionalMintCapacityAttoEth() public view returns (uint256) {
		uint256 question = questionId();
		if (address(escalationGame) != address(0) || block.timestamp >= questionData.getQuestionEndDate(question))
			return 0;
		ISecurityPool pool = securityPool();
		if (!pool.questionAdmissionPolicy().isQuestionAllowed(address(pool), pool.originUniverseId(), question))
			return 0;
		return pool.settlement().availableMintCapacity(universeId());
	}

	/// @notice Converts shares to settlement collateral at the current rate, rounding down.
	function attoSharesToAttoEth(uint256 amountAttoShares) public view returns (uint256) {
		return securityPool().settlement().quoteRedemptionAt(address(this), amountAttoShares);
	}

	/// @notice Quotes shares for raw collateral units from the security pool's central settlement book.
	function attoEthToAttoShares(uint256 amountAttoEth) public view returns (uint256) {
		return securityPool().settlement().quoteMint(address(this), amountAttoEth);
	}

	// Complete Sets
	/// @notice Reverts unless this ledger can accept a new complete-set purchase.
	function requirePurchaseOpen() external view isOperational {
		_requirePurchaseOpen();
	}

	function _requirePurchaseOpen() private view {
		require(address(escalationGame) == address(0), 'Escalation mint closed');
		require(!hasInheritedForkOutcome, 'Settlement unavailable');
		require(block.timestamp < questionData.getQuestionEndDate(questionId()), 'Question ended');
	}

	/// @notice Settlement applies a funded purchase's final accounting before funding fees and minting.
	function applyPurchase(uint256 cash, uint256 minted, uint256 supply, uint256 collateral, uint48 timestamp) external isOperational {
		require(msg.sender == address(securityPool().settlement()), 'Use security pool purchase');
		_requirePurchaseOpen();
		require(cash != 0, 'Settlement unavailable');
		shareTokenSupplyAttoShares = supply;
		settlementCollateralAttoEth = collateral;
		lastSettlementSecurityPoolTime = timestamp;
		emit CompleteSetCreated(msg.sender, cash, minted, supply, collateral);
		_emitAccountingCheckpoint(AccountingReason.CollateralReconciliation);
	}

	/// @notice Settlement only: issue purchased shares after all purchase accounting is complete.
	function mintPurchasedShares(address recipient, uint256 minted) external {
		require(msg.sender == address(securityPool().settlement()), 'Use security pool purchase');
		shareToken().mintCompleteSets(universeId(), recipient, minted);
	}

	/// @notice Burns `amountAttoShares` complete sets from the caller and sends the matching settlement collateral in the configured token.
	/// @dev Complete-set exits use the current collateral-per-share rate after fee
	/// accrual, preserving the exchange rate for remaining complete sets.
	function redeemCompleteSet(uint256 amountAttoShares) external isOperational {
		updateSettlementCollateral();
		shareToken().burnCompleteSets(universeId(), msg.sender, amountAttoShares);
		uint256 settlementCollateralRedeemedAttoEth = _redeemSecurityPoolSettlement(msg.sender, amountAttoShares);
		_synchronizeSettlement(true);
		emit CompleteSetRedeemed(msg.sender, amountAttoShares, settlementCollateralRedeemedAttoEth, shareTokenSupplyAttoShares, settlementCollateralAttoEth);
		_emitAccountingCheckpoint(AccountingReason.CollateralReconciliation);
	}

	/// @notice Burns the caller's winning-outcome shares after finalization and sends their settlement collateral in the configured token.
	function redeemShares() external {
		_requireOperational();
		updateSettlementCollateral();
		BinaryOutcomes.BinaryOutcome outcome = IQuestionForker(questionForker).getQuestionOutcome(IQuestionLedger(address(this)));
		require(outcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		IShareToken token = shareToken();
		uint256 winningSharesBurnedAttoShares = token.burnTokenId(token.getTokenId(universeId(), outcome), msg.sender);
		uint256 settlementCollateralRedeemedAttoEth = _redeemSecurityPoolSettlement(msg.sender, winningSharesBurnedAttoShares);
		_synchronizeSettlement(true);
		emit SharesRedeemed(msg.sender, winningSharesBurnedAttoShares, settlementCollateralRedeemedAttoEth, shareTokenSupplyAttoShares, settlementCollateralAttoEth);
		_emitAccountingCheckpoint(AccountingReason.CollateralReconciliation);
	}

	function _redeemSecurityPoolSettlement(address recipient, uint256 burnedShares) private returns (uint256 paidCashAttoEth) {
		if (burnedShares == 0) return 0;
		(paidCashAttoEth, shareTokenSupplyAttoShares, settlementCollateralAttoEth) = securityPool().settlement().redeemQuestionSettlement(recipient, burnedShares);
	}

	/// @notice Withdraws winning deposits this fork continuation carries from ancestor games after the question
	/// is final. Each entry names the ancestor game that accepted the deposit and its index there on `outcome`;
	/// all entries must share one depositor.
	function withdrawForkedEscalationDeposits(QuestionOutcome outcome, CarriedDeposit[] calldata deposits) external {
		require(_operationalQuestionOutcome() != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		BinaryOutcomes.BinaryOutcome withdrawalOutcome = BinaryOutcomes.BinaryOutcome(uint8(outcome));
		address beneficiary;
		for (uint256 index = 0; index < deposits.length; index++) {
			(address depositor, , ) = escalationGame.claimCarriedDeposit(deposits[index].originGame, withdrawalOutcome, deposits[index].depositIndex);
			beneficiary = _requireOneDepositor(beneficiary, depositor);
		}
	}

	function _operationalQuestionOutcome() private view returns (BinaryOutcomes.BinaryOutcome) {
		require(address(escalationGame) != address(0x0), 'Game missing');
		_requireOperational();
		return escalationGame.getFinalQuestionResolution();
	}

	function _requireOneDepositor(address beneficiary, address depositor) private pure returns (address) {
		require(beneficiary == address(0x0) || depositor == beneficiary, 'One depositor');
		return depositor;
	}

	// Wallet-funded reporting and fork continuation

	/// @notice Deposits REP from the caller's wallet directly into the escalation game on `outcome`, deploying the game if needed.
	/// @dev Wallet-funded deposits enter dispute escrow directly and never acquire pool backing or capacity.
	function depositWalletRepToEscalationGame(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep) external {
		if (hasInheritedForkOutcome) revert('Forked');
		uint248 universe = universeId();
		_requireUnforkedOperational(zoltar.getForkTime(universe));
		EscalationGame game = escalationGame;
		if (address(game) == address(0)) {
			require(block.timestamp >= questionData.getQuestionEndDate(questionId()), 'Question active');
			game = escalationGameFactory.deployEscalationGame(initialEscalationGameDepositAttoRep, SecurityPoolUtils.nonDecisionThresholdAttoRep(zoltar.getForkThresholdAttoRep(universe)));
			escalationGame = game;
			emit EscalationGameSet(game);
		}
		(uint256 depositedAttoRep, uint256 resultingCumulativeAttoRep) = game.previewDepositOnOutcome(outcome, maximumDepositAttoRep);
		IERC20(address(repToken())).safeTransferFrom(msg.sender, address(game), depositedAttoRep);
		game.recordDepositFromQuestionLedger(msg.sender, outcome, depositedAttoRep, resultingCumulativeAttoRep);
	}

	/// @notice Withdraws local escalation deposits after the question is final; all indexes must share one depositor.
	/// @dev Reverts when the universe forked before the game ended without a non-decision.
	function withdrawFromEscalationGame(BinaryOutcomes.BinaryOutcome outcome, uint256[] calldata depositIndexes) external {
		BinaryOutcomes.BinaryOutcome questionOutcome = _operationalQuestionOutcome();
		require(outcome != BinaryOutcomes.BinaryOutcome.None, 'No outcome');
		// A fork at or before the game's end leaves the final resolution None.
		require(questionOutcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		address beneficiary;
		for (uint256 index = 0; index < depositIndexes.length; index++) {
			(address depositor, , ) = escalationGame.claimLocalDeposit(depositIndexes[index], outcome);
			beneficiary = _requireOneDepositor(beneficiary, depositor);
		}
	}

	/// @notice Forker-only: freezes security pool accounting and leaves the question ledger forked.
	/// @dev An inherited fixed outcome is not final until its response delay ends, so a fork
	/// before then must still carry the question; the forker rejects questions already final.
	function activateForkMode() external onlyForker {
		securityPool().freezeForFork();
		// The forker may repeat this call; only the transition itself is a state change.
		if (systemState == SystemState.PoolForked) return;
		systemState = SystemState.PoolForked;
		emit SystemStateSet(systemState);
	}

	/// @notice Forker-only: deploys the fork-continuation escalation game of `sourceGame`, started with its carry.
	function initializeForkedEscalationGame(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, BinaryOutcomes.BinaryOutcome fixedQuestionOutcome, address sourceGame) external onlyForker {
		require(address(escalationGame) == address(0), 'Game already initialized');
		escalationGame = escalationGameFactory.deployEscalationGameFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, fixedQuestionOutcome, sourceGame);
		emit EscalationGameSet(escalationGame);
	}

	/// @notice Forker-only: makes a prepared child operational and resumes its fork-continuation escalation game.
	/// @dev Only a prepared child that has never been operational activates, once: an origin ledger or an activated
	/// child that later forked must never reopen. Such a ledger's only possible game is the paused continuation the
	/// forker installed, so an existing game always resumes here. Resumption does no unbounded work.
	function activate() external onlyForker {
		require(address(parent()) != address(0) && !activated, 'Ledger already activated');
		activated = true;
		systemState = SystemState.Operational;
		emit SystemStateSet(systemState);
		// A prepared child's only possible game is its paused continuation, which resumes here.
		if (address(escalationGame) != address(0x0)) escalationGame.resumeFromFork();
		refreshSecurityPoolFees();
	}
}
