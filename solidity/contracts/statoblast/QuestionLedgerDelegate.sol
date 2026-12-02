// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { IQuestionLedger, AccountingReason, ISecurityPoolFactory, SystemState } from './interfaces/IQuestionLedger.sol';
import { QuestionLedgerStorage } from './QuestionLedgerStorage.sol';
import { ISecurityPoolAccounting } from './interfaces/ISecurityPoolAccounting.sol';
import { ISecurityPoolSettlement } from './interfaces/ISecurityPoolSettlement.sol';
import { IERC20 } from '../IERC20.sol';
import { SafeERC20Ops } from '../SafeERC20Ops.sol';
import { Zoltar } from '../Zoltar.sol';
import { ReputationToken } from '../ReputationToken.sol';
import { ZoltarQuestionData } from '../ZoltarQuestionData.sol';
import { EscalationGameFactory } from './factories/EscalationGameFactory.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { IQuestionForker } from './interfaces/IQuestionForker.sol';
import { IShareToken } from './interfaces/IShareToken.sol';

interface ISecurityPoolPurchaseAuthority {
	function services() external view returns (address);
}

/// @dev QuestionLedger immutables read by wallet reporting, supplied by the host instead of re-read from it.
struct WalletDepositContext {
	Zoltar zoltar;
	uint248 universeId;
	ReputationToken repToken;
	ZoltarQuestionData questionData;
	uint256 questionId;
	EscalationGameFactory escalationGameFactory;
	uint256 initialEscalationGameDepositAttoRep;
}

/// @notice The single fixed delegatecall target for every QuestionLedger operation kept out of its runtime:
/// native fee accounting, security pool credits, checkpoint events, complete sets, redemptions and wallet reporting.
/// @dev Shares QuestionLedger's exact storage layout. Delegatecall preserves the original caller;
/// authorization lives in each target method.
contract QuestionLedgerDelegate is QuestionLedgerStorage {
	using SafeERC20Ops for IERC20;

	function setStartingParams() external {
		IQuestionLedger pool = IQuestionLedger(payable(address(this)));
		require(msg.sender == address(pool.securityPoolFactory()), 'Only factory');
		// Bootstrap placeholder until security pool binding checkpoints the central security pool clock.
		lastSettlementSecurityPoolTime = block.timestamp;
		_emitAccountingCheckpoint(AccountingReason.PoolInitialization);
	}

	function emitQuestionLedgerAccountingCheckpoint(AccountingReason reason) external payable {
		_emitAccountingCheckpoint(reason);
	}

	function _emitAccountingCheckpoint(AccountingReason reason) private {
		emit QuestionAccountingCheckpoint(reason, settlementCollateralAttoEth, shareTokenSupplyAttoShares, lastSettlementSecurityPoolTime);
	}

	/// @notice Synchronize a reporting change and the question's prospective central fee stream.
	function refreshSettlement() external payable {
		_synchronizeSettlement(true);
	}

	function _synchronizeSettlement(bool refresh) private {
		require(securityPoolCustody != address(0), 'Security pool settlement missing');
		ISecurityPoolSettlement settlement = ISecurityPoolSettlement(address(securityPoolAccounting));
		uint48 securityPoolTime;
		(shareTokenSupplyAttoShares, settlementCollateralAttoEth, securityPoolTime) = refresh
			? settlement.refreshQuestionSettlement()
			: settlement.checkpointQuestionSettlement();
		lastSettlementSecurityPoolTime = securityPoolTime;
	}

	/// @notice Pool delegate target; payable because delegatecall retains the outer call value.
	/// @dev Mirrors the central book after accruing fees and reserving any matured claim for this question.
	function accrueSettlementCollateral() external payable {
		uint256 previousTimestamp = lastSettlementSecurityPoolTime;
		_synchronizeSettlement(false);
		if (lastSettlementSecurityPoolTime != previousTimestamp) _emitAccountingCheckpoint(AccountingReason.Accrual);
	}

	function setSecurityPoolCustody(address custody) external {
		IQuestionLedger pool = IQuestionLedger(payable(address(this)));
		require(msg.sender == pool.securityPoolFactory().securityPoolOf(pool), 'Only security pool');
		require(custody != address(0) && securityPoolCustody == address(0), 'Custody already bound');
		securityPoolCustody = custody;
		securityPoolAccounting = ISecurityPoolAccounting(msg.sender);
		_synchronizeSettlement(true);
	}

	function creditEscalationSurplus(ReputationToken repToken, uint256 amountAttoRep) external {
		require(msg.sender == address(escalationGame), 'Only escalation game');
		IERC20(address(repToken)).safeTransfer(address(securityPoolAccounting), amountAttoRep);
		ISecurityPoolSettlement(address(securityPoolAccounting)).onQuestionRepIncome(amountAttoRep);
	}

	function burnEscalationWinnerHaircut(Zoltar zoltar, ReputationToken repToken, uint248 universeId, uint256 amountAttoRep) external {
		require(msg.sender == address(escalationGame), 'Only escalation game');
		if (address(repToken) == address(zoltar.genesisReputationToken()))
			IERC20(address(repToken)).safeApprove(address(zoltar), amountAttoRep);
		zoltar.burnRep(universeId, amountAttoRep);
	}

	/// @dev The host supplies its own immutables. Without a game, the host's `isEscalationResolved` is `hasInheritedForkOutcome`.
	function createCompleteSet(ISecurityPoolFactory securityPoolFactory, bool hasInheritedForkOutcome, ZoltarQuestionData questionData, uint256 questionId, uint256 cash) external returns (uint256 completeSetsToMintAttoShares) {
		require(!awaitingForkContinuation, 'Fork await');
		// The factory binds custody in the same transaction that deploys a security pool ledger.
		address securityPool = securityPoolFactory.securityPoolOf(IQuestionLedger(payable(address(this))));
		require(msg.sender == ISecurityPoolPurchaseAuthority(securityPool).services(), 'Use security pool purchase');
		require(address(escalationGame) == address(0), 'Escalation mint closed');
		if (cash == 0 || hasInheritedForkOutcome) revert('Settlement unavailable');
		require(block.timestamp < questionData.getQuestionEndDate(questionId), 'Question ended');
		(
			completeSetsToMintAttoShares,
			shareTokenSupplyAttoShares,
			settlementCollateralAttoEth
		) = ISecurityPoolSettlement(address(securityPoolAccounting)).mintQuestionSettlement(cash);
		emit CompleteSetCreated(msg.sender, cash, completeSetsToMintAttoShares, shareTokenSupplyAttoShares, settlementCollateralAttoEth);
	}

	function _redeemSecurityPoolSettlement(address recipient, uint256 burnedShares) private returns (uint256 paidCashAttoEth) {
		if (burnedShares == 0) return 0;
		(paidCashAttoEth, shareTokenSupplyAttoShares, settlementCollateralAttoEth) = ISecurityPoolSettlement(address(securityPoolAccounting)).redeemQuestionSettlement(recipient, burnedShares);
	}

	/// @notice Pool delegatecall target: deposits the caller's wallet REP into the escalation game, deploying the game if needed.
	/// @dev With `requireLead`, reverts unless the deposit leads outright or fills its non-decision threshold.
	/// The host supplies its own immutables; a direct call fails on this contract's unbound custody.
	function depositWalletRep(WalletDepositContext calldata context, BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, bool requireLead) external {
		Zoltar zoltar = context.zoltar;
		uint248 universeId = context.universeId;
		_requireUnforkedOperational(zoltar.getForkTime(universeId));
		require(!awaitingForkContinuation, 'Fork await');
		if (address(escalationGame) == address(0)) {
			require(block.timestamp >= context.questionData.getQuestionEndDate(context.questionId), 'Question active');
			escalationGame = context.escalationGameFactory.deployEscalationGame(context.initialEscalationGameDepositAttoRep, zoltar.getNonDecisionThresholdAttoRep(universeId));
			emit EscalationGameSet(escalationGame);
		}
		(uint256 depositedAttoRep, uint256 resultingCumulativeAttoRep) = requireLead
			? escalationGame.previewLeadingDepositOnOutcome(outcome, maximumDepositAttoRep)
			: escalationGame.previewDepositOnOutcome(outcome, maximumDepositAttoRep);
		// Wallet funding enters dispute escrow directly and never acquires pool backing or capacity.
		IERC20(address(context.repToken)).safeTransferFrom(msg.sender, address(escalationGame), depositedAttoRep);
		escalationGame.recordDepositFromQuestionLedger(msg.sender, outcome, depositedAttoRep, resultingCumulativeAttoRep);
	}

	/// @notice Pool delegatecall target: resumes the paused fork-continuation escalation game and clears the awaiting flag.
	/// @dev This is permissionless for liveness. The immutable carry commitment was
	/// installed during child initialization, so resumption does no unbounded work.
	function resumeForkedEscalationGame() external {
		if (!awaitingForkContinuation || systemState != SystemState.Operational)
			revert('Fork continuation unavailable');
		// A successful resume always records a nonzero native resume time.
		escalationGame.resumeFromFork();
		awaitingForkContinuation = false;
		emit AwaitingForkContinuationSet(false);
		_synchronizeSettlement(true);
	}

	/// @notice Pool delegatecall target: burns `redeemer`'s winning shares and returns the settlement collateral owed.
	function redeemShares(IShareToken shareToken, IQuestionForker forker, uint248 universeId, address redeemer) external returns (uint256 winningSharesBurnedAttoShares, uint256 settlementCollateralRedeemedAttoEth) {
		BinaryOutcomes.BinaryOutcome outcome = forker.getQuestionOutcome(IQuestionLedger(payable(address(this))));
		require(outcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		uint256 tokenId = shareToken.getTokenId(universeId, outcome);
		winningSharesBurnedAttoShares = shareToken.burnTokenId(tokenId, redeemer);
		return (winningSharesBurnedAttoShares, _redeemSecurityPoolSettlement(redeemer, winningSharesBurnedAttoShares));
	}

	/// @notice Pool delegatecall target: burns `redeemer`'s complete sets and returns the settlement collateral owed.
	function redeemCompleteSet(IShareToken shareToken, uint248 universeId, address redeemer, uint256 amountAttoShares) external returns (uint256 settlementCollateralRedeemedAttoEth) {
		shareToken.burnCompleteSets(universeId, redeemer, amountAttoShares);
		return _redeemSecurityPoolSettlement(redeemer, amountAttoShares);
	}
}
