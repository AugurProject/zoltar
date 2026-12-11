// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Constants } from '../../Constants.sol';

uint256 constant ESCALATION_TIME_LENGTH = Constants.ESCALATION_TIME_LENGTH;
uint256 constant SCALE = 1e6;
uint256 constant LN2_SCALED = 693147;
uint256 constant MAX_ATANH_ITERATIONS = 16;
uint256 constant MAX_EXP_ITERATIONS = 16;
uint256 constant EXCESS_REWARD_WINDOW_DIVISOR = 2;

enum NonDecisionState {
	None,
	Local,
	InheritedThresholdTie
}

/// @dev One accepted deposit in the game that received it. Deposits are never edited or removed:
/// claims and settlement record consumption separately, keyed by `depositId`.
struct Deposit {
	address depositor;
	uint256 amountAttoRep;
	// The outcome's resolution balance right after this deposit; fixes its place in the payout order.
	uint256 cumulativeAmountAttoRep;
}

struct OutcomeState {
	// Cumulative resolution balance: full inherited fork-time balance in continuation games plus accepted
	// local deposits. Claims and settlement do not reduce it.
	uint256 balanceAttoRep;
	// Unclaimed principal of deposits carried from ancestor games, copied at the fork (continuations only).
	uint256 inheritedUnresolvedTotalAttoRep;
	// Unconsumed principal of this game's own deposits.
	uint256 localUnresolvedTotalAttoRep;
	// This game's own deposits in arrival order.
	Deposit[] deposits;
}

struct OutcomeStateView {
	uint256 balanceAttoRep;
	uint256 inheritedUnresolvedTotalAttoRep;
	uint256 localUnresolvedTotalAttoRep;
	uint256 depositCount;
}

/// @dev A winning claim of a deposit made in an ancestor game: the deposit is
/// `originGame`'s deposit number `depositIndex` on the claimed outcome.
struct CarriedDeposit {
	address originGame;
	uint256 depositIndex;
}

uint256 constant MAX_DEPOSITS_PER_OUTCOME = 1 << 88;

/// @dev One id for a deposit across every game that holds or carries it: 160-bit game address |
/// 8-bit outcome | 88-bit index in that game's deposit list for the outcome.
function depositIdOf(address game, uint8 outcomeIndex, uint256 depositIndex) pure returns (uint256) {
	return (uint256(uint160(game)) << 96) | (uint256(outcomeIndex) << 88) | depositIndex;
}
