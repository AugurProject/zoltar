// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameStorage } from './EscalationGameStorage.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { ISecurityPoolReporterLedger } from './interfaces/ISecurityPoolReporterLedger.sol';
import { ISecurityPool } from './interfaces/ISecurityPool.sol';
import { ISecurityPoolForkCoordinator } from './interfaces/ISecurityPoolForkCoordinator.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { IEscalationGameEvents } from './interfaces/IEscalationGame.sol';
import {
	IEscalationGameCarrySource,
	IEscalationGameDepositContext
} from './interfaces/IEscalationGameDelegateContexts.sol';
import {
	Deposit,
	MAX_DEPOSITS_PER_OUTCOME,
	NonDecisionState,
	OutcomeState,
	depositIdOf
} from './EscalationGameTypes.sol';

contract EscalationGameDepositDelegate is EscalationGameStorage, IEscalationGameEvents {
	function settleOrdinaryGame(bool releaseSurplus) external returns (uint256) {
		require(!forkContinuation && nonDecisionState == NonDecisionState.None, 'Not ordinary settlement');
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		address questionLedger = game.questionLedger();
		ISecurityPoolReporterLedger custody;
		if (!ordinarySettlementInitialized) {
			BinaryOutcomes.BinaryOutcome outcome = game.getFinalQuestionResolution();
			require(outcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
			uint256 winningPrincipal = outcomeState[uint8(outcome)].balanceAttoRep;
			(uint256 payout, uint256 burn) = EscalationGameMath.computeOrdinaryWinningWithdrawal(winningPrincipal, winningPrincipal, game.getBindingCapitalAttoRep(), winningPrincipal);
			ordinaryWinningReserveAttoRep = payout + burn;
			custody = EscalationGameRepCustody.ledger(questionLedger);
			require(EscalationGameRepCustody.balance(custody) >= ordinaryWinningReserveAttoRep, 'Winner reserve underfunded');
			ordinarySettlementOutcome = outcome;
			ordinarySettlementInitialized = true;
			totalDisputeStakedAttoRep = winningPrincipal;
			emit OrdinarySettlementInitialized(outcome, winningPrincipal, ordinaryWinningReserveAttoRep);
		}
		if (!releaseSurplus) return 0;
		if (address(custody) == address(0)) custody = EscalationGameRepCustody.ledger(questionLedger);
		uint256 amount = EscalationGameRepCustody.balance(custody) - ordinaryWinningReserveAttoRep;
		if (amount == 0) return 0;
		EscalationGameRepCustody.transfer(custody, questionLedger, amount);
		IQuestionLedger(questionLedger).burnEscalationWinnerHaircut(amount);
		emit OrdinaryResidualRepBurned(amount);
		return amount;
	}

	/// @notice Question-ledger-only delegate target: copies the per-outcome carried principal and resolution balances of
	/// `source`, the game this fork continuation continues.
	/// @dev The source's universe has forked, so its deposits, and those of every game it continues, are
	/// complete; claims read them from those games. The forker names `source` from the security pool reporter ledger.
	function initializeForkCarry(address source) external {
		require(msg.sender == IEscalationGameDepositContext(address(this)).questionLedger(), 'Only question ledger');
		require(forkContinuation, 'No fork mode');
		require(sourceGame == address(0), 'Carry initialized');
		require(source != address(0) && source != address(this), 'Bad source game');
		sourceGame = source;
		uint256[3] memory carryTotalsAttoRep = IEscalationGameCarrySource(source).getCarryTotalsAttoRep();
		uint256[3] memory resolutionBalancesAttoRep = IEscalationGameCarrySource(source).getOutcomeBalancesAttoRep();
		uint256 totalCarryAttoRep;
		for (uint8 index = 0; index < 3; index++) {
			OutcomeState storage state = outcomeState[index];
			state.balanceAttoRep = resolutionBalancesAttoRep[index];
			state.inheritedUnresolvedTotalAttoRep = carryTotalsAttoRep[index];
			totalCarryAttoRep += carryTotalsAttoRep[index];
		}
		// No deposit can precede the installed carry, so inherited backing is the whole escrow.
		forkCarryDisputeStakedAttoRep = forkCarryInitialBackingAttoRep;
		totalDisputeStakedAttoRep = forkCarryInitialBackingAttoRep;
		forkCarryRequiresBacking = totalCarryAttoRep > 0;
		// The refreshed cache is the inherited median; two balances reach the threshold exactly when it does.
		_refreshCurveCrossing();
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.InheritedThresholdTie;
			emit InheritedThresholdTie(source);
		}
	}

	/// @notice Game delegatecall target: records the deposit of `amountAttoRep` the question ledger already moved into the
	/// game for `depositor` on `outcome` and returns its deposit id.
	/// @dev The game admits only its question ledger, which previews this exact deposit earlier in the same call; the
	/// preview enforces the open game, its start bond, the room left and the tie trim.
	function recordDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) external returns (uint256 depositId) {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		address questionLedger = game.questionLedger();
		// Indexing outcomeState panics for None.
		require(outcomeState[uint8(outcome)].balanceAttoRep < nonDecisionThresholdAttoRep, 'Outcome full');
		uint256 minimumBefore = _minimumOutcomeBalance();
		// Continuations register before resuming. Ordinary games register on their first deposit.
		bool firstOrdinaryDeposit = !forkContinuation && _depositCount() == 0;
		depositId = _appendDeposit(depositor, outcome, amountAttoRep, expectedCumulativeRepAmountAttoRep);
		address authority = EscalationGameRepCustody.securityPool(questionLedger);
		uint48 finalAfter = EscalationGameRepCustody.normalizeFinalAfter(_reporterFinalAfter());
		if (firstOrdinaryDeposit) ISecurityPool(authority).registerReporterGame(address(this));
		EscalationGameRepCustody.receiveDeposit(authority, questionLedger, game.repToken(), amountAttoRep, finalAfter);
		// No token transfer or surplus burn runs until the new principal is credited.
		_accrueOrdinarySurplus(questionLedger, minimumBefore);
		ISecurityPool(authority).onQuestionFinalityChanged(finalAfter);
		IQuestionLedger(questionLedger).refreshSecurityPoolFees();
	}

	function _refreshCurveCrossing() private {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		uint256 binding = game.getBindingCapitalAttoRep();
		if (binding == cachedBindingCapitalAttoRep) return;
		cachedBindingCapitalAttoRep = binding;
		cachedFinalityElapsed = game.computeCurveFinalityElapsed();
	}

	function _appendDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) private returns (uint256 depositId) {
		uint8 outcomeIndex = uint8(outcome);
		OutcomeState storage selectedOutcomeState = outcomeState[outcomeIndex];
		selectedOutcomeState.balanceAttoRep = expectedCumulativeRepAmountAttoRep;
		_refreshCurveCrossing();
		totalDisputeStakedAttoRep += amountAttoRep;
		localUnresolvedPrincipalByDepositor[depositor][outcomeIndex] += amountAttoRep;

		uint256 depositIndex = selectedOutcomeState.deposits.length;
		require(depositIndex < MAX_DEPOSITS_PER_OUTCOME, 'Deposit index high');
		depositId = depositIdOf(address(this), outcomeIndex, depositIndex);
		selectedOutcomeState.deposits.push(Deposit({depositor: depositor, amountAttoRep: amountAttoRep, cumulativeAmountAttoRep: expectedCumulativeRepAmountAttoRep}));
		selectedOutcomeState.localUnresolvedTotalAttoRep += amountAttoRep;

		emit DepositOnOutcome(depositor, outcome, amountAttoRep, depositIndex, expectedCumulativeRepAmountAttoRep, _escrowedRepOfDepositor(depositor), totalDisputeStakedAttoRep);
		// The cache was refreshed after this balance write, so it is the current median.
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.Local;
			nonDecisionTimestamp = block.timestamp;
			emit NonDecisionReached(nonDecisionTimestamp);
		}
	}

	/// @dev In an ordinary game the minimum outcome balance is lost whichever outcome wins, so it is
	/// burned as it grows (#1824). Ordinary balances only rise, each deposit raises one outcome and every
	/// deposit runs this burn, so the minimum before the deposit is exactly what earlier deposits already
	/// burned. Fork continuations skip it: a fork-fixed outcome can win holding the minimum balance, and
	/// the other outcomes' escrow repays the principal the parent game already burned.
	function _accrueOrdinarySurplus(address questionLedger, uint256 minimumBefore) private {
		if (forkContinuation) return;
		uint256 minimumBalance = _minimumOutcomeBalance();
		uint256 amount = minimumBalance - minimumBefore;
		if (amount == 0) return;
		EscalationGameRepCustody.transfer(questionLedger, questionLedger, amount);
		IQuestionLedger(questionLedger).burnEscalationWinnerHaircut(amount);
		emit EscalationSurplusBurned(amount, minimumBalance);
	}

	function _depositCount() private view returns (uint256) {
		return outcomeState[0].deposits.length + outcomeState[1].deposits.length + outcomeState[2].deposits.length;
	}

	function _minimumOutcomeBalance() private view returns (uint256 minimumBalance) {
		minimumBalance = outcomeState[0].balanceAttoRep;
		if (outcomeState[1].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[1].balanceAttoRep;
		if (outcomeState[2].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[2].balanceAttoRep;
	}

	/// @notice Game delegatecall target, question-ledger-only: resumes a paused fork-continuation game once its carry funding is complete.
	function resumeFromFork() external {
		IEscalationGameDepositContext game = IEscalationGameDepositContext(address(this));
		address questionLedger = game.questionLedger();
		require(msg.sender == questionLedger, 'Only question ledger');
		require(forkContinuation, 'No fork mode');
		require(forkResumedAt == 0, 'Fork resumed');
		// Funding is incomplete until the inherited carry is installed.
		require(game.isForkCarryFundingComplete(), 'Fork carry underfunded');
		uint248 universeId = IQuestionLedger(questionLedger).universeId();
		ISecurityPoolForkCoordinator clock = ISecurityPool(EscalationGameRepCustody.securityPool(questionLedger)).forkController();
		uint48 securityPoolTimeAnchor = clock.securityPoolTimeForNative(universeId, 0);
		forkResumedAt = clock.nativeTimeForSecurityPoolTime(universeId, securityPoolTimeAnchor);
		require(block.timestamp >= forkResumedAt, 'Security pool response period has not started');
		if (game.getEscalationGameEndDate() >= block.timestamp)
			EscalationGameRepCustody.scheduleFinality(questionLedger, _reporterFinalAfter());
		IQuestionLedger(questionLedger).refreshSecurityPoolFees();
		emit ForkContinuationResumed(forkResumedAt);
	}

	function _reporterFinalAfter() private view returns (uint48) {
		uint256 finalAfter;
		if (
			fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None ||
			(nonDecisionState == NonDecisionState.None && _strictStakeLeader() != BinaryOutcomes.BinaryOutcome.None)
		) finalAfter = IEscalationGameDepositContext(address(this)).getEscalationGameEndDate();
		require(finalAfter <= type(uint48).max, 'Reporter finality timestamp too high');
		return uint48(finalAfter);
	}
}
