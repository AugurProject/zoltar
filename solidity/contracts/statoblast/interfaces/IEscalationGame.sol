// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from '../BinaryOutcomes.sol';

interface IEscalationGameEvents {
	/// @notice Ordinary minimum-outcome surplus was burned irrevocably when its source deposit arrived.
	event EscalationSurplusBurned(uint256 amountAttoRep, uint256 cumulativeSurplusAttoRep);
	/// @notice Terminal rounding, threshold adjustments, and unsolicited REP cannot become a late pool windfall.
	event OrdinaryResidualRepBurned(uint256 amountAttoRep);
	/// @notice The game reached its non-decision threshold; timestamp uses Unix seconds.
	event NonDecisionReached(uint256 nonDecisionTimestamp);
	/// @notice A continuation inherited two or more threshold-full outcomes without fabricating a local timestamp.
	event InheritedThresholdTie(address indexed sourceGame);
	/// @notice A paused fork continuation resumed; `resumedAt` uses Unix seconds.
	event ForkContinuationResumed(uint256 resumedAt);
	/// @notice An ordinary game fixed its winning outcome, principal, and reserved winner payout in attoREP.
	event OrdinarySettlementInitialized(BinaryOutcomes.BinaryOutcome indexed outcome, uint256 winningPrincipalAttoRep, uint256 reservedAttoRep);
	/// @notice Accepted REP and resulting escrow totals, all in attoREP. `depositIndex` is the index in this
	/// game's deposit list for `outcome`; the deposit's id packs this game, the outcome and that index.
	/// `cumulativeRepAmountAttoRep` is the resulting outcome total.
	event DepositOnOutcome(address indexed depositor, BinaryOutcomes.BinaryOutcome indexed outcome, uint256 amountAttoRep, uint256 depositIndex, uint256 cumulativeRepAmountAttoRep, uint256 resultingVaultDisputeStakedAttoRep, uint256 resultingTotalDisputeStakedAttoRep);
}

interface IEscalationGameAuthorization {
	function depositRepOnOutcomeWithPermit(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external;
	function depositRepOnOutcomeWithAuthorization(address owner, BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external;
}
