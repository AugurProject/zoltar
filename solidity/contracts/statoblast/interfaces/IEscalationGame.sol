// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { BinaryOutcomes } from '../BinaryOutcomes.sol';

enum CarryConsumptionReason {
	WinningClaim,
	LosingSettlement
}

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
	/// @notice Accepted REP and resulting escrow totals, all in attoREP. `depositIndex` is the local
	/// per-outcome array index; `LocalDepositAppended.parentDepositIndex` is the stable continuation identity.
	/// `cumulativeRepAmountAttoRep` is the resulting outcome total.
	event DepositOnOutcome(address indexed depositor, BinaryOutcomes.BinaryOutcome indexed outcome, uint256 amountAttoRep, uint256 depositIndex, uint256 cumulativeRepAmountAttoRep, uint256 resultingVaultDisputeStakedAttoRep, uint256 resultingTotalDisputeStakedAttoRep);
	/// @notice One replayable carry leaf. `nodeId` is the stable source node identity; REP values use attoREP.
	event LocalDepositAppended(uint256 indexed nodeId, BinaryOutcomes.BinaryOutcome indexed outcome, address indexed depositor, uint256 amountAttoRep, uint256 parentDepositIndex, uint256 cumulativeRepAmountAttoRep);
	/// @notice Compact commitment to the exact carry state installed from `sourceGame`. Counts are leaf counts;
	/// unresolved totals and resolution balances use attoREP. Roots commit to the exact child values.
	event ForkCarryCheckpoint(address indexed sourceGame, bytes32 indexed snapshotId, bytes32[3] carryRoots, uint256[3] leafCounts, uint256[3] unresolvedTotalsAttoRep, uint256[3] resolutionBalancesAttoRep);
	/// @notice Resulting commitment state after one local or inherited deposit is consumed. `parentDepositIndex`
	/// and `sourceNodeId` are stable source identities; REP values use attoREP. The reason distinguishes
	/// winning claims from losing settlement.
	event CarryDepositConsumed(uint256 indexed parentDepositIndex, uint256 indexed sourceNodeId, address indexed depositor, BinaryOutcomes.BinaryOutcome outcome, uint256 amountAttoRep, CarryConsumptionReason reason, uint256 resultingUnresolvedTotalAttoRep, bytes32 resultingCarryRoot);
}

interface IEscalationGameAuthorization {
	function depositRepOnOutcomeWithLead(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep) external;
	function depositRepOnOutcomeWithPermit(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external;
	function depositRepOnOutcomeWithPermitAndLead(BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external;
	function depositRepOnOutcomeWithAuthorization(address owner, BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external;
	function depositRepOnOutcomeWithAuthorizationAndLead(address owner, BinaryOutcomes.BinaryOutcome outcome, uint256 maximumDepositAttoRep, uint256 validAfter, uint256 validBefore, bytes32 nonce, uint8 v, bytes32 r, bytes32 s) external;
}
