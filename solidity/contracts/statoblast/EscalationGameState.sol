// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { ReputationToken } from '../ReputationToken.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { IEscalationGameEvents } from './interfaces/IEscalationGame.sol';
import { EscalationGameStorage } from './EscalationGameStorage.sol';
import { DelegateCall } from './DelegateCall.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';
import { SecurityPoolBoundClones } from './SecurityPoolBoundClones.sol';

abstract contract EscalationGameState is EscalationGameStorage, IEscalationGameEvents {
	/// @dev Each game is a clone of one implementation that binds its question ledger and REP token as ABI words.
	uint256 private constant BINDING_WORDS = 2;
	/// @dev The implementation's immutables are shared by every clone: the factory that created it
	/// and the stateless delegate code that runs on a game's storage through delegatecall.
	address internal immutable owner;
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
		require(msg.sender == address(questionLedger()), 'Only question ledger');
		_;
	}

	constructor(address _depositDelegate) {
		depositDelegate = _depositDelegate;
		// The factory, the only owner, creates this implementation and checks the delegate's code.
		owner = msg.sender;
	}

	/// @notice The question ledger this game resolves. The shared implementation has none, so it cannot be used.
	function questionLedger() public view returns (IQuestionLedger) {
		return IQuestionLedger(payable(SecurityPoolBoundClones.boundAddress(0, BINDING_WORDS)));
	}

	function repToken() public view returns (ReputationToken) {
		return ReputationToken(SecurityPoolBoundClones.boundAddress(1, BINDING_WORDS));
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
		EscalationGameRepCustody.transfer(address(questionLedger()), receiver, amountAttoRep);
	}

	/// @dev Moves `amountAttoRep` from reporter custody to the question ledger, which burns it.
	function _burnRep(uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		IQuestionLedger ledger = questionLedger();
		EscalationGameRepCustody.transfer(address(ledger), address(ledger), amountAttoRep);
		ledger.burnEscalationWinnerHaircut(amountAttoRep);
	}

	/// @notice Actual game inventory, distinct from mutually exclusive nominal reporter principal.
	function getDisputeBackingAttoRep() public view returns (uint256) {
		return EscalationGameRepCustody.balance(address(questionLedger()));
	}
}
