import { collateralUnit } from '../src/collateral.ts'
import { operationRecords, type JsonRecord } from './api-validation.ts'
import { exactUnit, utcDateTime } from './format.ts'
import type { createOperationsComponents } from './operations-components.ts'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'

type Components = ReturnType<typeof createOperationsComponents>

/** Exact nominal input-share fees; window totals keep YES and NO separate. */
export const nominalFeeSummary = (summary: JsonRecord, window: '24h' | '7d', decimals: number): string => `${exactUnit(String(summary[`yes_fee_numerator_${window}`] ?? '0'), decimals + 4, 'YES')} / ${exactUnit(String(summary[`no_fee_numerator_${window}`] ?? '0'), decimals + 4, 'NO')} nominal fees`

const ACTIVITY_LABELS: Readonly<Record<string, string>> = {
	enter: 'Enter',
	exit: 'Exit',
	swap: 'Swap for',
	'add-liquidity': 'Add liquidity',
	'remove-liquidity': 'Remove liquidity',
	'mint-complete-sets': 'Mint complete sets',
	'redeem-complete-sets': 'Redeem complete sets',
	settlement: 'Settlement redemption',
}

const text = (value: unknown): string | undefined => (typeof value === 'string' ? value : undefined)

/** @internal Exported for presentation unit tests. */
export const tradingActivityTitle = (item: JsonRecord): string => {
	const kind = String(item['kind'] ?? '')
	const label = ACTIVITY_LABELS[kind] ?? 'Trading action'
	const side = text(item['side'])
	return side === undefined ? label : `${label} ${side}`
}

const shareUnit = (item: JsonRecord): string => {
	const kind = String(item['kind'] ?? '')
	const side = text(item['side'])
	if (kind === 'add-liquidity' || kind === 'remove-liquidity') return 'LP tokens'
	if (kind === 'settlement') return 'winning shares'
	if (side !== undefined) return `${side} shares`
	return 'complete sets'
}

/** @internal Exported for presentation unit tests. */
export const tradingActivitySummary = (item: JsonRecord, nativeSymbol: string): string => {
	const collateral = item['native_collateral'] === true ? { decimals: 18, symbol: nativeSymbol } : collateralUnit(item)
	const parts = [exactUnit(text(item['shares']) ?? '0', shareUnit(item) === 'LP tokens' ? 18 : collateral.decimals, shareUnit(item))]
	const ethIn = text(item['eth_in_atto_eth'])
	const ethOut = text(item['eth_out_atto_eth'])
	if (ethIn !== undefined && ethIn !== '0') parts.push(`${exactUnit(ethIn, collateral.decimals, collateral.symbol)} paid`)
	else if (ethOut !== undefined && ethOut !== '0') parts.push(`${exactUnit(ethOut, collateral.decimals, collateral.symbol)} received`)
	else parts.push(`No ${collateral.symbol} moved`)
	const seconds = text(item['timestamp_seconds'])
	if (seconds !== undefined) parts.push(utcDateTime(Number(seconds) * 1000))
	return parts.join(' · ')
}

export const tradingVolumeRows = (summary: JsonRecord, { operationRow, operationCounted, nativeSymbol: _nativeSymbol }: { readonly operationRow: Components['operationRow']; readonly operationCounted: (value: unknown, singular: string, plural?: string) => string; readonly nativeSymbol: string }) => {
	const asset = collateralUnit(summary)
	return [
		operationRow('24-hour volume', `${exactUnit(text(summary['eth_volume_24h_atto_eth']) ?? '0', asset.decimals, asset.symbol)} · ${operationCounted(summary['eth_trade_count_24h'], 'enter or exit', 'enters and exits')}`, undefined, undefined),
		operationRow('Seven-day volume', exactUnit(text(summary['eth_volume_7d_atto_eth']) ?? '0', asset.decimals, asset.symbol), undefined, undefined),
		operationRow('All-time volume', `${exactUnit(text(summary['eth_volume_atto_eth']) ?? '0', asset.decimals, asset.symbol)} · ${operationCounted(summary['eth_trade_count'], 'enter or exit', 'enters and exits')}`, undefined, undefined),
	]
}

export const tradingActivityPanel = (
	activity: unknown,
	{ operationRow, operationsPanel, operationsHref, nativeSymbol }: { readonly operationRow: Components['operationRow']; readonly operationsPanel: Components['operationsPanel']; readonly operationsHref: (pathname: string) => string; readonly nativeSymbol: string },
) => {
	const page = isPlainRecord(activity) ? activity : {}
	const items = operationRecords(page['items'])
	return operationsPanel(
		'Recent market activity',
		items.map(item => operationRow(tradingActivityTitle(item), tradingActivitySummary(item, nativeSymbol), String(item['account'] ?? ''), item['block_number'], operationsHref(`/tx/${String(item['tx_hash'] ?? '')}`))),
		'No trading activity is indexed for this market.',
		{ label: `Indexed trades, liquidity, and redemptions${page['hasMore'] === true ? ` · latest ${items.length} shown` : ''}` },
	)
}

const signedEth = (value: unknown, asset: ReturnType<typeof collateralUnit>): string => {
	const amount = text(value)
	if (amount === undefined) return 'unavailable'
	return `${amount.startsWith('-') || amount === '0' ? '' : '+'}${exactUnit(amount, asset.decimals, asset.symbol)}`
}

/** @internal Exported for presentation unit tests. */
export const tradingPnlSummary = (item: JsonRecord, _nativeSymbol: string): string => {
	const asset = collateralUnit(item)
	const valuation = isPlainRecord(item['valuation']) ? item['valuation'] : {}
	let valueLabel = 'exit value'
	if (valuation['method'] === 'winning-share-settlement') valueLabel = 'settlement value'
	else if (valuation['method'] === 'complete-set-redemption') valueLabel = 'complete-set redemption value'
	const exitValue = `${exactUnit(text(item['holdings_value_atto_eth']) ?? '0', asset.decimals, asset.symbol)} ${valueLabel}${valuation['partial'] === true ? ' (partial, some shares unvalued)' : ''}`
	const reason = String(valuation['reason'] ?? 'no valuation')
	const holdings = valuation['status'] === 'available' ? exitValue : `holdings value unavailable (${reason.charAt(0).toLowerCase()}${reason.slice(1)})`
	const unknownBasis = item['cost_basis_status'] === 'unknown'
	const paidIn = exactUnit(text(item[unknownBasis ? 'known_cost_atto_eth' : 'cost_basis_atto_eth']) ?? '0', asset.decimals, asset.symbol)
	const profit = unknownBasis ? ['Profit unavailable'] : [`realized ${signedEth(item['realized_pnl_atto_eth'], asset)}`, `unrealized ${signedEth(item['unrealized_pnl_atto_eth'], asset)}`, `net ${signedEth(item['net_pnl_atto_eth'], asset)}`]
	return [unknownBasis ? `Unknown cost basis (${paidIn} indexed payments)` : `${paidIn} paid in`, `${exactUnit(text(item['proceeds_atto_eth']) ?? '0', asset.decimals, asset.symbol)} received`, holdings, ...profit].join(' · ')
}

export const lpBalanceSummary = (balance: unknown, observedDelta: unknown, unit: string): string => {
	const amount = text(balance)
	if (amount !== undefined) return exactUnit(amount, 18, unit)
	const delta = text(observedDelta)
	return delta === undefined ? 'LP balance unavailable' : `LP balance unavailable · ${exactUnit(delta, 18, unit)} observed change`
}

/** One share-token position: outcome shares in the collateral token's precision, raw units when its metadata is unsampled. */
export const sharePositionSummary = (position: JsonRecord): string => {
	const asset = collateralUnit(position)
	const shares = (key: string, unit: string) => exactUnit(text(position[key]) ?? '0', asset.decimals, unit)
	return `${shares('invalid_atto_shares', 'INVALID')} · ${shares('yes_atto_shares', 'YES')} · ${shares('no_atto_shares', 'NO')} · ${shares('complete_sets_atto_shares', 'complete sets')}${position['migration_locked'] === true ? ' · Migrated source shares locked' : ''}${position['recovery_locked'] === true ? ' · Recovery-spent source shares locked' : ''}`
}

/** @internal Exported for presentation unit tests. */
export const tradingPnlHoldings = (item: JsonRecord): string => {
	const asset = collateralUnit(item)
	const lpPositions = operationRecords(item['lp_token_positions'])
	const lpSummary = lpPositions.length > 1 ? `LP tokens across ${lpPositions.length} pairs` : lpBalanceSummary(item['lp_tokens'], item['observed_lp_delta'], 'LP tokens')
	const holdings = `${exactUnit(text(item['invalid_atto_shares']) ?? '0', asset.decimals, 'INVALID')} · ${exactUnit(text(item['yes_atto_shares']) ?? '0', asset.decimals, 'YES')} · ${exactUnit(text(item['no_atto_shares']) ?? '0', asset.decimals, 'NO')} · ${lpSummary}`
	return item['open'] === true ? `Open · ${holdings}` : 'Closed position'
}

export const tradingPnlPanel = (
	pnl: unknown,
	{
		operationRow,
		operationsPanel,
		operationsHref,
		element,
		nativeSymbol,
	}: {
		readonly operationRow: Components['operationRow']
		readonly operationsPanel: Components['operationsPanel']
		readonly operationsHref: (pathname: string) => string
		readonly element: <K extends keyof HTMLElementTagNameMap>(tag: K, className?: string, text?: string) => HTMLElementTagNameMap[K]
		readonly nativeSymbol: string
	},
) => {
	const record = isPlainRecord(pnl) ? pnl : {}
	const panel = operationsPanel(
		'Trading profit and loss',
		operationRecords(record['items']).map(item => {
			const row = operationRow(String(item['question_title'] ?? 'Augur AMM market'), tradingPnlSummary(item, nativeSymbol), String(item['market_address'] ?? ''), undefined, operationsHref(`/operations/trading/${encodeURIComponent(String(item['market_address'] ?? ''))}`))
			const copy = row.querySelector('div')
			copy?.insertBefore(element('span', '', tradingPnlHoldings(item)), copy.querySelector('code'))
			return row
		}),
		'No trading positions or collateral flows are indexed for this address.',
		{ label: `Indexed collateral flows${record['truncated'] === true ? ' · first 250 markets shown' : ''}` },
	)
	if (typeof record['basis'] === 'string') {
		const method = element('details', 'operations-raw-evidence')
		method.append(element('summary', '', 'How profit and loss is calculated'), element('p', 'data-note', record['basis']))
		panel.append(method)
	}
	return panel
}
