// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { ReputationToken } from '../ReputationToken.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { IEscalationGameEvents } from './interfaces/IEscalationGame.sol';
import { EscalationGameStorage } from './EscalationGameStorage.sol';
import { DelegateCall } from './DelegateCall.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';

abstract contract EscalationGameState is EscalationGameStorage, IEscalationGameEvents {
	IQuestionLedger public immutable questionLedger;
	ReputationToken public immutable repToken;
	address internal immutable owner;
	// Shared, stateless delegate code; it runs on this game's storage through delegatecall.
	address internal immutable depositDelegate;

	event GameStarted(uint256 activationTime, uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep);
	event GameContinuedFromFork(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, int256 elapsedAtFork);
	/// @notice An assessed carried haircut already funded by the native fork; no burn occurs on this claim.
	event WinningHaircutPrepaid(BinaryOutcomes.BinaryOutcome indexed outcome, uint256 indexed depositId, uint256 assessedHaircutAttoRep);
	/// @notice A winning deposit was claimed. `depositId` names the game that accepted it, its outcome and its
	/// index there. burnAmountAttoRep is the REP actually burned by this claim, excluding prepaid haircuts.
	event ClaimDeposit(address indexed depositor, BinaryOutcomes.BinaryOutcome indexed outcome, uint256 indexed depositId, uint256 originalDepositAmountAttoRep, uint256 amountToWithdrawAttoRep, uint256 burnAmountAttoRep, bool transferredRep);
	/// @notice A fork continuation released the escrow of its own deposit `depositId` on a losing outcome.
	event LosingDepositSettled(uint256 indexed depositId, address indexed depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep);
	event VaultEscrowUpdated(address indexed vault, uint256 disputeStakedRepByVaultAttoRep, uint256 totalDisputeStakedAttoRep);
	event ForkContinuationResidualRepBurned(uint256 amountAttoRep);

	modifier onlyQuestionLedger() {
		require(msg.sender == address(questionLedger), 'Only question ledger');
		_;
	}

	constructor(IQuestionLedger _questionLedger, ReputationToken _repToken, address _depositDelegate) {
		questionLedger = _questionLedger;
		repToken = _repToken;
		depositDelegate = _depositDelegate;
		// The factory, the only owner, checks the delegate's code.
		owner = msg.sender;
	}

	function disputeStakedRepByVaultAttoRep(address vault) public view returns (uint256 amountAttoRep) {
		return _escrowedRepOfDepositor(vault);
	}

	/// @dev Every deposit holds a positive amount, so `amountAttoRep` is never zero.
	function _releaseLocalEscrow(address depositor, uint256 amountAttoRep) internal {
		// Local principal was consumed once by _consumeLocalDeposit.
		// This separate step accounts for global logical escrow and its event.
		totalDisputeStakedAttoRep -= amountAttoRep;
		emit VaultEscrowUpdated(depositor, disputeStakedRepByVaultAttoRep(depositor), totalDisputeStakedAttoRep);
	}

	// This call site keeps its own delegatecall instead of `DelegateCall.invoke`:
	// routing through the library adds 42 bytes to the size-constrained game runtime.
	function _delegateDepositCall(bytes memory callData) internal returns (bytes memory returnData) {
		(bool success, bytes memory result) = depositDelegate.delegatecall(callData);
		if (!success) DelegateCall.bubbleRevert(result);
		return result;
	}

	function _transferRep(address receiver, uint256 amountAttoRep) internal {
		EscalationGameRepCustody.transfer(address(questionLedger), receiver, amountAttoRep);
	}

	/// @dev Moves `amountAttoRep` from reporter custody to the question ledger, which burns it.
	function _burnRep(uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		address ledger = address(questionLedger);
		EscalationGameRepCustody.transfer(ledger, ledger, amountAttoRep);
		questionLedger.burnEscalationWinnerHaircut(amountAttoRep);
	}

	/// @notice Actual game inventory, distinct from mutually exclusive nominal reporter principal.
	function getDisputeBackingAttoRep() public view returns (uint256) {
		return EscalationGameRepCustody.balance(address(questionLedger));
	}
}
