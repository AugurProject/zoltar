// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { ISecurityPoolQuestionAdmissionPolicy } from '../../interfaces/ISecurityPoolQuestionAdmissionPolicy.sol';
import { ISecurityPool } from '../../interfaces/ISecurityPool.sol';
import { ZoltarQuestionData } from '../../../ZoltarQuestionData.sol';

/// @notice Admits new questions ending within a fixed rolling time window.
/// @dev Registered questions stay admitted after their close, including fork continuations.
contract SecurityPoolHorizonAdmissionPolicy is ISecurityPoolQuestionAdmissionPolicy {
	ZoltarQuestionData public immutable questionData;
	uint256 public immutable maximumQuestionHorizonSeconds;

	constructor(ZoltarQuestionData _questionData, uint256 horizon) {
		require(address(_questionData).code.length != 0, 'Question registry has no code');
		require(horizon > 0 && horizon <= type(uint48).max, 'Invalid question horizon');
		questionData = _questionData;
		maximumQuestionHorizonSeconds = horizon;
	}

	function isQuestionAllowed(address securityPool, uint248 universeId, uint256 questionId) external view returns (bool) {
		ISecurityPool pool = ISecurityPool(securityPool);
		if (universeId != pool.originUniverseId()) return false;
		if (address(pool.factory().getQuestionLedger(securityPool, questionId, universeId)) != address(0)) return true;
		uint256 end = questionData.getQuestionEndDate(questionId);
		return end > block.timestamp && end - block.timestamp <= maximumQuestionHorizonSeconds;
	}
}
