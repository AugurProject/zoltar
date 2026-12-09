// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Create2Address } from '../../Create2Address.sol';

import { EscalationGameRepCustody } from '../EscalationGameRepCustody.sol';
import { SecurityPoolReporterLedger } from '../SecurityPoolReporterLedger.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { EscalationGame } from '../EscalationGame.sol';
import { BinaryOutcomes } from '../BinaryOutcomes.sol';
import { EscalationGameDepositDelegate } from '../EscalationGameDepositDelegate.sol';
import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

/// @notice Deploys every Escalation Game as a clone of one implementation, started in the same call.
contract EscalationGameFactory {
	/// @notice The implementation every game clones; this constructor deploys it, so it trusts only this factory.
	EscalationGame public immutable escalationGameImplementation;

	constructor(EscalationGameDepositDelegate _depositDelegate) {
		require(address(_depositDelegate).code.length > 0, 'Deposit delegate');
		// Stateless delegate code is shared by every game; game storage stays isolated through delegatecall.
		escalationGameImplementation = new EscalationGame(_depositDelegate);
	}

	function deployEscalationGame(uint256 startBondAttoRep, uint256 _nonDecisionThresholdAttoRep) external returns (EscalationGame game) {
		// Rejects a caller without a security pool.
		EscalationGameRepCustody.securityPool(msg.sender);
		require(_nonDecisionThresholdAttoRep > 1, 'Escalation threshold too low');
		if (startBondAttoRep >= _nonDecisionThresholdAttoRep) startBondAttoRep = _nonDecisionThresholdAttoRep - 1;
		game = _deployEscalationGame(IQuestionLedger(payable(msg.sender)));
		game.start(startBondAttoRep, _nonDecisionThresholdAttoRep);
	}

	function deployEscalationGameFromFork(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, int256 elapsedAtFork, BinaryOutcomes.BinaryOutcome fixedQuestionOutcome) external returns (EscalationGame game) {
		IQuestionLedger child = IQuestionLedger(payable(msg.sender));
		bool winnerHaircutPaidByFork;
		uint256 forkCarryInitialBackingAttoRep;
		address securityPool = EscalationGameRepCustody.securityPool(address(child));
		{
			uint248 universeId = child.universeId();
			(SecurityPoolReporterLedger.Question memory state, ) = ISecurityPool(securityPool).reporters().question(universeId, child.questionId());
			winnerHaircutPaidByFork = state.winnerHaircutPaidByFork;
			forkCarryInitialBackingAttoRep = state.balanceAttoRep;
		}
		game = _deployEscalationGame(child);
		game.startFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, elapsedAtFork, fixedQuestionOutcome, winnerHaircutPaidByFork, forkCarryInitialBackingAttoRep);
	}

	/// @notice The address at which `questionLedger`'s Escalation Game is or will be deployed.
	function escalationGameAddress(IQuestionLedger questionLedger) external view returns (EscalationGame) {
		bytes memory initCode = SecurityPoolBoundClones.initCode(address(escalationGameImplementation), _bindings(questionLedger));
		return EscalationGame(Create2Address.predict(address(this), bytes32(0), keccak256(initCode)));
	}

	/// @dev The ledger fixes the clone's address, so each ledger gets at most one game.
	function _deployEscalationGame(IQuestionLedger questionLedger) private returns (EscalationGame) {
		return
			EscalationGame(SecurityPoolBoundClones.create2(address(escalationGameImplementation), _bindings(questionLedger), bytes32(0)));
	}

	/// @dev The clone binds its question ledger and REP token, in `EscalationGameState`'s binding order.
	function _bindings(IQuestionLedger questionLedger) private view returns (bytes memory) {
		return abi.encode(questionLedger, questionLedger.repToken());
	}
}
