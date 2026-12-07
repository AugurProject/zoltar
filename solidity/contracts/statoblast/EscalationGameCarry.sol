// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Pagination } from '../Pagination.sol';

import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameCalculations } from './EscalationGameCalculations.sol';
import { EscalationGameDepositDelegate } from './EscalationGameDepositDelegate.sol';
import { Deposit, OutcomeState, OutcomeStateView, depositIdOf } from './EscalationGameTypes.sol';
import { IEscalationGameCarrySource } from './interfaces/IEscalationGameDelegateContexts.sol';

abstract contract EscalationGameCarry is EscalationGameCalculations {
	/// @notice Question-ledger-only: copies the per-outcome carried principal and balances of `source`, the game this continuation continues.
	function initializeForkCarry(address source) external {
		_delegateDepositCall(abi.encodeCall(EscalationGameDepositDelegate.initializeForkCarry, (source)));
	}

	/// @notice True once a fork continuation has its inherited carry; an ordinary game never has one.
	function forkCarryInitialized() public view returns (bool) {
		return sourceGame != address(0);
	}

	function getOutcomeState(BinaryOutcomes.BinaryOutcome outcome) external view returns (OutcomeStateView memory stateView) {
		if (outcome == BinaryOutcomes.BinaryOutcome.None) return stateView;
		uint8 outcomeIndex = uint8(outcome);
		OutcomeState storage state = outcomeState[outcomeIndex];
		stateView.balanceAttoRep = state.balanceAttoRep;
		stateView.inheritedUnresolvedTotalAttoRep = _getEffectiveInheritedUnresolvedTotalAttoRep(outcomeIndex);
		stateView.localUnresolvedTotalAttoRep =
			_isRetiredOrdinaryOutcome(outcomeIndex) ? 0 : state.localUnresolvedTotalAttoRep;
		stateView.depositCount = state.deposits.length;
	}

	/// @notice Per-outcome principal a fork continuation of this game inherits: carried plus local, unconsumed.
	function getCarryTotalsAttoRep() public view returns (uint256[3] memory carryTotalsAttoRep) {
		for (uint8 outcomeIndex = 0; outcomeIndex < 3; outcomeIndex++) {
			if (_isRetiredOrdinaryOutcome(outcomeIndex)) continue;
			carryTotalsAttoRep[outcomeIndex] =
				_getEffectiveInheritedUnresolvedTotalAttoRep(outcomeIndex) +
				outcomeState[outcomeIndex].localUnresolvedTotalAttoRep;
		}
	}

	function isForkCarryFundingComplete() public view returns (bool) {
		if (forkContinuation && !forkCarryInitialized()) return false;
		if (!forkCarryRequiresBacking) return true;
		// The canonical factory binds this inventory to the parent's actual escrow
		// after irrevocable source surplus and any native fork burn. Outcome
		// principals are mutually exclusive, so their sum is not the funding requirement.
		return getDisputeBackingAttoRep() >= forkCarryInitialBackingAttoRep;
	}

	/// @notice This game's own deposit `depositIndex` on `outcome`, as accepted; consumption is tracked by `isConsumed`.
	function getDeposit(BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex) external view returns (Deposit memory) {
		Deposit[] storage deposits = outcomeState[uint8(outcome)].deposits;
		require(depositIndex < deposits.length, 'Bad deposit index');
		return deposits[depositIndex];
	}

	/// @notice A page of this game's own deposits on `outcome`, in arrival order, as accepted.
	function getDeposits(BinaryOutcomes.BinaryOutcome outcome, uint256 startIndex, uint256 numberOfEntries) external view returns (Deposit[] memory page) {
		if (outcome == BinaryOutcomes.BinaryOutcome.None) return new Deposit[](0);
		Deposit[] storage deposits = outcomeState[uint8(outcome)].deposits;
		uint256 endIndex = Pagination.sliceEnd(startIndex, numberOfEntries, deposits.length);
		page = new Deposit[](endIndex - startIndex);
		for (uint256 index = startIndex; index < endIndex; index++) {
			page[index - startIndex] = deposits[index];
		}
	}

	function getDepositCount(BinaryOutcomes.BinaryOutcome outcome) external view returns (uint256) {
		if (outcome == BinaryOutcomes.BinaryOutcome.None) return 0;
		return outcomeState[uint8(outcome)].deposits.length;
	}

	/// @notice Whether a claim or settlement in this game consumed `depositId`, one of its own deposits or a carried one.
	/// @dev A losing deposit of a settled ordinary game is retired without being consumed.
	function isConsumed(uint256 depositId) external view returns (bool) {
		return consumedDeposits[depositId];
	}

	/// @dev Reads `originGame`'s deposit after proving this game carries it: `originGame` must be this
	/// continuation's source or a game that source continues, transitively. Only continuations have a
	/// source, so the walk stops at the first ordinary game. Every visited address was installed by the
	/// canonical forker, and their universes have forked, so the deposit lists read here are complete
	/// and immutable. Consumption is recorded here, so sibling continuations claim independently.
	function _consumeCarriedDeposit(uint8 outcomeIndex, address originGame, uint256 depositIndex) internal returns (Deposit memory deposit, uint256 depositId) {
		address game = sourceGame;
		while (game != originGame) {
			require(game != address(0), 'Not a carried game');
			game = IEscalationGameCarrySource(game).sourceGame();
		}
		require(originGame != address(0), 'Not a carried game');
		deposit = IEscalationGameCarrySource(originGame).getDeposit(BinaryOutcomes.BinaryOutcome(outcomeIndex), depositIndex);
		depositId = depositIdOf(originGame, outcomeIndex, depositIndex);
		require(!consumedDeposits[depositId], 'Deposit settled');
		consumedDeposits[depositId] = true;
		// Callers consume only the final winning outcome, whose effective inherited total is the stored total.
		OutcomeState storage state = outcomeState[outcomeIndex];
		require(deposit.amountAttoRep <= state.inheritedUnresolvedTotalAttoRep, 'Carried source low');
		state.inheritedUnresolvedTotalAttoRep -= deposit.amountAttoRep;
	}

	/// @dev Callers settle only after finality, so live fork exports never contain spent deposits.
	function _consumeLocalDeposit(uint8 outcomeIndex, uint256 depositIndex) internal returns (Deposit memory deposit, uint256 depositId) {
		OutcomeState storage state = outcomeState[outcomeIndex];
		require(depositIndex < state.deposits.length, 'Bad deposit index');
		deposit = state.deposits[depositIndex];
		depositId = depositIdOf(address(this), outcomeIndex, depositIndex);
		require(!consumedDeposits[depositId], 'Deposit settled');
		consumedDeposits[depositId] = true;
		state.localUnresolvedTotalAttoRep -= deposit.amountAttoRep;
		localUnresolvedPrincipalByDepositor[deposit.depositor][outcomeIndex] -= deposit.amountAttoRep;
	}

	function _getEffectiveInheritedUnresolvedTotalAttoRep(uint8 outcomeIndex) internal view returns (uint256) {
		OutcomeState storage state = outcomeState[outcomeIndex];
		BinaryOutcomes.BinaryOutcome finalResolution = getFinalQuestionResolution();
		if (finalResolution != BinaryOutcomes.BinaryOutcome.None && uint8(finalResolution) != outcomeIndex) return 0;
		return state.inheritedUnresolvedTotalAttoRep;
	}
}
