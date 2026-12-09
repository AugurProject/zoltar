import { estimateBudgetMint, estimateBudgetSpend } from '../../protocol/minting.js'
import { describe, expect, test } from 'bun:test'
import { formatCurrencyInputBalance } from '@zoltar/ui-core-shared/lib/formatters.js'
import { quoteEnterPosition } from '@zoltar/trading-shared/trading/positions'
import { formatTrimmedUnits } from '@zoltar/ui-core-shared/lib/formatters.js'
import * as commonCopy from '@zoltar/ui-core-shared/copy/common.js'
import { getDecimalSeparatorError } from '@zoltar/ui-core-shared/forms/decimal.js'
import { authoritativeQuoteMoved, buyReturn, holdingAfterTrade, ticketInputsAfterSelection, tradeTicketModel, type TicketInputs, type TradeTicketInputs } from '../../features/live/tradeTicketModel.js'
import { shareBalanceScope, type LiveBalances } from '../../protocol/live.js'
import { DEFAULT_TRADE_SETTINGS } from '../../lib/tradeSettings.js'
import { MINIMUM_SLIPPAGE_BPS, minimumAfterSlippage } from '../../protocol/tradeQuote.js'
import { formatOutcomeQuantity } from '../../lib/shareValue.js'
import * as ticketCopy from '../../copy/tradeTicket.js'
import * as availabilityCopy from '../../copy/availability.js'
import { ETH_GAS_RESERVE_ATTO_ETH } from '@zoltar/ui-core-shared/lib/ethGasReserve.js'
import { liveMarketFixture, ticketEstimateFor, ticketModelFor } from '../support/liveMarketFixture.js'

const eth = 10n ** 18n
const shares = 10n ** 18n

// One ETH mints one complete set; the pool holds 100 YES and 100 NO.
const market = liveMarketFixture()
const balances: LiveBalances = { scope: shareBalanceScope(market), yes: 10n * shares, no: 0n, invalid: 2n * shares, lp: 0n }

const ready: TradeTicketInputs = {
	market,
	mode: 'entry',
	side: 'YES',
	amount: '1',
	amountSettling: false,
	settings: DEFAULT_TRADE_SETTINGS,
	balances,
	balanceState: 'ready',
	walletConnected: true,
	networkMismatchReason: undefined,
	walletEthAttoEth: 5n * eth,
	walletEthState: 'ready',
	marketClosed: false,
	nowSeconds: 1n,
	acknowledgedImpactBps: undefined,
	workflowLocked: false,
}

function feeTicketMarket(timestamp: bigint, feeRateAttoEthPerSecond: bigint, feeEndTime: bigint) {
	return {
		...market,
		valuation: {
			timestamp,
			feeEndTime,
			projectedCollateralAttoEth: eth,
			feeAccounting: {
				settlementCollateralAttoEth: eth,
				totalUnderwritingLimitAttoEth: eth,
				feeEligibleUnderwritingLimitAttoEth: eth,
				lastFeeCheckpointNativeTime: timestamp,
				linearFee: { rateAttoEthPerSecond: feeRateAttoEthPerSecond, endTime: feeEndTime },
			},
		},
	}
}

describe('trade ticket estimate', () => {
	test('blocks last-second and 60-second market windows, allowing 61 seconds', () => {
		for (const remaining of [1n, 60n, 61n]) {
			const endingMarket = { ...market, endTime: 100n + remaining }
			const ending = tradeTicketModel({ ...ready, market: endingMarket, ...{ nowSeconds: 100n } })
			expect(ending.availability.disabled).toBe(remaining <= 60n)
		}
	})

	test('blocks a sell whose approved ETH minimum cannot cover holding fees through validity', () => {
		// About 0.12% of collateral accrues as fees over the 20-minute validity: more than the minimum tolerance, less than the default.
		const feeMarket = feeTicketMarket(2n, eth / 1_000_000n, 1_000_000n)
		const result = tradeTicketModel({ ...ready, market: feeMarket, mode: 'exit', amount: '0.01', settings: { slippageBps: MINIMUM_SLIPPAGE_BPS, validityMinutes: 20n } })
		expect(result.availability.disabled).toBe(true)
		expect(result.availability.reason).toContain('Holding fees')
		const protectedResult = tradeTicketModel({ ...ready, market: feeMarket, mode: 'exit', amount: '0.01' })
		expect(protectedResult.availability.disabled).toBe(false)
	})

	test('covers holding fees through validity measured from the current ticket clock', () => {
		const feeMarket = feeTicketMarket(2n, eth / 1_000_000n, 20_000n)
		const result = tradeTicketModel({ ...ready, market: feeMarket, mode: 'exit', amount: '0.01', nowSeconds: 10_000n })
		expect(result.availability.reason).toBe(availabilityCopy.holdingFeesBoundsReason)
	})

	test('caps sell fee coverage before the question closes', () => {
		const feeMarket = { ...feeTicketMarket(100n, eth / 100_000n, 20_000n), endTime: 200n }
		const result = tradeTicketModel({ ...ready, market: feeMarket, mode: 'exit', amount: '0.01', nowSeconds: 100n })
		expect(result.availability.disabled).toBe(false)
	})

	test('prices a buy locally with the router math and the slippage minimum', () => {
		const estimate = ticketEstimateFor(market, 'entry', '1')
		if (estimate.kind !== 'entry') throw new Error('Expected a buy estimate')
		expect(estimate.quote).toEqual(quoteEnterPosition('YES', shares, market))
		expect(estimate.minimumLongShares).toBe((estimate.quote.totalLongShares * 9_950n) / 10_000n)
		// Half the position is swapped against a 100-share pool: about 1% worse on that half, 0.5% overall.
		expect(estimate.impactBps).toBeGreaterThan(40n)
		expect(estimate.impactBps).toBeLessThan(60n)
		expect(estimate.quote.conditionalYesBpsAfter).toBeGreaterThan(estimate.quote.conditionalYesBpsBefore)
	})

	test('sells at most the requested shares and pays the complete-set value', () => {
		const estimate = ticketEstimateFor(market, 'exit', '2', { ...balances, invalid: 10n * shares })
		if (estimate.kind !== 'exit') throw new Error('Expected a sell estimate')
		expect(estimate.quote.totalLongShares).toBeLessThanOrEqual(2n * shares)
		expect(estimate.receiveAttoEth).toBe(estimate.quote.completeSetShares)
		expect(estimate.minimumAttoEth).toBe((estimate.receiveAttoEth * 9_950n) / 10_000n)
		expect(estimate.maximumLongShares).toBeLessThanOrEqual(balances.yes)
		// The router takes up to the signed maximum from the wallet, so the slippage allowance comes out of the typed amount, never on top of it.
		expect(estimate.maximumLongShares).toBeLessThanOrEqual(2n * shares)
		expect(estimate.maximumLongShares).toBeGreaterThanOrEqual(estimate.quote.totalLongShares)
		expect(estimate.quote.conditionalYesBpsAfter).toBeLessThan(estimate.quote.conditionalYesBpsBefore)
	})

	test('never signs more shares than typed at any slippage tolerance', () => {
		const holding = { ...balances, yes: 50n * shares, invalid: 50n * shares }
		for (const slippageBps of [MINIMUM_SLIPPAGE_BPS, 50n, 100n, 300n])
			for (const amount of ['0.000001', '0.5', '2', '7.123456789', '20']) {
				const { estimate } = tradeTicketModel({ ...ready, mode: 'exit', amount, balances: holding, settings: { ...DEFAULT_TRADE_SETTINGS, slippageBps } })
				if (estimate?.kind !== 'exit') throw new Error(`Expected a sell estimate for ${amount}`)
				expect(estimate.maximumLongShares).toBeLessThanOrEqual(estimate.requestedShares)
				expect(estimate.maximumLongShares).toBeGreaterThanOrEqual(estimate.quote.totalLongShares)
			}
	})

	test('reports the profit a buy makes if its outcome wins, the nominal input-share fee, and the holding after the trade', () => {
		const buy = ticketEstimateFor(market, 'entry', '1')
		if (buy.kind !== 'entry') throw new Error('Expected a buy estimate')
		const { payoutAttoEth, profitAttoEth, returnBps } = buyReturn(buy, market)
		// One ETH backs one share here, so the payout is the Yes received and the profit is what it exceeds the ETH paid by.
		expect(payoutAttoEth).toBe(buy.quote.totalLongShares)
		expect(profitAttoEth).toBe(buy.quote.totalLongShares - eth)
		expect(returnBps).toBe((profitAttoEth * 10_000n) / eth)
		// A buy pays the nominal fee in the opposite outcome, retaining fractional precision.
		expect(buy.quote.feeNumerator).toBe(buy.quote.completeSetShares * market.feeBps)
		expect(buy.quote.feeDenominator).toBe(10_000n)
		expect(holdingAfterTrade(buy, balances)).toBe(balances.yes + buy.quote.totalLongShares)
		expect(holdingAfterTrade(buy, undefined)).toBeUndefined()
		const sell = ticketEstimateFor(market, 'exit', '2', { ...balances, invalid: 10n * shares })
		if (sell.kind !== 'exit') throw new Error('Expected an exit estimate')
		expect(sell.quote.feeNumerator).toBe(sell.quote.longSharesSwapped * market.feeBps)
		expect(holdingAfterTrade(sell, balances)).toBe(balances.yes - sell.quote.totalLongShares)
		// A sale above the holding leaves nothing to report.
		expect(holdingAfterTrade(sell, { ...balances, yes: shares })).toBeUndefined()
	})

	test('reports amounts too small to trade instead of an estimate', () => {
		const expensive = liveMarketFixture({ shareTokenSupplyAttoShares: 1n, settlementCollateralAttoEth: eth })
		expect(ticketModelFor(expensive, 'entry', '0.000000000000000001')).toMatchObject({ estimate: undefined, estimateProblem: ticketCopy.amountTooSmall })
		expect(ticketModelFor(market, 'exit', '0.000000000000000001', balances)).toMatchObject({ estimate: undefined, estimateProblem: ticketCopy.amountTooSmall })
		expect(ticketModelFor(market, 'entry', '0')).toMatchObject({ estimate: undefined, estimateProblem: undefined })
	})

	test('stops the submission when the chain prices past the slippage bound', () => {
		const buy = ticketEstimateFor(market, 'entry', '1')
		const sell = ticketEstimateFor(market, 'exit', '2', balances)
		expect(authoritativeQuoteMoved(buy, buy.quote.totalLongShares)).toBeFalse()
		expect(authoritativeQuoteMoved(buy, buy.kind === 'entry' ? buy.minimumLongShares - 1n : 0n)).toBeTrue()
		expect(authoritativeQuoteMoved(sell, sell.quote.totalLongShares)).toBeFalse()
		expect(authoritativeQuoteMoved(sell, sell.kind === 'exit' ? sell.maximumLongShares + 1n : 0n)).toBeTrue()
	})
})

describe('trade ticket inputs', () => {
	test('parses ETH and share amounts at their own precision and starts empty', () => {
		expect(ticketModelFor(market, 'entry', '')).toMatchObject({ parsedAmount: undefined, amountError: undefined })
		expect(ticketModelFor(market, 'entry', '0.5').parsedAmount).toBe(5n * 10n ** 17n)
		expect(ticketModelFor(market, 'exit', '1.5').parsedAmount).toBe(15n * 10n ** 17n)
		expect(ticketModelFor(market, 'exit', '0.0000000000000000001').amountError).toBe(commonCopy.formatDecimalPrecisionError(18))
		expect(formatCurrencyInputBalance(15n * 10n ** 17n, 18)).toBe('1.5')
		expect(formatCurrencyInputBalance(1_000n * shares, 18)).toBe('1000')
	})

	test('names what is wrong with an amount that cannot be read', () => {
		for (const mode of ['entry', 'exit'] as const) {
			expect(ticketModelFor(market, mode, 'abc').amountError).toBe(commonCopy.amountInvalidError)
			expect(ticketModelFor(market, mode, '1e3').amountError).toBe(commonCopy.amountInvalidError)
			expect(ticketModelFor(market, mode, '-1').amountError).toBe(commonCopy.amountPositiveRequiredError)
			expect(ticketModelFor(market, mode, '1,234.5').amountError).toBe(getDecimalSeparatorError())
			// The button gives the same reason as the field.
			expect(ticketModelFor(market, mode, '-1', balances).availability.reason).toBe(commonCopy.amountPositiveRequiredError)
		}
		// Zero is still being typed towards an amount, so only the button says it is not enough.
		expect(ticketModelFor(market, 'entry', '0').amountError).toBeUndefined()
	})

	test('offers 25%, 50%, and the largest insured sale as shortcuts', () => {
		const { shortcuts, sellable } = ticketModelFor(market, 'exit', '', balances)
		expect(shortcuts.map(shortcut => shortcut.label)).toEqual([ticketCopy.quarter, ticketCopy.half, ticketCopy.max])
		if (sellable === undefined) throw new Error('Expected a sellable amount')
		// The percentages divide what can be sold now, like Max, so none fills a sale the INVALID balance cannot insure.
		expect(shortcuts[0]?.value).toBe((sellable / 4n / 10n ** 10n) * 10n ** 10n)
		expect(shortcuts[1]?.value).toBe((sellable / 2n / 10n ** 10n) * 10n ** 10n)
		for (const shortcut of shortcuts) expect(ticketModelFor(market, 'exit', formatCurrencyInputBalance(shortcut.value, 18), balances).shortfall).toBeUndefined()
		// INVALID (2 shares) bounds the complete sets, so Max is well below the 10-share holding.
		expect(shortcuts[2]?.value).toBe(sellable)
		expect(sellable).toBeGreaterThan(2n * shares)
		expect(sellable).toBeLessThan(5n * shares)
		expect(ticketModelFor(market, 'exit', '', { ...balances, yes: 0n }).shortcuts).toEqual([])
		// Without INVALID nothing can be sold, so no percentage of the holding is offered either.
		expect(ticketModelFor(market, 'exit', '', { ...balances, invalid: 0n }).shortcuts).toEqual([])
		// When only the holding limits the sale, all of it can be entered; the slippage allowance comes out of it.
		const holdingBound = { ...balances, yes: shares, invalid: 10n * shares }
		expect(ticketModelFor(market, 'exit', '', holdingBound).sellable).toBe(shares)
		expect(ticketModelFor(market, 'exit', '1', holdingBound).availability).toEqual({ disabled: false, reason: undefined })
	})

	test('caps the sell shortcuts where the price impact would be refused', () => {
		const large = { ...balances, yes: 1_000n * shares, invalid: 1_000n * shares }
		const { shortcuts, sellable } = ticketModelFor(market, 'exit', '', large)
		const maximum = shortcuts[2]?.value
		if (maximum === undefined || sellable === undefined) throw new Error('Missing Max shortcut')
		// The holding and its INVALID cover far more, but this pool absorbs much less before the 15% limit.
		expect(sellable).toBeLessThan(100n * shares)
		for (const shortcut of shortcuts) expect(ticketModelFor(market, 'exit', formatCurrencyInputBalance(shortcut.value, 18), large).impactTier).not.toBe('blocked')
		expect(ticketModelFor(market, 'exit', formatCurrencyInputBalance(maximum + shares, 18), large).impactTier).toBe('blocked')
	})

	test('offers buy shortcuts for 25%, 50%, and all of the wallet ETH less the gas reserve', () => {
		const buyShortcuts = (walletEthAttoEth: bigint | undefined) => tradeTicketModel({ ...ready, amount: '', walletEthAttoEth }).shortcuts
		const spendable = 5n * eth - ETH_GAS_RESERVE_ATTO_ETH
		const expected = [
			{ label: ticketCopy.quarter, value: spendable / 4n },
			{ label: ticketCopy.half, value: spendable / 2n },
			{ label: ticketCopy.max, value: spendable },
		]
		expect(buyShortcuts(5n * eth)).toEqual(expected)
		// The amounts are trimmed to eight decimals like the sell shortcuts, never above what can be spent.
		expect(buyShortcuts(5n * eth + 123_456_789n)).toEqual(expected)
		expect(buyShortcuts(ETH_GAS_RESERVE_ATTO_ETH)).toEqual([])
		expect(buyShortcuts(undefined)).toEqual([])
	})

	test('caps the buy shortcuts where the price impact would be refused, so none fills a blocked trade', () => {
		const shortcuts = tradeTicketModel({ ...ready, amount: '', walletEthAttoEth: 10_000n * eth }).shortcuts
		expect(shortcuts.map(shortcut => shortcut.label)).toEqual([ticketCopy.quarter, ticketCopy.half, ticketCopy.max])
		const maximum = shortcuts[2]?.value
		if (maximum === undefined) throw new Error('Missing Max shortcut')
		// The wallet could pay far more, but this pool absorbs much less before the 15% limit.
		expect(maximum).toBeLessThan(100n * eth)
		for (const shortcut of shortcuts) expect(ticketModelFor(market, 'entry', formatCurrencyInputBalance(shortcut.value, 18)).impactTier).not.toBe('blocked')
		expect(ticketModelFor(market, 'entry', formatCurrencyInputBalance(maximum + eth / 10n, 18)).impactTier).toBe('blocked')
	})

	test('caps the buy shortcuts at what the question ledger can still mint and states that limit above it', () => {
		const limited = { ...market, availableMintingCapacityAttoEth: 2n * eth }
		const shortcuts = tradeTicketModel({ ...ready, market: limited, amount: '' }).shortcuts
		expect(shortcuts).toEqual([
			{ label: ticketCopy.quarter, value: eth / 2n },
			{ label: ticketCopy.half, value: eth },
			{ label: ticketCopy.max, value: 2n * eth },
		])
		expect(tradeTicketModel({ ...ready, market: limited, amount: '2' }).availability).toEqual({ disabled: false, reason: undefined })
		expect(tradeTicketModel({ ...ready, market: limited, amount: '2.5' }).availability).toEqual({ disabled: true, reason: ticketCopy.formatMintingCapacityReason('2') })
		const exhausted = { ...market, availableMintingCapacityAttoEth: 0n }
		expect(tradeTicketModel({ ...ready, market: exhausted, amount: '' }).shortcuts).toEqual([])
		expect(tradeTicketModel({ ...ready, market: exhausted, amount: '1' }).availability.reason).toBe(ticketCopy.mintingCapacityExhaustedReason)
		// Selling burns complete sets instead of minting them, so the capacity never limits a sale.
		expect(tradeTicketModel({ ...ready, market: exhausted, mode: 'exit', amount: '1' }).availability).toEqual({ disabled: false, reason: undefined })
	})

	test('allows a fee-inclusive buy above the limit when the mint cash fits', () => {
		if (market.mintFees === undefined) throw new Error('Missing mint fee fixture')
		const limited = { ...market, availableMintingCapacityAttoEth: 2n * eth, mintFees: { ...market.mintFees, minimumPurchaseFeeAttoEth: eth / 10n } }
		expect(tradeTicketModel({ ...ready, market: limited, amount: '2.1' }).availability.disabled).toBe(false)
		expect(tradeTicketModel({ ...ready, market: limited, amount: '2.2' }).availability.reason).toContain('cannot mint more')
	})

	test('states the price-impact limit instead of the minting capacity when the capacity itself would be refused for impact', () => {
		// The pool could mint far more than this market absorbs within the 15% impact limit.
		const deepCapacity = { ...market, availableMintingCapacityAttoEth: 500n * eth }
		const overCapacity = tradeTicketModel({ ...ready, market: deepCapacity, amount: '600', walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: 10_000n })
		const largest = tradeTicketModel({ ...ready, market: deepCapacity, amount: '', walletEthAttoEth: 1_000n * eth }).shortcuts[2]?.value
		if (largest === undefined) throw new Error('Missing Max shortcut')
		expect(largest).toBeLessThan(500n * eth)
		const largestText = formatTrimmedUnits(largest, 18, 6)
		expect(overCapacity.availability.reason).toBe(ticketCopy.formatPriceImpactBlockedReason(`${largestText} ETH`))
		// Following the stated amount is accepted.
		expect(tradeTicketModel({ ...ready, market: deepCapacity, amount: largestText, walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: 10_000n }).availability.disabled).toBeFalse()
	})

	test('names an empty or zero amount as the reason the action is disabled', () => {
		expect(tradeTicketModel({ ...ready, amount: '' }).availability).toEqual({ disabled: true, reason: 'Enter an amount.' })
		expect(tradeTicketModel({ ...ready, amount: '0' }).availability).toEqual({ disabled: true, reason: availabilityCopy.amountPositiveReason })
		expect(tradeTicketModel({ ...ready, mode: 'exit', amount: '' }).availability.reason).toBe('Enter an amount.')
	})

	test('clears the amount when its unit changes and never carries an accepted price impact to another trade', () => {
		const buyYes: TicketInputs = { mode: 'entry', side: 'YES', amount: '0.5', acknowledgedImpactBps: 800n, requoteNotice: undefined }
		// ETH buys either outcome, so the amount survives a side change on a buy; the acknowledgment named the other trade.
		expect(ticketInputsAfterSelection(buyYes, { side: 'NO' })).toEqual({ ...buyYes, side: 'NO', acknowledgedImpactBps: undefined })
		// 0.5 ETH must not become 0.5 shares.
		expect(ticketInputsAfterSelection(buyYes, { mode: 'exit' })).toEqual({ ...buyYes, mode: 'exit', amount: '', acknowledgedImpactBps: undefined })
		const sellYes: TicketInputs = { ...buyYes, mode: 'exit' }
		expect(ticketInputsAfterSelection(sellYes, { side: 'NO' })).toEqual({ ...sellYes, side: 'NO', amount: '', acknowledgedImpactBps: undefined })
		expect(ticketInputsAfterSelection(sellYes, { mode: 'entry' }).amount).toBe('')
		// Selecting what is already selected changes nothing.
		expect(ticketInputsAfterSelection(buyYes, { mode: 'entry', side: 'YES' })).toBe(buyYes)
	})
})

describe('trade ticket model', () => {
	test('prices without a wallet and steps the button through connect, network, and the action', () => {
		const disconnected = tradeTicketModel({ ...ready, walletConnected: false, balances: undefined, balanceState: 'disconnected', walletEthAttoEth: undefined })
		expect(disconnected.estimate).toBeDefined()
		expect(disconnected.primaryStep).toBe('connect')
		expect(tradeTicketModel({ ...ready, networkMismatchReason: 'Switch to Local.' }).primaryStep).toBe('switch-network')
		const connected = tradeTicketModel(ready)
		expect(connected.primaryStep).toBe('submit')
		expect(connected.actionLabel).toBe('Buy Yes')
		expect(connected.availability).toEqual({ disabled: false, reason: undefined })
		expect(tradeTicketModel({ ...ready, mode: 'exit', amount: '1' }).actionLabel).toBe('Sell Yes')
	})

	test('waits for typing to settle and explains blockers in order', () => {
		expect(tradeTicketModel({ ...ready, amountSettling: true }).availability).toEqual({ disabled: true, loading: true, reason: ticketCopy.updatingEstimate })
		expect(tradeTicketModel({ ...ready, amount: '6' }).availability.reason).toBe(availabilityCopy.insufficientEthReason)
		// The amount field says the same, so the cause sits next to the number that caused it.
		expect(tradeTicketModel({ ...ready, amount: '6' }).insufficientReason).toBe(availabilityCopy.insufficientEthReason)
		expect(tradeTicketModel({ ...ready, mode: 'exit', amount: '11' }).insufficientReason).toBe(availabilityCopy.formatInsufficientOutcomeReason('YES'))
		expect(tradeTicketModel(ready).insufficientReason).toBeUndefined()
		expect(tradeTicketModel({ ...ready, marketClosed: true }).availability.reason).toBe(ticketCopy.tradingEndedReason)
		expect(tradeTicketModel({ ...ready, workflowLocked: true }).availability.reason).toBe(availabilityCopy.transactionInProgressReason)
	})

	test('waits for an unknown wallet ETH balance instead of skipping the funds check', () => {
		expect(tradeTicketModel({ ...ready, walletEthAttoEth: undefined, walletEthState: 'loading' }).availability).toEqual({ disabled: true, loading: true, reason: availabilityCopy.balancesLoadingReason })
		expect(tradeTicketModel({ ...ready, walletEthAttoEth: undefined, walletEthState: 'error' }).availability).toEqual({ disabled: true, reason: availabilityCopy.balancesUnavailableReason })
		// A sale pays ETH out, so it does not wait for the ETH balance.
		expect(tradeTicketModel({ ...ready, mode: 'exit', walletEthAttoEth: undefined, walletEthState: 'loading' }).availability).toEqual({ disabled: false, reason: undefined })
	})

	test('keeps the gas reserve in the wallet when a buy would spend the whole ETH balance', () => {
		const reserveReason = ticketCopy.gasReserveReason('0.01')
		expect(tradeTicketModel({ ...ready, amount: '5' }).availability).toEqual({ disabled: true, reason: reserveReason })
		expect(tradeTicketModel({ ...ready, amount: '4.995' }).availability.reason).toBe(reserveReason)
		expect(tradeTicketModel({ ...ready, amount: '4.99' }).availability).toEqual({ disabled: false, reason: undefined })
	})

	test('explains an INVALID shortfall inline and names what can be sold instead', () => {
		const model = tradeTicketModel({ ...ready, mode: 'exit', amount: '8' })
		expect(model.shortfall?.invalidHeld).toBe(2n * shares)
		expect(model.shortfall?.invalidRequired).toBeGreaterThan(2n * shares)
		expect(model.availability.reason).toBe(ticketCopy.invalidCoverageReason)
		expect(model.sellable).toBeGreaterThanOrEqual(model.shortcuts[2]?.value ?? 0n)
	})

	test('cautions above 2% impact, asks for acknowledgment above 5%, and refuses above 15%', () => {
		expect(tradeTicketModel({ ...ready, amount: '1' }).impactTier).toBe('low')
		expect(tradeTicketModel({ ...ready, amount: '8', walletEthAttoEth: 1_000n * eth }).impactTier).toBe('caution')
		const warning = tradeTicketModel({ ...ready, amount: '20', walletEthAttoEth: 1_000n * eth })
		expect(warning.impactTier).toBe('warning')
		expect(warning.availability.reason).toBe(ticketCopy.acknowledgeImpactReason)
		const accepted = warning.estimate?.impactBps
		expect(tradeTicketModel({ ...ready, amount: '20', walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: accepted }).availability.disabled).toBeFalse()
		// An acknowledgment covers only the impact it named: a larger trade or a moved pool asks again.
		const larger = tradeTicketModel({ ...ready, amount: '25', walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: accepted })
		expect(larger.impactTier).toBe('warning')
		expect(larger.impactAcknowledged).toBeFalse()
		expect(larger.availability.reason).toBe(ticketCopy.acknowledgeImpactReason)
		const blocked = tradeTicketModel({ ...ready, amount: '80', walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: 10_000n })
		expect(blocked.impactTier).toBe('blocked')
		// The reason names the largest amount this pool takes within the limit, the same amount Max fills.
		const largest = tradeTicketModel({ ...ready, amount: '', walletEthAttoEth: 1_000n * eth }).shortcuts[2]?.value
		if (largest === undefined) throw new Error('Missing Max shortcut')
		const largestText = formatTrimmedUnits(largest, 18, 6)
		expect(blocked.availability.reason).toBe(ticketCopy.formatPriceImpactBlockedReason(`${largestText} ETH`))
		expect(tradeTicketModel({ ...ready, amount: largestText, walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: 10_000n }).impactTier).not.toBe('blocked')
		const blockedSale = tradeTicketModel({ ...ready, mode: 'exit', amount: '80', balances: { ...balances, yes: 1_000n * shares, invalid: 1_000n * shares } })
		expect(blockedSale.impactTier).toBe('blocked')
		const sellable = blockedSale.sellable
		if (sellable === undefined) throw new Error('Expected a sellable amount')
		expect(blockedSale.availability.reason).toBe(ticketCopy.formatPriceImpactBlockedReason(formatOutcomeQuantity(sellable, 'YES', 6, 'down')))
	})
})

test('USDC buys parse collateral decimals without subtracting an ETH gas reserve from tokens', () => {
	const collateral = { token: '0x00000000000000000000000000000000000000aa' as const, symbol: 'USDC', decimals: 6, native: false }
	const result = tradeTicketModel({ ...ready, amount: '1.000001', market: { ...market, collateral }, walletEthAttoEth: 2_000_000n })
	expect(result.parsedAmount).toBe(1_000_001n)
	expect(result.insufficientReason).toBeUndefined()
	expect(tradeTicketModel({ ...ready, amount: '1.0000001', market: { ...market, collateral } }).amountError).toBeDefined()
})

test('a sale bounds its collateral output by slippage', () => {
	const sell = ticketEstimateFor(market, 'exit', '2', balances)
	if (sell.kind !== 'exit') throw new Error('Expected a sale estimate')
	expect(sell.minimumAttoEth).toBe(minimumAfterSlippage(sell.receiveAttoEth, DEFAULT_TRADE_SETTINGS.slippageBps))
	// A chain quote whose collateral falls below the displayed minimum stops the submission.
	expect(authoritativeQuoteMoved(sell, sell.quote.totalLongShares, sell.minimumAttoEth)).toBeFalse()
	expect(authoritativeQuoteMoved(sell, sell.quote.totalLongShares, sell.minimumAttoEth - 1n)).toBeTrue()
})

test('small-unit sale impact retains the fractional spot cost', () => {
	const pool = { ...market, yesReserve: 1_001n, noReserve: 1_002n }
	const quote = ticketEstimateFor(pool, 'exit', '0.000000000000000004')
	expect(quote.impactBps).toBe(4n)
})

test('an exhausted pool has no buy estimate or purchase shortcuts', () => {
	const pool = { ...market, settlementCollateralAttoEth: 0n, shareTokenSupplyAttoShares: eth }
	const ticket = tradeTicketModel({ ...ready, market: pool })
	expect(ticket.estimate).toBeUndefined()
	expect(ticket.shortcuts).toEqual([])
})

test('token entry needs expected spend rather than the unused budget ceiling (#1768)', () => {
	const collateral = { token: '0x00000000000000000000000000000000000000aa' as const, symbol: 'USDC', decimals: 6, native: false }
	const tokenMarket = { ...market, collateral, mintFees: { minimumPurchaseFeeAttoEth: 20_000n, annualFeeBps: 0n, purchaseFeePeriod: 7n * 86_400n, feePrincipalAttoEth: 0n } }
	const result = tradeTicketModel({ ...ready, amount: '1', market: tokenMarket, walletEthAttoEth: 999_950n })
	expect(result.insufficientReason).toBeUndefined()
})

test('#1757 buy economics use expected spend while retaining the funding ceiling', () => {
	const chargedMarket = { ...market, mintFees: { annualFeeBps: 10_000n, purchaseFeePeriod: 30n * 86_400n, minimumPurchaseFeeAttoEth: 1n, feePrincipalAttoEth: 10n ** 18n, feeEndTimestamp: market.endTime, currentTimestamp: 1n } }
	const estimate = ticketEstimateFor(chargedMarket, 'entry', '1')
	if (estimate.kind !== 'entry') throw new Error('Expected buy')
	const spend = estimateBudgetSpend(chargedMarket, estimate.payAttoEth)
	if (spend === undefined) throw new Error('Expected spend')
	expect(spend).toBeLessThan(estimate.payAttoEth)
	expect(buyReturn(estimate, chargedMarket).profitAttoEth).toBe(buyReturn(estimate, chargedMarket).payoutAttoEth - spend)
})

test('#1773 unvalidated live mint output is withheld until the input-specific purchase quote passes', () => {
	const pending = { ...market, requiresMintQuote: true }
	expect(estimateBudgetSpend(pending, eth)).toBeUndefined()
	const validated = { ...pending, mintQuote: { budget: eth, cash: eth / 2n, fee: 1n } }
	expect(estimateBudgetSpend(validated, eth)).toBe(eth / 2n + 1n)
	expect(estimateBudgetSpend(validated, eth + 1n)).toBeUndefined()
})

test('a refused buy names the same price-impact limit when the live market quotes only the entered budget', () => {
	const budget = 80n * eth
	const unquoted = tradeTicketModel({ ...ready, amount: '80', walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: 10_000n })
	const cash = estimateBudgetMint(market, budget)
	if (cash === undefined) throw new Error('Expected mint cash')
	const quoted = tradeTicketModel({ ...ready, market: { ...market, requiresMintQuote: true, mintQuote: { budget, cash, fee: 0n } }, amount: '80', walletEthAttoEth: 1_000n * eth, acknowledgedImpactBps: 10_000n })
	expect(quoted.impactTier).toBe('blocked')
	expect(quoted.availability.reason).toBe(unquoted.availability.reason)
})

test('#1761 a failed mint quote withholds the budget spend estimate', () => {
	const blocked = { ...market, requiresMintQuote: true, mintQuoteError: 'Mint quote unavailable. Refresh and try again.' }
	expect(estimateBudgetSpend(blocked, eth)).toBeUndefined()
})

test('a buy beyond the wallet says so instead of the failed mint quote it caused', () => {
	const failedQuote = { ...market, requiresMintQuote: true, mintQuoteError: 'Mint quote unavailable. Refresh and try again. Reason: Multicall3: call failed.' }
	expect(tradeTicketModel({ ...ready, market: failedQuote, amount: '99999999999999999' }).availability.reason).toBe(availabilityCopy.insufficientEthReason)
})

test('public quote gating preserves input shortcuts while withholding the output estimate', () => {
	const pending = tradeTicketModel({ ...ready, market: { ...market, requiresMintQuote: true, mintQuoteError: 'Checking mint quote…' }, amount: '0.01' })
	expect(pending.estimate).toBeUndefined()
	expect(pending.shortcuts.map(shortcut => shortcut.label)).toEqual(['25%', '50%', 'Max'])
})

test.each([0, 2, 6, 18])('#1838 a one-raw-unit entry keeps fractional swap input at %s collateral decimals', decimals => {
	const collateral = { token: market.pool, symbol: 'UNIT', decimals, native: false }
	const small = liveMarketFixture({ collateral, yesReserve: 3_003n, noReserve: 1_001n })
	const amount = decimals === 0 ? '1' : `0.${'0'.repeat(decimals - 1)}1`
	const quote = ticketModelFor(small, 'entry', amount).estimate
	expect(quote?.kind).toBe('entry')
	if (quote?.kind !== 'entry') throw new Error('Missing executable small entry')
	expect(quote.quote.totalLongShares).toBe(3n)
	expect(quote.quote.feeNumerator).toBe(30n)
	expect(quote.quote.feeDenominator).toBe(10_000n)
	expect(ticketModelFor({ ...small, noReserve: 3_003n }, 'entry', amount).estimate).toBeUndefined()
})
