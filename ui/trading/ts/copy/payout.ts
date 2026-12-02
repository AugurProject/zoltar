import { outcomeLabel } from './outcomes.js'
export const holdingFeeNote = 'Holding fees reduce collateral payouts until reporting starts, and reporting takes one more fee of a few days of holding fees. Token quantities stay unchanged.'
export const conditionalNote = 'Outcome payouts use the current collateral rate and are zero if the question resolves to another outcome. These are not sale quotes.'
export const redemptionValue = 'Complete-set redemption value'
export const backingValue = 'Complete-set backing'
export const formatOtherwiseZero = (symbol: string) => `0 ${symbol} otherwise`
export const unavailable = 'Payout unavailable'
export const valueUnavailable = 'Value unavailable'
export const redemptionUnavailable = 'Redemption unavailable'
export const formatZeroPayout = (symbol: string) => `0 ${symbol} · lost`
export const feeProjection = 'Holding fee over next 30 days'

export function formatConditionalPayout(value: string, outcome: 'YES' | 'NO' | 'INVALID') {
	return `${value} if the question resolves ${outcomeLabel(outcome)}`
}

/** The short form for a headline that already names the full payout of the other outcome. */
export function formatShortConditionalPayout(value: string, outcome: 'YES' | 'NO' | 'INVALID') {
	return `${value} if ${outcomeLabel(outcome)}`
}

export function formatValidPayout(value: string) {
	return `${value} if the question resolves Yes or No`
}

export function formatLpWinningPayout(value: string) {
	return `${value} winning payout`
}

/** The gain of a winning payout over the ETH paid for it, and that gain as a return. */
export function formatGain(amount: string, returnPercent: string) {
	return `${amount.startsWith('≈ ') ? `≈ +${amount.slice(2)}` : `+${amount}`} (+${returnPercent})`
}

export function formatLoss(amount: string, returnPercent: string) {
	return `${amount.startsWith('≈ ') ? `≈ −${amount.slice(2)}` : `−${amount}`} (−${returnPercent})`
}

export function formatRedeemablePayout(value: string) {
	return `${value} redeemable`
}

export function formatUnredeemableWinningPayout(value: string) {
	return `${value} · winning payout; redemption unavailable`
}

export const positionFeeProjection = 'Holding fee on your holdings over next 30 days'

export function formatHoldingFeeValue(percent: string, fees: { minimum: string; maximum: string } | undefined) {
	if (fees === undefined) return `${percent}%`
	if (fees.minimum === fees.maximum) return `${percent}% · ${fees.minimum}`
	return `${percent}% · ${fees.minimum}–${fees.maximum} depending on outcome`
}
