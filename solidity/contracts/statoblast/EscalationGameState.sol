// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { ReputationToken } from '../ReputationToken.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameProofVerifier } from './EscalationGameProofVerifier.sol';
import { IEscalationGameEvents } from './interfaces/IEscalationGame.sol';
import { EscalationGameStorage } from './EscalationGameStorage.sol';
import { EscalationGameDepositDelegate } from './EscalationGameDepositDelegate.sol';
import { DelegateCall } from './DelegateCall.sol';
import { EscalationGameRepCustody } from './EscalationGameRepCustody.sol';

abstract contract EscalationGameState is EscalationGameStorage, IEscalationGameEvents {
	IQuestionLedger public immutable questionLedger;
	ReputationToken public immutable repToken;
	EscalationGameProofVerifier internal immutable proofVerifier;
	address internal immutable owner;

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
		require(msg.sender == address(questionLedger), 'Only pool');
		_;
	}

	constructor(IQuestionLedger _questionLedger, ReputationToken _repToken, EscalationGameProofVerifier _proofVerifier) {
		questionLedger = _questionLedger;
		repToken = _repToken;
		proofVerifier = _proofVerifier;
		// The factory, the only owner, deploys the verifier and checks the delegate's code.
		owner = msg.sender;
	}

	function disputeStakedRepByVaultAttoRep(address vault) public view returns (uint256 amountAttoRep) {
		return _claimEscrowedRepByVault(vault);
	}

	/// @dev Every deposit node holds a positive amount, so `amountAttoRep` is never zero.
	function _consumeEscrowedRepForBundle(address depositor, uint256 amountAttoRep) internal {
		// Local principal was consumed once by _consumeLocalDeposit.
		// This separate step accounts for global logical escrow and its event.
		totalDisputeStakedAttoRep -= amountAttoRep;
		emit VaultEscrowUpdated(depositor, disputeStakedRepByVaultAttoRep(depositor), totalDisputeStakedAttoRep);
	}

	// This call site keeps its own delegatecall instead of `DelegateCall.invoke`:
	// routing through the library adds 42 bytes to the size-constrained game runtime.
	function _delegateDepositCall(bytes memory callData) internal returns (bytes memory returnData) {
		address delegate = _getDepositDelegate();
		(bool success, bytes memory result) = delegate.delegatecall(callData);
		if (!success) DelegateCall.bubbleRevert(result);
		return result;
	}

	function _getDepositDelegate() internal view virtual returns (address);

	function _safeTransferRep(address receiver, uint256 amountAttoRep) internal {
		if (amountAttoRep == 0) return;
		_delegateDepositCall(abi.encodeCall(EscalationGameDepositDelegate.transferReporterRep, (receiver, amountAttoRep)));
	}

	/// @notice Actual game inventory, distinct from mutually exclusive nominal reporter principal.
	function getDisputeBackingAttoRep() public view returns (uint256) {
		return EscalationGameRepCustody.balance(address(questionLedger));
	}
}
