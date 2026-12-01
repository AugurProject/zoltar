// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { IQuestionLedger } from '../interfaces/IQuestionLedger.sol';
import { BinaryOutcomes } from '../BinaryOutcomes.sol';

interface IShareToken {
	function consumeSecurityPoolRecoveryCompleteSets(uint248 sourceUniverse, address holder, uint256 amountAttoShares) external returns (uint256 cumulativeClaimedAttoShares);
	/// @notice Resulting authorization for `account`.
	/// @param actor Constructor deployer for the initial owner authorization; already-authorized caller thereafter.
	event AuthorizationUpdated(address indexed account, address indexed actor, bool authorized);

	function authorize(IQuestionLedger _questionLedgerCandidate) external;
	function canonicalQuestionLedgerByUniverse(uint248 universeId) external view returns (IQuestionLedger);
	function mintCompleteSets(uint248 _universeId, address _account, uint256 amountAttoShares) external;
	function burnCompleteSets(uint248 _universeId, address _owner, uint256 amountAttoShares) external;
	function burnTokenIdAndGetRemainingSupply(uint256 _tokenId, address _owner) external returns (uint256 balanceAttoShares, uint256 remainingSupplyAttoShares);
	function getTokenId(uint248 _universeId, BinaryOutcomes.BinaryOutcome _outcome) external pure returns (uint256 _tokenId);
}
