import { callTraceRows } from '../../browser/call-trace.ts'
import { expect, test } from 'bun:test'
import { priceDecisionSummary, semanticFields, semanticSummary, timelineEntityPath, timelineTransitionSummary } from '../../browser/semantic-evidence.ts'
import { getAddress, keccak256 } from '../../src/ethereum.ts'
import { projectionsFrom } from '../../src/projections.ts'

test('renders exact lifecycle amounts, counterparties and outcomes without rounding', () => {
	expect(semanticSummary({ event_data: { badDebtAttoEth: String(1000000000000000001n), outcome: '3', receiver: '0x1111111111111111111111111111111111111111' } }, 'ETH')).toContain('1.000000000000000001 ETH')
	expect(semanticSummary({ event_data: { badDebtAttoEth: String(10n ** 18n) } }, 'SepoliaETH')).toBe('Bad Debt: 1 SepoliaETH')
	expect(semanticSummary({ event_data: { outcome: '3' } }, 'ETH')).toContain('Outcome: 3')
	expect(semanticSummary({ event_data: { funded: false } }, 'ETH')).toContain('No')
	expect(semanticFields({ outcomeBalancesAttoRep: ['1000000000000000000', '2', '3'] }, 'ETH').map(field => field[0])).toEqual(['INVALID balance', 'YES balance', 'NO balance'])
})

test('formats auction collateral amounts, including nested clearing, with the collateral token units', () => {
	const usdc = { symbol: 'USDC', decimals: 6 }
	const auction = { collateral: usdc, depositedAttoEth: String(2500000n), clearing: { raisedAttoEth: String(1500000n), soldAttoRep: String(10n ** 18n) } }
	expect(semanticFields(auction, 'ETH')).toEqual([
		['Collateral', 'Symbol: USDC · Decimals: 6'],
		['Deposited', '2.5 USDC'],
		['Clearing', 'Raised: 1.5 USDC · Sold: 1 REP'],
	])
	// Auctions without sampled token metadata stay in explicit raw collateral units instead of native ETH.
	expect(semanticFields({ lotAttoEth: String(2500000n), clearing: { raisedAttoEth: String(7n) } }, 'ETH', { symbol: 'collateral units', decimals: 0 })).toEqual([
		['Lot', '2,500,000 collateral units'],
		['Clearing', 'Raised: 7 collateral units'],
	])
})

test('timeline security pool services amounts use the security pool collateral token, never native ETH', () => {
	const burned = { entity_type: 'security-pool-settlement', summary_data: { universeId: '0', amountAttoEth: '14247' } }
	expect(timelineTransitionSummary({ ...burned, collateral: { symbol: 'USDC', decimals: 6 } }, 'ETH')).toBe('Universe Id: 0 · Amount: 0.014247 USDC')
	expect(timelineTransitionSummary(burned, 'ETH')).toBe('Universe Id: 0 · Amount: 14,247 collateral units')
	for (const entity_type of ['pool', 'security-pool-settlement', 'auction']) {
		expect(timelineTransitionSummary({ entity_type, collateral: { symbol: 'USDC', decimals: 6 }, summary_data: { amountAttoEth: '1000000' } }, 'ETH')).toBe('Amount: 1 USDC')
	}
})

test('timeline targets link only entities that have a detail page', () => {
	// A vault is a capital-ledger owner; it has timeline evidence but no detail page of its own.
	expect(timelineEntityPath({ entity_type: 'vault', entity_identity: 'ledger:owner' })).toBeUndefined()
	expect(timelineEntityPath({ entity_type: 'pool', entity_identity: 'pool' })).toBe('/operations/risk/pool/pool')
	expect(timelineEntityPath({ entity_type: 'auction', entity_identity: 'auction' })).toBe('/operations/auction/auction')
})

test('formats checkpoint units and tagged timestamps', () => {
	expect(semanticFields({ healthFactorBps: '11350' }, 'ETH')).toEqual([['Health Factor', '113.5%']])
	expect(semanticFields({ claimable_fees_atto_eth: '1000000000000000000', endTimestamp: '1750000000' }, 'SepoliaETH')).toEqual([
		['Claimable fees', '1 SepoliaETH'],
		['End Timestamp', '2025-06-15 15:06:40 UTC'],
	])
})

test('reverted ancestors make child ETH movements attempted rather than transferred', () => {
	const rows = callTraceRows({ type: 'CALL', error: 'execution reverted', value: '0x1', calls: [{ value: '0x1' }] }, 'ETH')
	expect(rows).toHaveLength(2)
	expect(rows.every(row => row.includes('value not transferred'))).toBe(true)
	expect(rows[1]).toContain('0.000000000000000001 ETH')
	expect(callTraceRows({ type: 'CALL', calls: [{ value: '0x0' }] }, 'SepoliaETH')).toEqual(['Transaction · CALL · Unknown → Creation · 0 SepoliaETH', 'Internal call (depth 1) · CALL · Unknown → Creation · 0 SepoliaETH'])
})

test('presents annual basis points as a fee and leaves legacy retention values raw', () => {
	expect(semanticFields({ annualFeeBps: '125' }, 'ETH')).toEqual([['Annual open-interest fee', '1.25%']])
	expect(semanticFields({ annual_fee_bps: null }, 'ETH')).toEqual([['Annual open-interest fee', 'Unavailable']])
	expect(semanticFields({ currentRetentionRate: '1000000000000000000' }, 'ETH')).toEqual([['Current Retention Rate', '1,000,000,000,000,000,000']])
})

test('formats pool share supply and feed prices with collateral precision', () => {
	expect(semanticFields({ shareTokenSupplyAttoShares: '1000000', repPerEth1e18: (2n * 10n ** 30n).toString(), lastSettlementTimestamp: '1750000000' }, 'ETH', { symbol: 'USDC', decimals: 6 })).toEqual([
		['Share Token Supply', '1 shares'],
		['Price', '2 REP/USDC'],
		['Last Settlement Timestamp', '2025-06-15 15:06:40 UTC'],
	])
})

test('formats auction windows as dates without treating security pool clock values as timestamps', () => {
	expect(semanticFields({ closesAt: '1750000000', lastSettlementSecurityPoolTime: '1750000000' }, 'ETH')).toEqual([
		['Closes At', '2025-06-15 15:06:40 UTC'],
		['Last Settlement Security Pool Time', '1,750,000,000'],
	])
})

test('timeline feed prices carry their REP per collateral units', () => {
	expect(timelineTransitionSummary({ entity_type: 'price-feed', collateral: { symbol: 'USDC', decimals: 6 }, event_data: { price: (2n * 10n ** 30n).toString() } }, 'ETH')).toBe('Price: 2 REP/USDC')
})

test('formats the entity type emitted by the production price projection', () => {
	const hash = keccak256('price report')
	const projection = projectionsFrom({
		address: getAddress('0x1111111111111111111111111111111111111111'),
		contractKind: 'sharedPoolPriceFeed',
		transactionHash: hash,
		blockHash: hash,
		blockNumber: 1n,
		transactionIndex: 0,
		logIndex: 0,
		topics: [hash],
		data: '0x',
		decoded: { status: 'decoded', name: 'PriceReported', summary: 'Price reported', arguments: { reportId: '7', price: (2n * 10n ** 30n).toString(), lastSettlementTimestamp: '1750000000' } },
	}).find(item => item.type === 'domainEvent')
	if (projection?.type !== 'domainEvent') throw new Error('Missing price report projection')
	expect(timelineTransitionSummary({ entity_type: projection.entityType, semantic_event_kind: projection.semanticEventKind, summary_data: projection.data, collateral: { symbol: 'USDC', decimals: 6 } }, 'ETH')).toContain('Canonical Price: 2 REP/USDC')
})

test.each(['PriceReportRejected', 'PendingReportRecovered'])('%s retains shared-feed price and collateral units', event => {
	expect(timelineTransitionSummary({ entity_type: 'price-feed', semantic_event_kind: event, collateral: { symbol: 'USDC', decimals: 6 }, event_data: { lastPrice: (2n * 10n ** 30n).toString() } }, 'ETH')).toBe('Last Price: 2 REP/USDC')
})

test('names a rejected price report by its rejection reason', () => {
	expect(timelineTransitionSummary({ entity_type: 'price-feed', semantic_event_kind: 'PriceReportRejected', event_data: { reason: 3 } }, 'ETH')).toBe('Reason: Report uneconomic')
})

test('renders raw pool accounting columns without requiring an event payload', () => {
	const record = { block_number: '99', settlement_collateral_atto_eth: '1500000', share_token_supply_atto_shares: '2000000', last_settlement_portfolio_time: '120' }
	const summary = semanticSummary(record, 'ETH', { symbol: 'USDC', decimals: 6 })
	expect(summary).toContain('Settlement collateral: 1.5 USDC')
	expect(summary).toContain('Share token supply: 2 shares')
	expect(summary).toContain('Last settlement security pool time: 120')
	expect(summary).not.toContain('99')
})

test('delegate calls distinguish inherited value from a transfer', () => {
	const rows = callTraceRows({ type: 'CALL', value: '0xde0b6b3a7640000', calls: [{ type: 'DELEGATECALL', value: '0xde0b6b3a7640000', calls: [{ type: 'CALL', value: '0x1' }] }] }, 'ETH')
	expect(rows[1]).toContain('inherited value 1 ETH')
	expect(rows[2]).toEndWith('0.000000000000000001 ETH')
})

test('shared price feed exposure and price use the pool collateral', () => {
	const event = { entity_type: 'price-feed', event_data: { aggregateExposureAttoEth: '1000000', price: (2n * 10n ** 30n).toString() } }
	expect(timelineTransitionSummary({ ...event, collateral: { symbol: 'USDC', decimals: 6 } }, 'ETH')).toBe('Aggregate Exposure: 1 USDC · Price: 2 REP/USDC')
	expect(timelineTransitionSummary({ ...event, event_data: { aggregateExposureAttoEth: '1000000' } }, 'ETH')).toBe('Aggregate Exposure: 1,000,000 collateral units')
	expect(timelineTransitionSummary({ ...event, event_data: { price: '200', pendingReportMaxSettlementBaseFeeAttoEthPerGas: '1000000000' } }, 'ETH')).toBe('Price: 200 · Pending Report Max Settlement Base Fee Per Gas: 0.000000001 ETH/gas')
})

test('formats raw price exactly when collateral has 36 or more decimals', () => {
	for (const [decimals, price] of [
		[36, '1 REP/TKN'],
		[38, '100 REP/TKN'],
	] as const) {
		expect(semanticFields({ acceptedPrice: '1', repPerEth1e18: '1' }, 'ETH', { symbol: 'TKN', decimals })).toEqual([
			['Accepted Price', price],
			['Price', price],
		])
	}
})

test('accepted report evidence labels the feed price as canonical', () => {
	const report = { entity_type: 'price-feed', semantic_event_kind: 'PriceReported', summary_data: { reportId: '2', price: (2n * 10n ** 30n).toString() } }
	expect(timelineTransitionSummary({ ...report, collateral: { symbol: 'USDC', decimals: 6 } }, 'ETH')).toBe('Report Id: 2 · Canonical Price: 2 REP/USDC')
	expect(priceDecisionSummary({ event_name: 'PriceReported', arguments: { reportId: '2', price: '200' } }, 'ETH')).toBe('Report Id: 2 · Canonical Price: 200 raw price units')
	expect(priceDecisionSummary({ event_name: 'PriceReported', summary: 'Legacy undecoded price evidence' }, 'ETH')).toBeUndefined()
})

test('accepted candidate evidence identifies its own price and the unchanged canonical price', () => {
	const report = {
		entity_type: 'price-feed',
		semantic_event_kind: 'PriceCandidateAccepted',
		summary_data: { reportId: '8', candidatePrice: (3n * 10n ** 30n).toString(), canonicalPrice: (2n * 10n ** 30n).toString(), observationTimestamp: '1767225660', canonicalUpdated: false },
	}
	const collateral = { symbol: 'USDC', decimals: 6 }
	expect(timelineTransitionSummary({ ...report, collateral }, 'ETH')).toBe('Report Id: 8 · Candidate Price: 3 REP/USDC · Canonical Price: 2 REP/USDC · Observation Timestamp: 2026-01-01 00:01:00 UTC · Canonical Updated: No')
})
