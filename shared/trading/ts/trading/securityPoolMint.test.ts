import { expect, test } from 'bun:test'
import { securityPoolMintFee, securityPoolMintWithinBudget, type SecurityPoolMintFees } from './securityPoolMint'

const day = 86_400n
const state: SecurityPoolMintFees = { minimumPurchaseFeeAttoEth: 10n, purchaseFeePeriod: 7n * day, annualFeeBps: 1_000n, feePrincipalAttoEth: 100n, cashAttoEth: 90n, outcomeSupplyAttoShares: 100n }

test('a budget includes the minimum and period purchase fee without overspending', () => {
	for (const minimumPurchaseFeeAttoEth of [0n, 10n, 100n]) {
		for (const purchaseFeePeriod of [day, 7n * day, 30n * day]) {
			const fees = { ...state, minimumPurchaseFeeAttoEth, purchaseFeePeriod }
			for (const budget of [0n, 1n, 10n, 99n, 1_000n, 10n ** 18n]) {
				const cash = securityPoolMintWithinBudget(budget, fees)
				if (cash > 0n) expect(cash + securityPoolMintFee(cash, fees)).toBeLessThanOrEqual(budget)
				expect(cash + 1n + securityPoolMintFee(cash + 1n, fees)).toBeGreaterThan(budget)
			}
		}
	}
})

test('zero supply starts at one share per collateral unit; a decayed question charges on the cash added', () => {
	// 10% a year on 365,000 principal for 7 days.
	expect(securityPoolMintFee(365_000n, { ...state, minimumPurchaseFeeAttoEth: 0n, outcomeSupplyAttoShares: 0n })).toBe(700n)
	// 900 cash mints 1,000 shares carrying 1,000 historical principal; the fee uses the smaller 900 cash basis,
	// so its 7-day fee rounds up from 1.73.
	expect(securityPoolMintFee(900n, { ...state, minimumPurchaseFeeAttoEth: 0n })).toBe(2n)
	expect(securityPoolMintFee(900n, state)).toBe(10n)
	expect(securityPoolMintFee(365_000n, { ...state, outcomeSupplyAttoShares: 0n, annualFeeBps: 0n })).toBe(10n)
	expect(() => securityPoolMintWithinBudget(10n, { ...state, cashAttoEth: 0n })).toThrow('backing exhausted')
})

test('#1640 authoritative fee revalidation reduces a seed that underestimates fractional fees', async () => {
	const { securityPoolMintForQuotedBudget } = await import('./securityPoolMint')
	const seen: bigint[] = []
	const result = await securityPoolMintForQuotedBudget(100n, 90n, async cash => {
		seen.push(cash)
		return 11n
	})
	expect(result).toEqual({ cash: 89n, fee: 11n })
	expect(seen).toEqual([90n, 89n])
})
