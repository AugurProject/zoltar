// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IQuestionLedger } from './IQuestionLedger.sol';
import { BinaryOutcomes } from '../BinaryOutcomes.sol';
interface IQuestionForker {
	function initiateQuestionLedgerFork(IQuestionLedger questionLedger) external;
	function createChildUniverse(IQuestionLedger questionLedger, uint256 outcomeIndex) external;
	function getQuestionOutcome(IQuestionLedger questionLedger) external view returns (BinaryOutcomes.BinaryOutcome outcome);
}
