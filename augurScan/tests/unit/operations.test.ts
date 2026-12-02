import { expect, test } from 'bun:test'
import { auctionDemandCurve, auctionLifecycle, candlestickBuckets, fixedWindowTwap, reportLifecycle, reportRoundChanges, swapAnalytics } from '../../src/operations.ts'

test('derives OpenOracle boundaries with the report clock selected by flags', () => {
	expect(
		reportLifecycle({
			eventName: 'ReportSubmitted',
			flags: '1',
			reportTimestamp: '100',
			disputeDelay: '10',
			settlementTime: '30',
			indexedBlock: '5',
			indexedTimestamp: '109',
		}),
	).toMatchObject({ state: 'Waiting for dispute window', clock: 'timestamp', nextTransition: '110' })
	expect(
		reportLifecycle({
			eventName: 'ReportDisputed',
			flags: '0',
			reportTimestamp: '100',
			disputeDelay: '10',
			settlementTime: '30',
			indexedBlock: '110',
			indexedTimestamp: '1',
		}),
	).toMatchObject({ state: 'Dispute window open', clock: 'block', nextTransition: '130' })
	expect(
		reportLifecycle({
			eventName: 'ReportSubmitted',
			flags: '0',
			reportTimestamp: '100',
			disputeDelay: '10',
			settlementTime: '30',
			indexedBlock: '130',
			indexedTimestamp: '1',
		}),
	).toMatchObject({ state: 'Ready to settle', settlementBoundary: '130' })
})

test('keeps settlement and unavailable evidence explicit', () => {
	expect(reportLifecycle({ eventName: 'ReportSettled', indexedBlock: '1', indexedTimestamp: '1' })).toEqual({ state: 'Settled' })
	expect(reportLifecycle({ eventName: 'ReportSettled', flags: '1', indexedBlock: '1', indexedTimestamp: '1' })).toEqual({ state: 'Settled', clock: 'timestamp' })
	expect(reportLifecycle({ eventName: 'ReportSettled', flags: '0', indexedBlock: '1', indexedTimestamp: '1' })).toEqual({ state: 'Settled', clock: 'block' })
	expect(reportLifecycle({ eventName: 'ReportSubmitted', indexedBlock: '1', indexedTimestamp: '1' }).state).toBe('Awaiting indexed evidence')
})

test('describes report round changes against the next older evidence row', () => {
	const rows = reportRoundChanges([
		{ event_name: 'ReportSettled', block_number: '13', report_data: { price: '5' } },
		{
			event_name: 'ReportDisputed',
			round_number: '2',
			block_number: '12',
			report_data: { currentAmount1: '11', currentAmount2: '20', nested: { reporter: '0x2' }, removedLater: true },
		},
		{
			event_name: 'ReportSubmitted',
			round_number: '1',
			block_number: '10',
			report_data: { currentAmount1: '10', currentAmount2: '20', nested: { reporter: '0x1' }, oldField: 'old' },
		},
	])
	expect(rows).toHaveLength(2)
	expect(rows[0]?.['comparison']).toEqual({
		state: 'compared',
		previousRoundNumber: '1',
		previousBlockNumber: '10',
		changes: [
			{ field: 'currentAmount1', kind: 'changed', before: '10', after: '11' },
			{ field: 'nested.reporter', kind: 'changed', before: '0x1', after: '0x2' },
			{ field: 'oldField', kind: 'removed', before: 'old' },
			{ field: 'removedLater', kind: 'added', after: true },
		],
	})
	expect(rows[1]?.['comparison']).toMatchObject({
		state: 'initial',
		changes: expect.arrayContaining([
			{ field: 'currentAmount1', kind: 'added', after: '10' },
			{ field: 'nested.reporter', kind: 'added', after: '0x1' },
		]),
	})
})

test('derives auction lifecycle at exact boundaries', () => {
	expect(auctionLifecycle({ started: true, finalized: false, closesAt: '20', indexedTimestamp: '20' })).toBe('Awaiting finalization')
	expect(auctionLifecycle({ started: true, finalized: false, closesAt: '20', indexedTimestamp: '19' })).toBe('Open')
	expect(auctionLifecycle({ started: true, finalized: true, indexedTimestamp: '20' })).toBe('Finalized')
})

test('an auction with incomplete start evidence has an unavailable bidding window', () => {
	expect(auctionLifecycle({ started: false, finalized: false, indexedTimestamp: '20' })).toBe('Awaiting indexed evidence')
})

test('an auction finalized without opening is finalized', () => {
	expect(auctionLifecycle({ started: false, finalized: true, indexedTimestamp: '20' })).toBe('Finalized')
})

test('reconstructs pre-swap reserves and exact price impact from Swap evidence', () => {
	expect(
		swapAnalytics({
			yesForNo: true,
			amountIn: '100',
			amountOut: '90',
			feeBps: '100',
			resultingYesReserve: '1100',
			resultingNoReserve: '910',
		}),
	).toMatchObject({
		direction: 'YES to NO',
		reserveInBefore: '1000',
		reserveOutBefore: '1000',
		spotPriceBefore: { numerator: '1000', denominator: '1000' },
		executionPrice: { numerator: '90', denominator: '100' },
		priceImpact: { state: 'Available', numerator: '1', denominator: '11', bps: '909' },
	})
})

test('computes fixed-window TWAP with explicit coverage', () => {
	const observations = [
		{ timestamp: '10', numerator: '1', denominator: '2' },
		{ timestamp: '20', numerator: '3', denominator: '2' },
	]
	expect(fixedWindowTwap(observations, '10', '30')).toEqual({
		state: 'Available',
		numerator: '1',
		denominator: '1',
		coverageSeconds: '20',
		windowSeconds: '20',
	})
	expect(fixedWindowTwap(observations.slice(1), '10', '30')).toMatchObject({ state: 'Partial coverage', coverageSeconds: '10' })
})

test('orders auction demand by fill priority and builds exact candles', () => {
	// The auction fills the lowest REP-per-lot limit first, so the curve ascends by that limit.
	expect(
		auctionDemandCurve(
			[
				{ minimumAttoRepPerLot: '200', lots: '10' },
				{ minimumAttoRepPerLot: '100', lots: '3' },
				{ minimumAttoRepPerLot: '200', lots: '5' },
			],
			'7',
		),
	).toEqual([
		{ minimumAttoRepPerLot: '100', lots: '3', cumulativeLots: '3', amountAttoEth: '21', cumulativeDemandAttoEth: '21' },
		{ minimumAttoRepPerLot: '200', lots: '15', cumulativeLots: '18', amountAttoEth: '105', cumulativeDemandAttoEth: '126' },
	])
	// Without an indexed RepairAuctionStarted lot size only lot counts are known.
	expect(auctionDemandCurve([{ minimumAttoRepPerLot: '100', lots: '3' }], undefined)).toEqual([{ minimumAttoRepPerLot: '100', lots: '3', cumulativeLots: '3' }])
	expect(() => auctionDemandCurve([{ minimumAttoRepPerLot: 'null', lots: '3' }], '7')).toThrow('minimumAttoRepPerLot must be a non-negative integer')
	expect(
		candlestickBuckets(
			[
				{ timestamp: '10', numerator: '1', denominator: '2' },
				{ timestamp: '20', numerator: '3', denominator: '2' },
				{ timestamp: '30', numerator: '1', denominator: '1' },
			],
			'60',
		),
	).toEqual([
		expect.objectContaining({
			bucketStart: '0',
			open: { numerator: '1', denominator: '2' },
			high: { numerator: '3', denominator: '2' },
			low: { numerator: '1', denominator: '2' },
			close: { numerator: '1', denominator: '1' },
			observations: 3,
		}),
	])
})

test('nominal fees preserve sub-unit precision and the input outcome', () => {
	for (const yesForNo of [true, false]) {
		const analytics = swapAnalytics({ yesForNo, amountIn: '1', amountOut: '2', feeBps: '30', resultingYesReserve: yesForNo ? '1002' : '3001', resultingNoReserve: yesForNo ? '3001' : '1002' })
		expect(analytics.feeNumerator).toBe('30')
		expect(analytics.feeDenominator).toBe('10000')
		expect(analytics.baseAsset).toBe(yesForNo ? 'YES' : 'NO')
	}
})
