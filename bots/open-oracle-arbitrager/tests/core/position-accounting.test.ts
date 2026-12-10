import { describe, expect, test } from 'bun:test'
import { classifyPositionReport, hasTrackedReportPosition, expectedWithdrawalToken2, hedgedProfitBeforeGasToken1, realizedNetProfitWeth, recoveredHedgedProfitBeforeGasWeth, replacementCredit } from '#core/position-accounting'
import { WETH_VALUATION } from '#core/collateral-valuation'

describe('position accounting', () => {
	test('blocks duplicate entries only for journaled exposure on the same account and report in the active journal', () => {
		const account = '0x0000000000000000000000000000000000000001'
		const otherAccount = '0x0000000000000000000000000000000000000002'
		const position = { account, reportId: '7', status: 'open' } as const
		expect(hasTrackedReportPosition([], account, 7n)).toBe(false)
		for (const status of ['open', 'pending-entry', 'replaced', 'recovery-required', 'closed-pending-finality'] as const) expect(hasTrackedReportPosition([{ ...position, status }], account, 7n)).toBe(true)
		for (const status of ['closed', 'expired-not-included'] as const) expect(hasTrackedReportPosition([{ ...position, status }], account, 7n)).toBe(false)
		expect(hasTrackedReportPosition([position], undefined, 7n)).toBe(false)
		expect(hasTrackedReportPosition([position], otherAccount, 7n)).toBe(false)
		expect(hasTrackedReportPosition([position], account, 8n)).toBe(false)
	})

	test('classifies two disputes by one signer using the authenticated round', () => {
		const account = '0x0000000000000000000000000000000000000001'
		const earlier = { account, reportDisputeIndex: '1', reportAmount1: '1400', reportAmount2: '1300' } as const
		const current = { account, reportDisputeIndex: '3', reportAmount1: '2744', reportAmount2: '2550' } as const
		const game = { currentReporter: account, currentAmount1: 2744n, currentAmount2: 2550n, numReports: 4n } as const
		expect(classifyPositionReport(earlier, game)).toBe('replaced')
		expect(classifyPositionReport(current, game)).toBe('current')
		expect(classifyPositionReport({ ...earlier, reportDisputeIndex: undefined }, game)).toBe('unknown')
		expect(classifyPositionReport({ ...current, reportDisputeIndex: undefined }, game)).toBe('unknown')
	})

	test('uses actual swap execution rather than the pre-submission quote', () => {
		expect(hedgedProfitBeforeGasToken1('sell-rep', 1_200n, 1_000n, 10n, 20n)).toBe(170n)
		expect(hedgedProfitBeforeGasToken1('buy-rep', 900n, 1_000n, 10n, 20n)).toBe(100n)
	})

	test('includes the exact settler reward and all entry and lifecycle gas in realized P&L', () => {
		expect(realizedNetProfitWeth(170n, 20n, 40n, 30n)).toBe(120n)
	})

	test('recovers actual post-crash hedge economics instead of retaining the staged quote', () => {
		expect(recoveredHedgedProfitBeforeGasWeth('sell-rep', 300n, 4_000n, 4_200n, WETH_VALUATION)).toBe(500n)
		expect(recoveredHedgedProfitBeforeGasWeth('buy-rep', 300n, 4_000n, 4_200n, WETH_VALUATION)).toBe(100n)
	})

	test('requires hedge-neutral inventory before realizing a lifecycle', () => {
		expect(expectedWithdrawalToken2('sell-rep', 1_000n, 900n)).toBe(1_000n)
		expect(expectedWithdrawalToken2('sell-rep', 1_000n, 1_300n)).toBe(1_300n)
		expect(expectedWithdrawalToken2('buy-rep', 1_000n, 1_300n)).toBe(1_300n)
	})

	test('derives the displaced reporter credit from the authenticated report transition', () => {
		expect(replacementCredit({ feePercentage: 100_000n, newAmount1: 1_500n, newAmount2: 900n, oldAmount1: 1_200n, oldAmount2: 1_000n })).toEqual({
			amount: 2_412n,
			token: 'token1',
		})
		expect(replacementCredit({ feePercentage: 100_000n, newAmount1: 1_300n, newAmount2: 1_200n, oldAmount1: 1_200n, oldAmount2: 1_000n })).toEqual({
			amount: 2_010n,
			token: 'token2',
		})
	})
})
