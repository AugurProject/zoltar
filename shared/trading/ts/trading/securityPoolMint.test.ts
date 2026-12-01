import { expect, test } from 'bun:test'
import { securityPoolMintFee, securityPoolMintWithinBudget, type SecurityPoolMintFees } from './securityPoolMint'

const state: SecurityPoolMintFees = { securityMultiplierBps: 20_000n, purchaseFeeBps: 100n, minimumPurchaseFeeAttoEth: 10n, annualFeeBps: 1_000n, feePrincipalAttoEth: 100n, cashAttoEth: 90n, outcomeSupplyAttoShares: 100n }

test('a budget includes fixed, backing, and resolution fees without overspending', () => {
	for (const minimumPurchaseFeeAttoEth of [0n, 10n, 100n]) {
		for (const purchaseFeeBps of [0n, 100n, 10_000n]) {
			const fees = { ...state, minimumPurchaseFeeAttoEth, purchaseFeeBps }
			for (const budget of [0n, 1n, 10n, 99n, 1_000n, 10n ** 18n]) {
				const cash = securityPoolMintWithinBudget(budget, fees)
				if (cash > 0n) expect(cash + securityPoolMintFee(cash, fees)).toBeLessThanOrEqual(budget)
				expect(cash + 1n + securityPoolMintFee(cash + 1n, fees)).toBeGreaterThan(budget)
			}
		}
	}
})

test('zero supply starts at one share per collateral unit; existing fees use historical principal', () => {
	expect(securityPoolMintFee(365_000n, { ...state, minimumPurchaseFeeAttoEth: 0n, purchaseFeeBps: 0n, outcomeSupplyAttoShares: 0n })).toBe(5_200n)
	expect(securityPoolMintFee(900n, { ...state, minimumPurchaseFeeAttoEth: 0n, purchaseFeeBps: 0n })).toBe(15n)
	expect(() => securityPoolMintWithinBudget(10n, { ...state, cashAttoEth: 0n })).toThrow('backing exhausted')
})

test('#1834 shares worth more than their fee principal still charge the purchase its full principal', () => {
	// 900 cash mints 1,000 shares whose proportional principal is only 100; the resolution premium uses 900.
	expect(securityPoolMintFee(900n, { ...state, minimumPurchaseFeeAttoEth: 0n, purchaseFeeBps: 0n, feePrincipalAttoEth: 10n })).toBe(13n)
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
