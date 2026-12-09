// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { NonDecisionState, OutcomeState } from './EscalationGameTypes.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { Constants } from '../Constants.sol';

/// @dev EscalationGame owns this storage and routes mutations through delegatecall.
/// DepositDelegate writes deposits, carry installation and escrow using this exact layout.
/// Pool/custody bindings and authorization live in the host context: delegates
/// execute with the original caller and the host's storage, not their own accounts.
abstract contract EscalationGameStorage {
	uint256 internal constant ACTIVATION_DELAY = Constants.FORK_RESPONSE_DELAY;
	// Every time below is security pool time (`ISecurityPoolForkCoordinator.securityPoolTime`), which pauses at
	// forks; a continuation shares its source game's timeline. The curve starts at `startTime`.
	uint256 public startTime;
	uint256 public nonDecisionThresholdAttoRep;
	uint256 public startBondAttoRep;
	uint256 internal lnRatioScaled;
	uint256 public nonDecisionTime;
	bool public forkContinuation;
	// A continuation takes deposits and has a deadline only once its ledger resumes it.
	bool public forkResumed;
	// The game this fork continuation continues, fixed when it starts; always zero in an ordinary game.
	// Carried deposits are read from games along this chain.
	address public sourceGame;
	OutcomeState[3] internal outcomeState;
	// Deposit id -> consumed by a claim or settlement in this game. Holds this game's own deposits
	// and, in a continuation, deposits carried from ancestor games.
	mapping(uint256 => bool) internal consumedDeposits;
	// Depositor -> original unconsumed local principal indexed by BinaryOutcome (Invalid, Yes, No).
	mapping(address => uint256[3]) internal localUnresolvedPrincipalByDepositor;

	// The game's REP is held by the reporter ledger (`getDisputeBackingAttoRep`); the game keeps no second escrow total.
	bool public winnerHaircutPaidByFork;
	BinaryOutcomes.BinaryOutcome public fixedQuestionOutcome;
	NonDecisionState public nonDecisionState;
	bool public ordinarySettlementInitialized;
	BinaryOutcomes.BinaryOutcome internal ordinarySettlementOutcome;
	uint256 public ordinaryWinningReserveAttoRep;
	// The curve second at which the current binding capital is crossed; the deadline is `startTime` plus it.
	uint256 internal cachedBindingCapitalAttoRep;
	uint256 internal cachedFinalityElapsed;

	function _strictStakeLeader() internal view returns (BinaryOutcomes.BinaryOutcome leader) {
		uint256 highest;
		for (uint8 index = 0; index < 3; index++) {
			uint256 balance = outcomeState[index].balanceAttoRep;
			if (balance > highest) {
				highest = balance;
				leader = BinaryOutcomes.BinaryOutcome(index);
			} else if (balance == highest) leader = BinaryOutcomes.BinaryOutcome.None;
		}
	}

	function _escrowedRepOfDepositor(address depositor) internal view returns (uint256 amountAttoRep) {
		uint256[3] storage principal = localUnresolvedPrincipalByDepositor[depositor];
		if (ordinarySettlementInitialized) return principal[uint8(ordinarySettlementOutcome)];
		return principal[0] + principal[1] + principal[2];
	}

	function _isRetiredOrdinaryOutcome(uint8 outcomeIndex) internal view returns (bool) {
		return ordinarySettlementInitialized && outcomeIndex != uint8(ordinarySettlementOutcome);
	}
}
