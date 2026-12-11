// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;
import { EscalationGameBindings } from '../libraries/bindings/EscalationGameBindings.sol';

import { Create2Address } from '../../Create2Address.sol';

import { EscalationGameRepCustody } from '../escalation/EscalationGameRepCustody.sol';
import { SecurityPoolReporterLedger } from '../securityPool/reporting/SecurityPoolReporterLedger.sol';
import { ISecurityPool } from '../interfaces/ISecurityPool.sol';
import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { EscalationGame } from '../escalation/EscalationGame.sol';
import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { SecurityPoolBoundClones } from '../libraries/SecurityPoolBoundClones.sol';

/// @notice Deploys every Escalation Game as a clone of one implementation, started in the same call.
contract EscalationGameFactory {
	/// @notice The implementation every game clones; this constructor deploys it, so it trusts only this factory.
	EscalationGame public immutable escalationGameImplementation;

	constructor() {
		escalationGameImplementation = new EscalationGame();
	}

	function deployEscalationGame(uint256 startBondAttoRep, uint256 _nonDecisionThresholdAttoRep) external returns (EscalationGame game) {
		// Rejects a caller without a security pool.
		EscalationGameRepCustody.securityPool(msg.sender);
		require(_nonDecisionThresholdAttoRep > 1, 'Escalation threshold too low');
		if (startBondAttoRep >= _nonDecisionThresholdAttoRep) startBondAttoRep = _nonDecisionThresholdAttoRep - 1;
		game = _deployEscalationGame(IQuestionLedger(payable(msg.sender)));
		game.start(startBondAttoRep, _nonDecisionThresholdAttoRep);
	}

	/// @notice Deploys the calling ledger's fork continuation of `sourceGame` and starts it with that game's carry.
	function deployEscalationGameFromFork(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, BinaryOutcomes.BinaryOutcome fixedQuestionOutcome, address sourceGame) external returns (EscalationGame game) {
		IQuestionLedger child = IQuestionLedger(payable(msg.sender));
		address securityPool = EscalationGameRepCustody.securityPool(address(child));
		(SecurityPoolReporterLedger.Question memory state, ) = ISecurityPool(securityPool).reporters().question(child.universeId(), child.questionId());
		game = _deployEscalationGame(child);
		game.startFromFork(startBondAttoRep, nonDecisionThresholdAttoRep, fixedQuestionOutcome, state.winnerHaircutPaidByFork, sourceGame);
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

	/// @dev Deployment and address prediction share the named Escalation Game schema.
	function _bindings(IQuestionLedger questionLedger) private view returns (bytes memory) {
		return
			EscalationGameBindings.encode(EscalationGameBindings.Config({questionLedger: address(questionLedger), repToken: address(questionLedger.repToken())}));
	}
}
