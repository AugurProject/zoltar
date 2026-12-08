import { collateralUnit, type CollateralUnit } from '../src/collateral.ts'
import { annualFeeText } from './pool-metrics.ts'
import { collateralPriceDecimals, exactNumber, exactUnit, percentFromBps, utcDateTime } from './format.ts'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { priceReportRejectionReason } from '@zoltar/statoblast-shared/statoblast/priceReportRejection'

const outcomes = ['INVALID', 'YES', 'NO', 'None']
const capitalPriceKeys: ReadonlySet<string> = new Set(['canonicalPrice', 'candidatePrice', 'acceptedPrice', 'conservativePrice', 'liquidationPrice', 'ownerConservativePrice', 'maxHealthyPrice'])
const MAX_UINT256 = 2n ** 256n - 1n
const label = (key: string): string => {
	if (key === 'repPerEth1e18') return 'Price'
	const words = key
		.replace(/Bps$/i, '')
		.replace(/Atto(?:Rep|Eth|Shares)|_atto_(?:rep|eth|shares)/gi, '')
		.replace(/([a-z0-9])([A-Z])/g, '$1 $2')
		.replaceAll('_', ' ')
	return `${words.charAt(0).toUpperCase()}${words.slice(1)}`
}

const priceText = (text: string, collateral: CollateralUnit | undefined, showRawUnit = false): string => {
	if (collateral === undefined || (collateral.symbol === 'collateral units' && collateral.decimals === 0)) return `${exactNumber(text)}${showRawUnit ? ' raw price units' : ''}`
	return exactUnit(text, collateralPriceDecimals(collateral.decimals), `REP/${collateral.symbol}`)
}

const valueText = (key: string, value: unknown, nativeSymbol: string, collateral?: CollateralUnit): string => {
	if (value === undefined || value === null) return 'Unavailable'
	if (typeof value === 'boolean') return value ? 'Yes' : 'No'
	if (Array.isArray(value)) return value.map(item => valueText(key, item, nativeSymbol, collateral)).join(', ')
	if (isPlainRecord(value))
		return semanticFields(value, nativeSymbol, collateral)
			.map(([name, text]) => `${name}: ${text}`)
			.join(' · ')
	const text = String(value)
	if (/^(questionResolution|finalQuestionResolution)$/.test(key)) return outcomes[Number(text)] ?? `Unknown outcome (${text})`
	if (/^-?\d+$/.test(text)) {
		if (/^(activationTime|endTimestamp|nonDecisionTimestamp|observationTimestamp|priceValidUntil|lastSettlementTimestamp|closesAt)$/.test(key) && BigInt(text) >= 0n && BigInt(text) <= 8_640_000_000_000n) return utcDateTime(Number(text) * 1000)
		// The ledger reports zero until an adverse price observation starts a position's take-over clock.
		if (key === 'liquidationStartedAt') return text === '0' ? 'Not started' : utcDateTime(Number(text) * 1000)
		// Capital-ledger prices are attoREP per atomic unit of collateral scaled by 1e18; a position without commitment has no price limit.
		if (capitalPriceKeys.has(key)) {
			if (BigInt(text) === MAX_UINT256) return 'No limit'
			return priceText(text, collateral, key === 'candidatePrice' || key === 'canonicalPrice')
		}
		if (key === 'repPerEth1e18' || key === 'lastPrice') return priceText(text, collateral)
		const unitKey = key.replaceAll('_', '')
		if (unitKey.toLowerCase() === 'rateattoethpersecond') return exactUnit(text, 9, 'claim units/s')
		if (/attoRep/i.test(unitKey)) return exactUnit(text, 18, 'REP')
		if (/attoEthPerGas/i.test(unitKey)) return exactUnit(text, 18, `${nativeSymbol}/gas`)
		if (/attoEth/i.test(unitKey) || key === 'wad') return collateral === undefined ? exactUnit(text, 18, nativeSymbol) : exactUnit(text, collateral.decimals, collateral.symbol)
		if (/shares/i.test(unitKey)) return exactUnit(text, /^lp/i.test(unitKey) ? 18 : (collateral?.decimals ?? 18), 'shares')
		if (/^feeIndex$/i.test(unitKey)) return exactUnit(text, 18, 'ratio')
		if (/bps$/i.test(unitKey)) return percentFromBps(text)
		return exactNumber(text)
	}
	return text
}

/**
 * Labels and formats decoded fields. attoETH amounts are in the record's `collateral` token when it names one, otherwise in
 * the inherited `collateral` (nested records and collateral-denominated entities such as auctions), otherwise in the
 * chain's native currency, `nativeSymbol`.
 */
export const semanticFields = (data: Readonly<Record<string, unknown>>, nativeSymbol: string, inheritedCollateral?: CollateralUnit): ReadonlyArray<readonly [string, string]> => {
	const collateral = data['collateral'] === undefined ? inheritedCollateral : collateralUnit(data)
	return Object.entries(data).flatMap(([key, value]) => {
		if (/^annualfeebps$/i.test(key.replaceAll('_', ''))) return [['Annual open-interest fee', annualFeeText(value)] as const]
		if (key === 'outcomeBalancesAttoRep' && Array.isArray(value)) return value.map((balance, index): readonly [string, string] => [`${outcomes[index] ?? index} balance`, valueText('amountAttoRep', balance, nativeSymbol)])
		return [[label(key), valueText(key, value, nativeSymbol, collateral)] as const]
	})
}

export const semanticSummary = (record: Readonly<Record<string, unknown>>, nativeSymbol: string, collateral?: CollateralUnit): string => {
	const accounting =
		record['settlement_collateral_atto_eth'] === undefined
			? undefined
			: {
					settlement_collateral_atto_eth: record['settlement_collateral_atto_eth'],
					share_token_supply_atto_shares: record['share_token_supply_atto_shares'], // The stored column keeps its original name; display it under the security pool clock name.
					last_settlement_security_pool_time: record['last_settlement_portfolio_time'],
				}
	const data = record['event_data'] ?? record['summary_data'] ?? record['arguments'] ?? record['read_result'] ?? accounting
	const eventName = record['event_name'] ?? record['semantic_event_kind']
	const priceReported = eventName === 'PriceReported'
	const priceFeed = record['entity_type'] === 'price-coordinator' || record['entity_type'] === 'price-feed'
	const priceKey = priceReported ? 'canonicalPrice' : 'repPerEth1e18'
	const priceRejected = eventName === 'PriceReportRejected'
	const displayData =
		(priceReported || priceFeed || priceRejected) && isPlainRecord(data)
			? Object.fromEntries(
					Object.entries(data).map(([key, value]) => {
						// The feed emits its rejection reason as an enum value.
						if (priceRejected && key === 'reason') return [key, priceReportRejectionReason(String(value))]
						return [key === 'price' ? priceKey : key, value]
					}),
				)
			: data
	return isPlainRecord(displayData)
		? semanticFields(displayData, nativeSymbol, collateral)
				.map(([name, value]) => `${name}: ${value}`)
				.join(' · ') || 'No payload fields'
		: 'Payload unavailable'
}

export const priceDecisionSummary = (record: Readonly<Record<string, unknown>>, nativeSymbol: string, collateral?: CollateralUnit): string | undefined => {
	const name = record['event_name']
	if ((name !== 'PriceCandidateAccepted' && name !== 'PriceReported') || !isPlainRecord(record['arguments'])) return undefined
	return semanticSummary(record, nativeSymbol, collateral)
}

/** Timeline entities whose attoETH-named amounts are in an auction's or security pool's collateral token, never the chain's native currency. */
const collateralDenominatedEntityTypes: ReadonlySet<string> = new Set(['price-coordinator', 'price-feed', 'pool', 'security-pool-settlement', 'auction', 'vault', 'capital-position', 'security-pool', 'security-pool-services', 'settlement-book'])

/** A timeline entry's payload; collateral amounts use the entry's sampled `collateral` token, or raw collateral units without one. */
export const timelineTransitionSummary = (record: Readonly<Record<string, unknown>>, nativeSymbol: string): string => semanticSummary(record, nativeSymbol, collateralDenominatedEntityTypes.has(String(record['entity_type'])) ? collateralUnit(record) : undefined)

export const timelineEntityPath = (record: Readonly<Record<string, unknown>>): string | undefined => {
	const identity = String(record['entity_identity'] ?? '')
	if (record['canonical'] === false || identity === '') return undefined
	const segment = encodeURIComponent(identity)
	switch (record['entity_type']) {
		case 'pool':
			return `/operations/risk/pool/${segment}`
		case 'auction':
			return `/operations/auction/${segment}`
		case 'escalation':
			return `/operations/escalation/${segment}`
		case 'fork':
			return `/operations/fork/${segment}`
		case 'amm':
			return `/operations/trading/${segment}`
		case 'open-oracle-report':
			return `/operations/report/${identity.split(':').map(encodeURIComponent).join('/')}`
		case 'question':
			return `/question/${segment}`
		default:
			return /^0x[\da-f]{40}$/i.test(identity) ? `/address/${segment}` : undefined
	}
}
