// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Zoltar } from '../../Zoltar.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { BinaryOutcomes } from '../../statoblast/libraries/BinaryOutcomes.sol';
import { EscalationGame } from '../../statoblast/escalation/EscalationGame.sol';
import { Deposit } from '../../statoblast/escalation/EscalationGameTypes.sol';
import { SecurityPoolReporterLedger } from '../../statoblast/securityPool/reporting/SecurityPoolReporterLedger.sol';

/// @dev One test contract that is the game's question ledger, its bound security pool, and the
/// pool's reporter custody. Escalation games always run under security pool custody; this keeps
/// that custody path real while letting tests drive the ledger and the inherited carry directly.
contract EscalationGameProofTestQuestionLedger {
	Zoltar public immutable zoltar;
	uint248 public immutable universeId;
	EscalationGame public escalationGame;
	// Reporter custody for the one bound game; REP is held by this contract.
	uint256 private reporterBalanceAttoRep;
	uint256 public reporterGameRegistrations;
	// When this ledger's game is a fork continuation, the clock models a child branch: it stays at the
	// continuation's resume value (start time plus `continuationElapsed`) until resume, then runs.
	uint48 public resumedAt;
	int256 public continuationElapsed;
	/// @notice Stand-in source game start time a continuation started from this ledger copies.
	uint256 public startTime = 1_000_000_000;

	constructor(Zoltar zoltarAddress, uint248 configuredUniverseId) {
		zoltar = zoltarAddress;
		universeId = configuredUniverseId;
		zoltarAddress.getRepToken(configuredUniverseId).approve(address(zoltarAddress), type(uint256).max);
	}

	function questionId() public pure virtual returns (uint256) {
		return 0;
	}

	function questionForker() external view returns (address) {
		return address(this);
	}

	function getQuestionOutcome(address) external view returns (BinaryOutcomes.BinaryOutcome) {
		return escalationGame.getFinalQuestionResolution();
	}

	function systemState() external pure returns (uint8) {
		return 0;
	}

	function setEscalationGame(EscalationGame game) external {
		require(address(escalationGame) == address(0), 'Escalation game proof harness already has a configured game');
		escalationGame = game;
	}

	/// @notice Sets how far along its curve a continuation of this ledger is when it resumes (negative: activation delay pending).
	function setContinuationElapsed(int256 elapsedAtResume) external {
		continuationElapsed = elapsedAtResume;
	}

	function setStandInStartTime(uint256 time) external {
		startTime = time;
	}

	function resumeEscalationGameFromFork() external {
		this.registerReporterGame(address(escalationGame));
		resumedAt = uint48(block.timestamp);
		escalationGame.resumeFromFork();
	}

	function repToken() public view returns (ReputationToken) {
		return zoltar.getRepToken(universeId);
	}

	// Security pool binding.
	function securityPool() external view virtual returns (address) {
		return address(this);
	}

	function securityPoolFactory() external view virtual returns (address) {
		return address(this);
	}

	function securityPoolOf(address) external view virtual returns (address) {
		return address(this);
	}

	function reporters() external view virtual returns (address) {
		return address(this);
	}

	/// @dev This contract also stands in for the security pool's fork coordinator clock.
	function forkController() external view returns (address) {
		return address(this);
	}

	function settlement() external pure returns (address) {
		return address(0);
	}

	/// @dev Native time, stopped at the universe's native fork; a continuation's clock pauses until resume.
	function securityPoolTime(uint248) external view virtual returns (uint48) {
		uint256 forkTime = zoltar.getForkTime(universeId);
		uint256 wall = forkTime == 0 || forkTime > block.timestamp ? block.timestamp : forkTime;
		if (!_isContinuation()) return uint48(wall);
		uint256 base = _resumeClock();
		if (resumedAt == 0 || wall <= resumedAt) return uint48(base);
		return uint48(base + wall - resumedAt);
	}

	function nativeTimeForSecurityPoolTime(uint248, uint48 timestamp) external view virtual returns (uint48) {
		if (!_isContinuation()) return timestamp;
		uint256 base = _resumeClock();
		uint256 resumed = resumedAt == 0 ? block.timestamp : resumedAt;
		return uint48(timestamp <= base ? resumed : resumed + timestamp - base);
	}

	/// @dev A fork-fixed question is final from the branch anchor, which this clock places at resume.
	function fixedQuestionFinalAfter(uint248, uint256) external view virtual returns (uint48) {
		return uint48(_resumeClock());
	}

	function _isContinuation() private view returns (bool) {
		return address(escalationGame) != address(0) && escalationGame.forkContinuation();
	}

	function _resumeClock() private view returns (uint256) {
		return uint256(int256(escalationGame.startTime()) + continuationElapsed);
	}

	function registerReporterGame(address game) external virtual {
		require(game == address(escalationGame), 'Wrong test game');
		reporterGameRegistrations++;
	}

	function onQuestionFinalityChanged(uint48) external view virtual {
		require(msg.sender == address(escalationGame), 'Only test game');
	}

	// Reporter custody.
	function question(uint248, uint256) external pure returns (SecurityPoolReporterLedger.Question memory, bool) {}

	function balanceOfGame(address game) external view returns (uint256) {
		return game == address(escalationGame) ? reporterBalanceAttoRep : 0;
	}

	function depositAndScheduleFinality(address game, uint256 amountAttoRep, uint48) external {
		require(msg.sender == game && game == address(escalationGame), 'Only test game');
		reporterBalanceAttoRep += amountAttoRep;
	}

	function transferFromGame(address game, address recipient, uint256 amountAttoRep) external {
		require(msg.sender == game && game == address(escalationGame), 'Only test game');
		reporterBalanceAttoRep -= amountAttoRep;
		if (recipient != address(this)) require(repToken().transfer(recipient, amountAttoRep), 'Transfer failed');
	}

	function scheduleFinality(address game, uint48) external view {
		require(msg.sender == game && game == address(escalationGame), 'Only test game');
	}

	/// @notice Credits REP pulled from the caller to the game's reporter custody, as fork migration does.
	function fundReporterBalance(uint256 amountAttoRep) public virtual {
		require(repToken().transferFrom(msg.sender, address(this), amountAttoRep), 'Transfer failed');
		reporterBalanceAttoRep += amountAttoRep;
	}

	// Question ledger callbacks.
	function burnEscalationWinnerHaircut(uint256 amount) external {
		require(msg.sender == address(escalationGame), 'Only game');
		zoltar.burnRep(universeId, amount);
	}

	function refreshSecurityPoolFees() external view {
		require(msg.sender == address(escalationGame), 'Only game');
	}

	function depositOnOutcome(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amount) external returns (uint256, uint256) {
		(uint256 acceptedAmount, uint256 resultingCumulativeAmount) = escalationGame.previewDepositOnOutcome(outcome, amount);
		require(repToken().transferFrom(msg.sender, address(escalationGame), acceptedAmount), 'Transfer failed');
		uint256 depositId = escalationGame.recordDepositFromQuestionLedger(depositor, outcome, acceptedAmount, resultingCumulativeAmount);
		return (acceptedAmount, depositId);
	}

	function recordDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amount, uint256 expectedCumulativeAmount) external returns (uint256 depositId) {
		return escalationGame.recordDepositFromQuestionLedger(depositor, outcome, amount, expectedCumulativeAmount);
	}

	// Carry this ledger exports when it stands in for a source game, so tests can install arbitrary totals.
	uint256[3] private stubCarryTotals;
	uint256[3] private stubResolutionBalances;
	// One deposit per outcome the stand-in reports at index 0, so tests can claim it from a continuation.
	mapping(BinaryOutcomes.BinaryOutcome => Deposit) private stubDeposits;

	/// @notice Stand-in source game: never a continuation, so a claim's lineage walk stops here.
	function sourceGame() external pure returns (address) {
		return address(0);
	}

	function getCarryTotalsAttoRep() external view returns (uint256[3] memory) {
		return stubCarryTotals;
	}

	function getOutcomeBalancesAttoRep() external view returns (uint256[3] memory) {
		return stubResolutionBalances;
	}

	function setStubDeposit(BinaryOutcomes.BinaryOutcome outcome, Deposit calldata deposit) external {
		stubDeposits[outcome] = deposit;
	}

	function getDeposit(BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex) external view returns (Deposit memory) {
		require(depositIndex == 0, 'Bad deposit index');
		return stubDeposits[outcome];
	}

	/// @notice Makes this stand-in export `carryTotals` and `resolutionBalances` to a continuation started from it,
	/// funding the balances as fork migration does.
	function stageStubCarry(uint256[3] memory carryTotals, uint256[3] memory resolutionBalances) external {
		stubCarryTotals = carryTotals;
		stubResolutionBalances = resolutionBalances;
		fundReporterBalance(resolutionBalances[0] + resolutionBalances[1] + resolutionBalances[2]);
	}

	/// @notice Funds the carried principal `source` exports to a continuation started from it.
	function stageCarryFromSource(EscalationGame source) external {
		uint256[3] memory carryTotals = source.getCarryTotalsAttoRep();
		fundReporterBalance(carryTotals[0] + carryTotals[1] + carryTotals[2]);
	}

	function claimCarriedDeposit(address originGame, BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex) external returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep) {
		return escalationGame.claimCarriedDeposit(originGame, outcome, depositIndex);
	}

	function claimLocalDeposit(uint256 depositIndex, BinaryOutcomes.BinaryOutcome outcome) external returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep) {
		return escalationGame.claimLocalDeposit(depositIndex, outcome);
	}

	function sweepResidualRepToQuestionLedger() external {
		escalationGame.sweepResidualRepToQuestionLedger();
	}
}
