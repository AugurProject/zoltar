// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { Deposit } from '../escalation/EscalationGameTypes.sol';

interface IEscalationGameEvents {
	/// @notice Ordinary minimum-outcome surplus was burned irrevocably when its source deposit arrived.
	event EscalationSurplusBurned(uint256 amountAttoRep, uint256 cumulativeSurplusAttoRep);
	/// @notice Terminal rounding, threshold adjustments, and unsolicited REP cannot become a late pool windfall.
	event OrdinaryResidualRepBurned(uint256 amountAttoRep);
	/// @notice The game reached its non-decision threshold at security pool time `nonDecisionTime`.
	event NonDecisionReached(uint256 nonDecisionTime);
	/// @notice A continuation inherited two or more threshold-full outcomes without fabricating a local timestamp.
	event InheritedThresholdTie(address indexed sourceGame);
	/// @notice A fork continuation resumed at security pool time `resumedAt`.
	event ForkContinuationResumed(uint256 resumedAt);
	/// @notice An ordinary game fixed its winning outcome, principal, and reserved winner payout in attoREP.
	event OrdinarySettlementInitialized(BinaryOutcomes.BinaryOutcome indexed outcome, uint256 winningPrincipalAttoRep, uint256 reservedAttoRep);
	/// @notice Accepted REP and the depositor's resulting local principal, all in attoREP. `depositIndex` is the index
	/// in this game's deposit list for `outcome`; the deposit's id packs this game, the outcome and that index.
	/// `cumulativeRepAmountAttoRep` is the resulting outcome total. The game's whole REP is `getDisputeBackingAttoRep`.
	event DepositOnOutcome(address indexed depositor, BinaryOutcomes.BinaryOutcome indexed outcome, uint256 amountAttoRep, uint256 depositIndex, uint256 cumulativeRepAmountAttoRep, uint256 resultingVaultDisputeStakedAttoRep);
}

/// @dev What a fork continuation reads from the games it carries deposits from.
interface IEscalationGameCarrySource {
	function sourceGame() external view returns (address);
	function getCarryTotalsAttoRep() external view returns (uint256[3] memory);
	function getOutcomeBalancesAttoRep() external view returns (uint256[3] memory);
	function getDeposit(BinaryOutcomes.BinaryOutcome outcome, uint256 depositIndex) external view returns (Deposit memory);
}
