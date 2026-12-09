// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameCarry } from './EscalationGameCarry.sol';
import { Deposit, NonDecisionState } from './EscalationGameTypes.sol';
import { EscalationGameDepositDelegate } from './EscalationGameDepositDelegate.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { ISecurityPoolReporterLedger } from './interfaces/ISecurityPoolReporterLedger.sol';

abstract contract EscalationGameSettlement is EscalationGameCarry {
	function getLocalUnresolvedPrincipalByVaultAndOutcome(address vault, BinaryOutcomes.BinaryOutcome outcome) external view returns (uint256) {
		require(outcome != BinaryOutcomes.BinaryOutcome.None, 'No outcome');
		if (_isRetiredOrdinaryOutcome(uint8(outcome))) return 0;
		return localUnresolvedPrincipalByDepositor[vault][uint8(outcome)];
	}

	/// @notice Pays a winning claim of `originGame`'s deposit `depositIndex` on `outcome`, carried into this continuation.
	function claimCarriedDeposit(address originGame, BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex)
		external
		onlyQuestionLedger
		returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep)
	{
		BinaryOutcomes.BinaryOutcome questionResolution = getFinalQuestionResolution();
		require(questionResolution != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		require(outcome == questionResolution, 'Not winning outcome');
		uint8 outcomeIndex = uint8(outcome);
		(Deposit memory deposit, uint256 depositId) = _consumeCarriedDeposit(outcomeIndex, originGame, depositIndex);
		depositor = deposit.depositor;
		originalDepositAmountAttoRep = deposit.amountAttoRep;
		uint256 burnAmountAttoRep;
		(amountToWithdrawAttoRep, burnAmountAttoRep) = _computeWinningWithdrawal(outcomeIndex, deposit.amountAttoRep, deposit.cumulativeAmountAttoRep);
		_releaseCarriedBacking(depositor, amountToWithdrawAttoRep, burnAmountAttoRep);
		if (winnerHaircutPaidByFork) emit WinningHaircutPrepaid(outcome, depositId, burnAmountAttoRep);
		else _burnRep(burnAmountAttoRep);
		emit ClaimDeposit(depositor, outcome, depositId, originalDepositAmountAttoRep, amountToWithdrawAttoRep, winnerHaircutPaidByFork ? 0 : burnAmountAttoRep, true);
	}

	function claimLocalDeposit(uint256 depositIndex, BinaryOutcomes.BinaryOutcome outcome)
		public
		onlyQuestionLedger
		returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep)
	{
		require(nonDecisionState == NonDecisionState.None, 'Non-decision done');
		BinaryOutcomes.BinaryOutcome questionResolution = getFinalQuestionResolution();
		require(questionResolution != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		if (!forkContinuation) {
			// Settlement fixes the final resolution, which cannot change once an ordinary game is final.
			_settleOrdinaryGame(false);
			if (outcome != questionResolution) {
				Deposit[] storage deposits = outcomeState[uint8(outcome)].deposits;
				require(depositIndex < deposits.length, 'Bad deposit index');
				return (deposits[depositIndex].depositor, 0, deposits[depositIndex].amountAttoRep);
			}
		}
		if (outcome == questionResolution) return _claimDepositForWinning(depositIndex, outcome);
		(Deposit memory deposit, uint256 depositId) = _consumeLocalDeposit(uint8(outcome), depositIndex);
		emit LosingDepositSettled(depositId, deposit.depositor, outcome, deposit.amountAttoRep);
		_releaseLocalEscrow(deposit.depositor, deposit.amountAttoRep);
		return (deposit.depositor, 0, deposit.amountAttoRep);
	}

	function sweepResidualRepToQuestionLedger() external {
		BinaryOutcomes.BinaryOutcome questionResolution = getFinalQuestionResolution();
		require(questionResolution != BinaryOutcomes.BinaryOutcome.None, 'Question not final');
		if (!forkContinuation) {
			require(_settleOrdinaryGame(true) > 0, 'No sweepable REP');
			return;
		}
		// A continuation never settles as an ordinary game, and once final only the
		// resolved outcome keeps its inherited principal.
		require(outcomeState[uint8(questionResolution)].inheritedUnresolvedTotalAttoRep + outcomeState[0].localUnresolvedTotalAttoRep + outcomeState[1].localUnresolvedTotalAttoRep + outcomeState[2].localUnresolvedTotalAttoRep == 0, 'Principal remains');
		// Logical escrow is the remaining inherited backing plus local unresolved
		// principal, and no local principal remains, so it is all inherited backing.
		uint256 reconciledEscrow = forkCarryDisputeStakedAttoRep;
		totalDisputeStakedAttoRep = 0;
		forkCarryDisputeStakedAttoRep = 0;
		uint256 amountAttoRep = getDisputeBackingAttoRep();
		require(amountAttoRep > 0 || reconciledEscrow > 0, 'No sweepable REP');
		if (amountAttoRep == 0) return;
		// Continuation backing predates every child-local owner class. Burning its
		// terminal residual prevents both late capture and ownerless stranding.
		_burnRep(amountAttoRep);
		emit ForkContinuationResidualRepBurned(amountAttoRep);
	}

	function settleOrdinaryGame() external {
		_settleOrdinaryGame(true);
	}

	function _settleOrdinaryGame(bool releaseSurplus) private returns (uint256) {
		return
			abi.decode(_delegateDepositCall(abi.encodeCall(EscalationGameDepositDelegate.settleOrdinaryGame, (releaseSurplus))), (uint256));
	}

	/// @dev Ordinary games were settled by the caller, so their winning outcome is already fixed.
	function _claimDepositForWinning(uint256 depositIndex, BinaryOutcomes.BinaryOutcome outcome) private returns (address depositor, uint256 amountToWithdrawAttoRep, uint256 originalDepositAmountAttoRep) {
		(Deposit memory deposit, uint256 depositId) = _consumeLocalDeposit(uint8(outcome), depositIndex);
		depositor = deposit.depositor;
		originalDepositAmountAttoRep = deposit.amountAttoRep;
		uint256 burnAmountAttoRep;
		(amountToWithdrawAttoRep, burnAmountAttoRep) = _computeWinningWithdrawal(uint8(outcome), deposit.amountAttoRep, deposit.cumulativeAmountAttoRep);
		if (ordinarySettlementInitialized) ordinaryWinningReserveAttoRep -= amountToWithdrawAttoRep + burnAmountAttoRep;
		_releaseLocalEscrow(depositor, originalDepositAmountAttoRep);
		_burnRep(burnAmountAttoRep);
		emit ClaimDeposit(depositor, outcome, depositId, originalDepositAmountAttoRep, amountToWithdrawAttoRep, burnAmountAttoRep, true);
		_transferRep(depositor, amountToWithdrawAttoRep);
	}

	/// @dev Pays a carried claim and retires the inherited backing it spends; a prepaid haircut spends none.
	function _releaseCarriedBacking(address depositor, uint256 amountAttoRep, uint256 burnAmountAttoRep) private {
		uint256 backingConsumed = amountAttoRep + (winnerHaircutPaidByFork ? 0 : burnAmountAttoRep);
		// Losing local principal may already be settled while its tokens still fund
		// this reward. Check actual expenditure against tokens, not logical escrow.
		ISecurityPoolReporterLedger custody = EscalationGameRepCustody.ledger(address(questionLedger()));
		require(EscalationGameRepCustody.balance(custody) >= backingConsumed, 'Escrow low');
		uint256 inheritedBackingConsumed =
			backingConsumed < forkCarryDisputeStakedAttoRep ? backingConsumed : forkCarryDisputeStakedAttoRep;
		forkCarryDisputeStakedAttoRep -= inheritedBackingConsumed;
		totalDisputeStakedAttoRep -= inheritedBackingConsumed;
		EscalationGameRepCustody.transfer(custody, depositor, amountAttoRep);
	}
}
