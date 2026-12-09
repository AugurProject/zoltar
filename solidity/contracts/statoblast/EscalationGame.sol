// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { ReputationToken } from '../ReputationToken.sol';
import { IQuestionLedger } from './interfaces/IQuestionLedger.sol';
import { BinaryOutcomes } from './BinaryOutcomes.sol';
import { EscalationGameMath } from './EscalationGameMath.sol';
import { EscalationGameSettlement } from './EscalationGameSettlement.sol';
import { EscalationGameState } from './EscalationGameState.sol';
import { ESCALATION_TIME_LENGTH, NonDecisionState } from './EscalationGameTypes.sol';
import { EscalationGameDepositDelegate } from './EscalationGameDepositDelegate.sol';

contract EscalationGame is EscalationGameSettlement {
	constructor(IQuestionLedger _questionLedger, ReputationToken _repToken, EscalationGameDepositDelegate _depositDelegate) EscalationGameState(_questionLedger, _repToken, address(_depositDelegate)) {
		fixedQuestionOutcome = BinaryOutcomes.BinaryOutcome.None;
	}

	function start(uint256 _startBondAttoRep, uint256 _nonDecisionThresholdAttoRep) external {
		_initializeStartParams(_startBondAttoRep, _nonDecisionThresholdAttoRep);
		activationTime = block.timestamp + ACTIVATION_DELAY;
		emit GameStarted(activationTime, startBondAttoRep, nonDecisionThresholdAttoRep);
	}

	function startFromFork(uint256 _startBondAttoRep, uint256 _nonDecisionThresholdAttoRep, int256 elapsedAtFork, BinaryOutcomes.BinaryOutcome _fixedQuestionOutcome, bool _winnerHaircutPaidByFork, uint256 _forkCarryInitialBackingAttoRep) external {
		_initializeStartParams(_startBondAttoRep, _nonDecisionThresholdAttoRep);
		if (elapsedAtFork < -int256(ACTIVATION_DELAY) || elapsedAtFork > int256(ESCALATION_TIME_LENGTH))
			revert('Invalid fork elapsed time');
		forkContinuation = true;
		forkElapsedAtStart = elapsedAtFork;
		fixedQuestionOutcome = _fixedQuestionOutcome;
		winnerHaircutPaidByFork = _winnerHaircutPaidByFork;
		forkCarryInitialBackingAttoRep = _forkCarryInitialBackingAttoRep;
		emit GameContinuedFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, elapsedAtFork);
	}

	function resumeFromFork() external {
		_delegateDepositCall(abi.encodeCall(EscalationGameDepositDelegate.resumeFromFork, ()));
	}

	function previewDepositOnOutcome(BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep) public view returns (uint256 acceptedAmountAttoRep, uint256 resultingCumulativeAmountAttoRep) {
		// One reason covers every rejection: the question ledger runs this preview inside its deposit after
		// reporting its own 'Forked' and 'Pool inactive' failures.
		// Deposits close once the curve passes the median and a provisional leader exists.
		require((!forkContinuation || (forkResumedAt != 0 && fixedQuestionOutcome == BinaryOutcomes.BinaryOutcome.None)) && _getUniverseForkTime() == 0 && outcome != BinaryOutcomes.BinaryOutcome.None && nonDecisionState == NonDecisionState.None && getQuestionResolution() == BinaryOutcomes.BinaryOutcome.None, 'Invalid deposit preview');
		require(amountAttoRep >= startBondAttoRep, 'Invalid deposit preview');
		// A full outcome has no room, so the math accepts nothing and the check below rejects it.
		(acceptedAmountAttoRep, resultingCumulativeAmountAttoRep) = EscalationGameMath.computeAcceptedDepositAmount(uint256(outcome), amountAttoRep, nonDecisionThresholdAttoRep, getOutcomeBalancesAttoRep());
		require(acceptedAmountAttoRep != 0, 'Invalid deposit preview');
	}

	function recordDepositFromQuestionLedger(address depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, uint256 expectedCumulativeAttoRep) external onlyQuestionLedger returns (uint256 depositId) {
		bytes memory returnData = _delegateDepositCall(abi.encodeCall(EscalationGameDepositDelegate.recordDeposit, (depositor, outcome, amountAttoRep, expectedCumulativeAttoRep)));
		depositId = abi.decode(returnData, (uint256));
	}

	function _initializeStartParams(uint256 _startBondAttoRep, uint256 _nonDecisionThresholdAttoRep) private {
		if (owner != msg.sender) revert('Only owner');
		// Both start paths set a positive start bond, so a zero bond marks an unstarted game. The factory reuses a
		// prepared game at its CREATE2 address, so the game itself must refuse a second start of either kind.
		require(startBondAttoRep == 0 && _nonDecisionThresholdAttoRep > _startBondAttoRep && _startBondAttoRep > 0, 'Invalid game start');
		startBondAttoRep = _startBondAttoRep;
		nonDecisionThresholdAttoRep = _nonDecisionThresholdAttoRep;
		lnRatioScaled = EscalationGameMath.computeLnRatioScaled(_startBondAttoRep, _nonDecisionThresholdAttoRep);
	}
}
