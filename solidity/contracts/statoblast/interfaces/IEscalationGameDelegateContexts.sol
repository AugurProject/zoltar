// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from '../BinaryOutcomes.sol';
import { Deposit } from '../EscalationGameTypes.sol';

/// @dev What a fork continuation reads from the games it carries deposits from.
interface IEscalationGameCarrySource {
	function sourceGame() external view returns (address);
	function getCarryTotalsAttoRep() external view returns (uint256[3] memory);
	function getOutcomeBalancesAttoRep() external view returns (uint256[3] memory);
	function getDeposit(BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex) external view returns (Deposit memory);
}

/// @dev Escalation game reads available to the deposit delegate while it runs in the game's context.
interface IEscalationGameDepositContext {
	function getFinalQuestionResolution() external view returns (BinaryOutcomes.BinaryOutcome);
	function getEscalationGameEndDate() external view returns (uint256);
	function repToken() external view returns (address);
	function questionLedger() external view returns (address);
	function computeCurveFinalityElapsed() external view returns (uint256);
	function getBindingCapitalAttoRep() external view returns (uint256);
	function isForkCarryFundingComplete() external view returns (bool);
}
