// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { EscalationGameCarry } from './EscalationGameCarry.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { ISecurityPoolReporterLedger } from '../interfaces/ISecurityPoolReporterLedger.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { ISecurityPoolForkCoordinator } from '../interfaces/ISecurityPoolForkCoordinator.sol';
import { IEscalationGameCarrySource } from '../interfaces/IEscalationGame.sol';
import {
	Deposit,
	MAX_DEPOSITS_PER_OUTCOME,
	NonDecisionState,
	OutcomeState,
	depositIdOf
} from './EscalationGameTypes.sol';

/// @dev Deposit recording, fork-carry installation, continuation resume and ordinary settlement.
abstract contract EscalationGameDeposits is EscalationGameCarry {
	function _settleOrdinaryGame(bool releaseSurplus) internal returns (uint256) {
		require(!forkContinuation && nonDecisionState == NonDecisionState.None, 'Not ordinary settlement');
		address ledger = address(questionLedger());
		ISecurityPoolReporterLedger custody;
		if (!ordinarySettlementInitialized) {
			BinaryOutcomes.BinaryOutcome outcome = getFinalQuestionResolution();
			require(outcome != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
			uint256 winningPrincipal = outcomeState[uint8(outcome)].balanceAttoRep;
			(uint256 payout, uint256 burn) = EscalationGameMath.computeOrdinaryWinningWithdrawal(winningPrincipal, winningPrincipal, getBindingCapitalAttoRep(), winningPrincipal);
			ordinaryWinningReserveAttoRep = payout + burn;
			custody = EscalationGameRepCustody.ledger(ledger);
			require(EscalationGameRepCustody.balance(custody) >= ordinaryWinningReserveAttoRep, 'Winner reserve underfunded');
			ordinarySettlementOutcome = outcome;
			ordinarySettlementInitialized = true;
			emit OrdinarySettlementInitialized(outcome, winningPrincipal, ordinaryWinningReserveAttoRep);
		}
		if (!releaseSurplus) return 0;
		if (address(custody) == address(0)) custody = EscalationGameRepCustody.ledger(ledger);
		uint256 amount = EscalationGameRepCustody.balance(custody) - ordinaryWinningReserveAttoRep;
		if (amount == 0) return 0;
		EscalationGameRepCustody.transfer(custody, ledger, amount);
		IQuestionLedger(ledger).burnEscalationWinnerHaircut(amount);
		emit OrdinaryResidualRepBurned(amount);
		return amount;
	}

	/// @dev Copies the per-outcome carried principal and resolution balances of `sourceGame`, the game this fork
	/// continuation continues. The source's universe has forked, so its deposits, and those of every game it
	/// continues, are complete; claims read them from those games. The forker names the source from the security
	/// pool reporter ledger.
	function _installForkCarry() internal {
		address source = sourceGame;
		uint256[3] memory carryTotalsAttoRep = IEscalationGameCarrySource(source).getCarryTotalsAttoRep();
		uint256[3] memory resolutionBalancesAttoRep = IEscalationGameCarrySource(source).getOutcomeBalancesAttoRep();
		for (uint8 index = 0; index < 3; index++) {
			OutcomeState storage state = outcomeState[index];
			state.balanceAttoRep = resolutionBalancesAttoRep[index];
			state.inheritedUnresolvedTotalAttoRep = carryTotalsAttoRep[index];
		}
		// The refreshed cache is the inherited median; two balances reach the threshold exactly when it does.
		_refreshCurveCrossing();
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.InheritedThresholdTie;
			emit InheritedThresholdTie(source);
		}
	}

	/// @dev Records the deposit of `amountAttoRep` the question ledger already moved into the game for `depositor`
	/// on `outcome` and returns its deposit id. The question ledger previews this exact deposit earlier in the same
	/// call; the preview enforces the open game, its start bond, the room left and the tie trim.
	function _recordDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) internal returns (uint256 depositId) {
		address ledger = address(questionLedger());
		// Indexing outcomeState panics for None.
		require(outcomeState[uint8(outcome)].balanceAttoRep < nonDecisionThresholdAttoRep, 'Outcome full');
		uint256 minimumBefore = _minimumOutcomeBalance();
		// Continuations register before resuming. Ordinary games register on their first deposit.
		bool firstOrdinaryDeposit = !forkContinuation && !_hasLocalDeposits();
		depositId = _appendDeposit(depositor, outcome, amountAttoRep, expectedCumulativeRepAmountAttoRep);
		address authority = EscalationGameRepCustody.securityPool(ledger);
		// An accepted deposit leaves the question open, so the curve has not passed the median: its crossing, the new
		// deadline, is never before now. The reporter ledger still rejects an elapsed deadline.
		uint48 reporterFinalAfter = _reporterFinalAfter(finalAfter());
		if (firstOrdinaryDeposit) ISecurityPool(authority).registerReporterGame(address(this));
		EscalationGameRepCustody.receiveDeposit(authority, address(repToken()), amountAttoRep, reporterFinalAfter);
		// No token transfer or surplus burn runs until the new principal is credited.
		_accrueOrdinarySurplus(ledger, minimumBefore);
		ISecurityPool(authority).onQuestionFinalityChanged(reporterFinalAfter);
		IQuestionLedger(ledger).refreshSecurityPoolFees();
	}

	function _refreshCurveCrossing() private {
		uint256 binding = getBindingCapitalAttoRep();
		if (binding == cachedBindingCapitalAttoRep) return;
		cachedBindingCapitalAttoRep = binding;
		cachedFinalityElapsed = computeCurveFinalityElapsed();
	}

	function _appendDeposit(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeRepAmountAttoRep) private returns (uint256 depositId) {
		uint8 outcomeIndex = uint8(outcome);
		OutcomeState storage selectedOutcomeState = outcomeState[outcomeIndex];
		selectedOutcomeState.balanceAttoRep = expectedCumulativeRepAmountAttoRep;
		_refreshCurveCrossing();
		localUnresolvedPrincipalByDepositor[depositor][outcomeIndex] += amountAttoRep;

		uint256 depositIndex = selectedOutcomeState.deposits.length;
		require(depositIndex < MAX_DEPOSITS_PER_OUTCOME, 'Deposit index high');
		depositId = depositIdOf(address(this), outcomeIndex, depositIndex);
		selectedOutcomeState.deposits.push(Deposit({depositor: depositor, amountAttoRep: amountAttoRep, cumulativeAmountAttoRep: expectedCumulativeRepAmountAttoRep}));
		selectedOutcomeState.localUnresolvedTotalAttoRep += amountAttoRep;

		emit DepositOnOutcome(depositor, outcome, amountAttoRep, depositIndex, expectedCumulativeRepAmountAttoRep, _escrowedRepOfDepositor(depositor));
		// The cache was refreshed after this balance write, so it is the current median.
		if (cachedBindingCapitalAttoRep >= nonDecisionThresholdAttoRep) {
			nonDecisionState = NonDecisionState.Local;
			nonDecisionTime = EscalationGameRepCustody.securityPoolTime(address(questionLedger()));
			emit NonDecisionReached(nonDecisionTime);
		}
	}

	/// @dev In an ordinary game the minimum outcome balance is lost whichever outcome wins, so it is
	/// burned as it grows (#1824). Ordinary balances only rise, each deposit raises one outcome and every
	/// deposit runs this burn, so the minimum before the deposit is exactly what earlier deposits already
	/// burned. Fork continuations skip it: a fork-fixed outcome can win holding the minimum balance, and
	/// the other outcomes' escrow repays the principal the parent game already burned.
	function _accrueOrdinarySurplus(address ledger, uint256 minimumBefore) private {
		if (forkContinuation) return;
		uint256 minimumBalance = _minimumOutcomeBalance();
		uint256 amount = minimumBalance - minimumBefore;
		if (amount == 0) return;
		EscalationGameRepCustody.transfer(ledger, ledger, amount);
		IQuestionLedger(ledger).burnEscalationWinnerHaircut(amount);
		emit EscalationSurplusBurned(amount, minimumBalance);
	}

	function _hasLocalDeposits() private view returns (bool) {
		return
			outcomeState[0].deposits.length != 0 ||
			outcomeState[1].deposits.length != 0 ||
			outcomeState[2].deposits.length != 0;
	}

	function _minimumOutcomeBalance() private view returns (uint256 minimumBalance) {
		minimumBalance = outcomeState[0].balanceAttoRep;
		if (outcomeState[1].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[1].balanceAttoRep;
		if (outcomeState[2].balanceAttoRep < minimumBalance) minimumBalance = outcomeState[2].balanceAttoRep;
	}

	/// @dev Resumes a paused fork-continuation game. The forker starts the continuation, with its carry, and resumes
	/// it in one transaction, and nothing moves the question's reporter escrow in between, so the inherited backing
	/// is still in custody. The ledger resumes only in an operational branch, whose clock already runs on the
	/// continued timeline.
	function _resumeFromFork() internal {
		require(forkContinuation, 'No fork mode');
		require(!forkResumed, 'Fork resumed');
		forkResumed = true;
		address ledger = address(questionLedger());
		(ISecurityPoolForkCoordinator clock, uint248 universe) = _clock();
		uint48 current = clock.securityPoolTime(universe);
		// A forked universe activates only a question already final there, and its reporter book is sealed: only a
		// live universe schedules an open deadline.
		if (_getUniverseForkTime() == 0) {
			uint256 deadline = _finalAfter(clock, universe);
			if (deadline >= current) EscalationGameRepCustody.scheduleFinality(ledger, _reporterFinalAfter(deadline));
		}
		IQuestionLedger(ledger).refreshSecurityPoolFees();
		emit ForkContinuationResumed(current);
	}

	/// @dev The reporter deadline is the game's `finalAfter`, passed in by callers that already read it, once a
	/// fixed outcome or a strict local leader can win; otherwise none is scheduled.
	function _reporterFinalAfter(uint256 gameFinalAfter) private view returns (uint48) {
		uint256 deadline;
		if (
			fixedQuestionOutcome != BinaryOutcomes.BinaryOutcome.None ||
			(nonDecisionState == NonDecisionState.None && _strictStakeLeader() != BinaryOutcomes.BinaryOutcome.None)
		) deadline = gameFinalAfter;
		require(deadline <= type(uint48).max, 'Reporter finality time too high');
		return uint48(deadline);
	}
}
