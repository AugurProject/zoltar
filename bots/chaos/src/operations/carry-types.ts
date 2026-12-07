import type { Address, Hex } from '@zoltar/bot-shared/ethereum'
import type { CanonicalUintString } from '../core/units.ts'

/** One id for a deposit in every game that holds or carries it: game address | outcome | index in that game's list. */
export const escalationDepositId = (game: Address, outcome: number, depositIndex: bigint) => (BigInt(game) << 96n) | (BigInt(outcome) << 88n) | depositIndex

/** One independently executable winning claim of a deposit a fork continuation carries from an ancestor game. */
export interface ForkedCarryWithdrawalSnapshot {
	pool: Address
	game: Address
	sourceGame: Address
	/** The ancestor game that accepted the deposit; the claim names it with `depositIndex`. */
	originGame: Address
	outcome: 0 | 1 | 2
	depositor: Address
	amountAttoRep: CanonicalUintString
	depositIndex: string
	depositId: string
	amountToWithdrawAttoRep: CanonicalUintString
	burnAmountAttoRep: CanonicalUintString
	preflightExpectedResult: Hex
}

/** Lightweight canonical identity retained independently of bounded verification work. */
export interface ForkedCarryWithdrawalPresenceSnapshot {
	pool: Address
	game: Address
	sourceGame: Address
	originGame: Address
	outcome: 0 | 1 | 2
	depositIndex: string
	depositId: string
}
