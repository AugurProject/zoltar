import type { CollateralUnit } from '../src/collateral.ts'
import { semanticSummary } from './semantic-evidence.ts'
import type { OperationsCatalogSection, OperationsDetailRoute, OperationsRenderContext } from './browser-types.ts'
import { capitalEventPresentation, liquidationSummary, liquidationTitle } from './capital-presentation.ts'
import { operationsDetailRecordKey } from './operations-presentation.ts'
import { operationRecords, type JsonRecord } from './api-validation.ts'
import { exactUnit } from './format.ts'
import { nativeSymbolFor } from './network-freshness.ts'
import { shortIdentifier } from './identifier-format.ts'
import { canonicalOperationsPath, parseOperationsDetailRoute } from './routes.ts'
import { renderOperationsRiskSnapshotFilter, renderOperationsTimelineFilters, retainedFilterForm, type createOperationsComponents } from './operations-components.ts'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'

interface OperationsRouteViewDeps {
	lookup: (selector: string) => HTMLElement
	getPageUrl: () => URL
	selectedChainId: () => string
	requiredChainId: () => string
	isDemo: boolean
	element: <K extends keyof HTMLElementTagNameMap>(tag: K, className?: string, text?: string) => HTMLElementTagNameMap[K]
	number: (value: string | number | bigint | null | undefined) => string
	counted: (value: string | number | bigint | null | undefined, singular: string, plural?: string) => string
	operationRow: ReturnType<typeof createOperationsComponents>['operationRow']
	navigate: (destination: URL) => void
}

export const createOperationsRouteView = (deps: OperationsRouteViewDeps) => {
	const { selectedChainId, requiredChainId, isDemo, element, number, counted, operationRow } = deps
	const $ = deps.lookup
	const pageUrl = deps.getPageUrl
	const operationsCatalogSection = (): OperationsCatalogSection | undefined => {
		const section = location.pathname.split('/')[2]
		return section === 'reports' || section === 'escalations' || section === 'auctions' || section === 'forks' || section === 'trading' || section === 'timeline' || section === 'integrity' || section === 'risk' ? section : undefined
	}

	const captureOperationsRenderContext = (): OperationsRenderContext => {
		const content = $('#operations-content')
		const active = document.activeElement
		return {
			...(active instanceof HTMLAnchorElement && content.contains(active) ? { focusHref: active.href } : {}),
			focusLoadMore: active instanceof HTMLElement && (active.classList.contains('operations-catalog-more') || active.classList.contains('operations-detail-more') || active.classList.contains('operations-pagination-complete')),
			...(active instanceof HTMLElement && (active.dataset['detailCollection'] === 'decisions' || active.dataset['detailCollection'] === 'evidence') ? { focusDetailCollection: active.dataset['detailCollection'] } : {}),
			...(active instanceof HTMLElement && active.dataset['riskKind'] === 'pool' ? { focusRiskKind: active.dataset['riskKind'] } : {}),
			focusHistoryMore: active instanceof HTMLElement && (active.classList.contains('operations-history-more') || active.classList.contains('operations-history-complete')),
			...(active instanceof HTMLElement && content.contains(active) ? { focusViewportTop: active.getBoundingClientRect().top } : {}),
			scrollY: window.scrollY,
		}
	}

	const restoreOperationsRenderContext = (snapshot: OperationsRenderContext) => {
		const content = $('#operations-content')
		const continuation = snapshot.focusDetailCollection === undefined ? content.querySelector<HTMLButtonElement>('.operations-catalog-more, .operations-detail-more') : content.querySelector<HTMLButtonElement>(`[data-detail-collection="${snapshot.focusDetailCollection}"]`)
		const completion = content.querySelector<HTMLElement>('.operations-pagination-complete')
		const historyContinuation = content.querySelector<HTMLButtonElement>('.operations-history-more')
		const historyCompletion = content.querySelector<HTMLElement>('.operations-history-complete')
		// Rows on an inactive detail tab are hidden and cannot take focus.
		const catalogRows = [...content.querySelectorAll<HTMLAnchorElement>('a.operations-row')].filter(row => row.closest('[hidden]') === null)
		const riskTarget = snapshot.focusRiskKind === undefined ? undefined : content.querySelector<HTMLElement>(`[data-risk-kind="${snapshot.focusRiskKind}"]`)
		const focusTarget = () => {
			if (snapshot.focusHref !== undefined) return catalogRows.find(candidate => candidate.href === snapshot.focusHref)
			if (snapshot.focusHistoryMore) return historyContinuation ?? historyCompletion
			return snapshot.focusLoadMore ? (continuation ?? completion ?? catalogRows.at(-1)) : undefined
		}
		const target = riskTarget ?? focusTarget()
		window.scrollTo({ top: snapshot.scrollY, behavior: 'auto' })
		if (target === undefined || target === null) return
		target.focus({ preventScroll: true })
		if (snapshot.focusViewportTop !== undefined) {
			window.scrollBy({ top: target.getBoundingClientRect().top - snapshot.focusViewportTop, behavior: 'auto' })
			target.scrollIntoView({ block: 'nearest', inline: 'nearest' })
		}
	}

	const operationNumber = (value: unknown): string => (typeof value === 'string' || typeof value === 'number' || typeof value === 'bigint' ? number(value) : number(undefined))

	const operationCounted = (value: unknown, singular: string, plural?: string): string => (typeof value === 'string' || typeof value === 'number' || typeof value === 'bigint' ? counted(value, singular, plural) : counted(undefined, singular, plural))

	const operationRatio = (numerator: unknown, denominator: unknown, maximumFraction = 4): string => {
		if (typeof numerator !== 'string' || typeof denominator !== 'string' || !/^\d+$/.test(numerator) || !/^\d+$/.test(denominator) || denominator === '0') return 'Unavailable'
		const scale = 10n ** BigInt(maximumFraction)
		return exactUnit((BigInt(numerator) * scale) / BigInt(denominator), maximumFraction, '')
	}

	const operationsHref = (pathname: string): string => {
		const destination = new URL(pathname, location.origin)
		destination.pathname = canonicalOperationsPath(destination.pathname)
		const chainId = selectedChainId()
		if (chainId !== '') destination.searchParams.set('chainId', chainId)
		if (isDemo) destination.searchParams.set('demo', '1')
		const atBlock = pageUrl().searchParams.get('atBlock')
		if (atBlock !== null && (destination.pathname.startsWith('/operations/risk') || destination.pathname.startsWith('/pool/') || destination.pathname.startsWith('/capital/'))) destination.searchParams.set('atBlock', atBlock)
		return `${destination.pathname}${destination.search}`
	}

	const operationsTimelineFilters = (): HTMLFormElement => renderOperationsTimelineFilters(pageUrl(), requiredChainId(), isDemo, operationsHref, deps.navigate)

	const operationsRiskSnapshotFilter = (): HTMLFormElement => renderOperationsRiskSnapshotFilter(pageUrl(), requiredChainId(), isDemo, operationsHref, deps.navigate)

	const operationsDetailRoute = (): OperationsDetailRoute | undefined => parseOperationsDetailRoute(location.pathname)

	const operationsSectionFilters = (selected: string): HTMLElement[] => {
		const content = $('#operations-content')
		if (selected === 'timeline') return [retainedFilterForm(content, operationsTimelineFilters())]
		return selected === 'risk' ? [retainedFilterForm(content, operationsRiskSnapshotFilter())] : []
	}

	const historyBlockRangeLabel = (oldestBlock: bigint | undefined, newestBlock: bigint | undefined, emptyLabel = 'No block-numbered evidence is loaded') => {
		if (oldestBlock === undefined || newestBlock === undefined) return emptyLabel
		if (oldestBlock === newestBlock) return `Loaded block #${oldestBlock.toLocaleString('en-US')}`
		return `Loaded blocks #${oldestBlock.toLocaleString('en-US')}–#${newestBlock.toLocaleString('en-US')}`
	}

	const operationsDetailRouteKey = (route: OperationsDetailRoute): string => `${route.kind}:${route.identity.join(':').toLowerCase()}`

	// Evidence disclosures are keyed by their canonical occurrence, so a live re-render reopens the same record even after newer rows arrive above it.
	const evidenceDisclosureKey = (prefix: string, value: unknown): string | undefined => (isPlainRecord(value) && typeof value['tx_hash'] === 'string' ? `${prefix}:${operationsDetailRecordKey(value)}` : undefined)

	const rawEvidence = (value: unknown) => {
		const disclosure = document.createElement('details')
		disclosure.className = 'operations-raw-evidence'
		const disclosureKey = evidenceDisclosureKey('raw', value)
		if (disclosureKey !== undefined) disclosure.dataset['detailKey'] = disclosureKey
		disclosure.append(element('summary', '', 'Raw chain evidence'))
		const raw = document.createElement('pre')
		raw.textContent = JSON.stringify(value, null, 2) ?? 'Unavailable'
		disclosure.append(raw)
		return disclosure
	}

	/** `collateral` denominates attoEth amounts for collateral-denominated entities such as auctions. */
	const detailEvidenceRows = (items: readonly JsonRecord[], collateral?: CollateralUnit) =>
		items.map(item => {
			const eventName = String(item['event_name'] ?? item['semantic_event_kind'] ?? 'Protocol evidence')
			const block = item['block_number']
			const row = operationRow(eventName, semanticSummary(item, nativeSymbolFor(requiredChainId()), collateral), String(item['tx_hash'] ?? ''), block)
			row.append(rawEvidence(item))
			return row
		})

	const tradingEvidenceRows = (items: readonly JsonRecord[], collateral?: CollateralUnit) =>
		items.map(item => {
			const eventName = String(item['event_name'] ?? 'AMM event')
			const data = isPlainRecord(item['event_data']) ? item['event_data'] : {}
			const analytics = isPlainRecord(item['analytics']) ? item['analytics'] : {}
			// Outcome shares use the market collateral's precision (raw units when unsampled); LP shares always use 18 decimals.
			const shareDecimals = collateral?.decimals ?? 0
			let summary = semanticSummary(item, nativeSymbolFor(requiredChainId()))
			if (eventName === 'Swap')
				summary = `${String(analytics['direction'] ?? 'Swap')} · ${exactUnit(String(analytics['amountIn'] ?? '0'), shareDecimals, String(analytics['baseAsset'] ?? 'shares'))} in → ${exactUnit(String(analytics['amountOut'] ?? '0'), shareDecimals, String(analytics['quoteAsset'] ?? 'shares'))} out · ${exactUnit(String(analytics['feeNumerator'] ?? '0'), shareDecimals + 4, String(analytics['baseAsset'] ?? 'shares'))} nominal fee${isPlainRecord(analytics['priceImpact']) && analytics['priceImpact']['bps'] !== undefined ? ` · ${exactUnit(String(analytics['priceImpact']['bps']), 2, '%')} impact incl. rounding` : ''}`
			else if (eventName === 'Sync') summary = `${exactUnit(String(data['yesReserve'] ?? '0'), shareDecimals, 'YES')} · ${exactUnit(String(data['noReserve'] ?? '0'), shareDecimals, 'NO')} reserves`
			else if (eventName === 'Transfer') summary = `${exactUnit(String(data['value'] ?? '0'), 18, 'LP shares')} · ${shortIdentifier(String(data['from'] ?? ''))} → ${shortIdentifier(String(data['to'] ?? ''))}`
			else if (eventName === 'Approval') summary = `${exactUnit(String(data['value'] ?? '0'), 18, 'LP shares')} · ${shortIdentifier(String(data['owner'] ?? ''))} approved ${shortIdentifier(String(data['spender'] ?? ''))}`
			else if (eventName.startsWith('Liquidity')) summary = `${exactUnit(String(data['yesAmount'] ?? '0'), shareDecimals, 'YES')} · ${exactUnit(String(data['noAmount'] ?? '0'), shareDecimals, 'NO')} · ${exactUnit(String(data['liquidity'] ?? '0'), 18, 'LP shares')}`
			const row = operationRow(eventName, summary, String(data['provider'] ?? data['sender'] ?? item['tx_hash'] ?? ''), item['block_number'])
			row.append(rawEvidence(item))
			return row
		})

	const reportEvidenceRows = (items: readonly JsonRecord[]) =>
		items.map(item => {
			const data = isPlainRecord(item['report_data']) ? item['report_data'] : {}
			const token1 = String(data['token1'] ?? 'token 1')
			const token2 = String(data['token2'] ?? 'token 2')
			const values = data['currentAmount1'] === undefined && data['currentAmount2'] === undefined ? 'No round amounts' : `${operationNumber(data['currentAmount1'])} ${shortIdentifier(token1)} · ${operationNumber(data['currentAmount2'])} ${shortIdentifier(token2)}`
			const comparison = isPlainRecord(item['comparison']) ? item['comparison'] : {}
			const changes = operationRecords(comparison['changes'])
			const observedRound = item['observed_round_number']
			const roundLabel = typeof observedRound === 'string' ? `observed round ${observedRound}` : `round ${String(item['round_number'] ?? '—')}`
			const row = operationRow(`${String(item['event_name'] ?? 'Report round')} · ${roundLabel}`, `${values} · reporter ${shortIdentifier(String(data['currentReporter'] ?? 'unknown'))}`, String(item['tx_hash'] ?? ''), item['block_number'])
			const changeDetails = document.createElement('details')
			changeDetails.className = 'operations-round-changes'
			const changeDetailsKey = evidenceDisclosureKey('changes', item)
			if (changeDetailsKey !== undefined) changeDetails.dataset['detailKey'] = changeDetailsKey
			const previousObservedRound = comparison['previousObservedRoundNumber']
			const previousRoundLabel = typeof previousObservedRound === 'string' ? `observed round ${previousObservedRound}` : `round ${String(comparison['previousRoundNumber'] ?? '—')}`
			let comparisonLabel = `Changes from ${previousRoundLabel} (${changes.length})`
			if (comparison['state'] === 'initial') comparisonLabel = `Initial values (${changes.length})`
			if (comparison['state'] === 'unavailable') comparisonLabel = 'Previous round unavailable'
			changeDetails.append(element('summary', '', comparisonLabel))
			const changeList = document.createElement('ul')
			for (const change of changes) {
				const before = change['before'] === undefined ? 'not set' : JSON.stringify(change['before'])
				const after = change['after'] === undefined ? 'not set' : JSON.stringify(change['after'])
				changeList.append(element('li', '', `${String(change['field'] ?? 'field')}: ${before ?? 'unavailable'} → ${after ?? 'unavailable'}`))
			}
			if (changes.length === 0 && comparison['state'] !== 'unavailable') changeList.append(element('li', '', 'No report fields changed.'))
			changeDetails.append(changeList)
			row.append(changeDetails)
			row.append(rawEvidence(item))
			return row
		})

	// Take-overs, cures and report operations carry the owners the API resolved; other capital events are shown as decoded.
	const capitalEvidenceRows = (items: readonly JsonRecord[]) =>
		items.map(item => {
			const owned = capitalEventPresentation(item)
			if (owned === undefined && !['CommitmentTakenOver', 'CommitmentCured', 'ReportOperationAttempted'].includes(String(item['event_name']))) return detailEvidenceRows([item])[0] ?? operationRow('Capital event', 'Evidence unavailable', undefined, item['block_number'])
			const row = operationRow(owned?.title ?? liquidationTitle(item), owned?.summary ?? liquidationSummary(item, { universe: false }), String(item['tx_hash'] ?? ''), item['block_number'])
			row.append(rawEvidence(item))
			return row
		})

	const detailEvidenceRowsFor = (kind: OperationsDetailRoute['kind'], items: readonly JsonRecord[], collateral?: CollateralUnit) => {
		if (kind === 'trading') return tradingEvidenceRows(items, collateral)
		if (kind === 'capital') return capitalEvidenceRows(items)
		return kind === 'report' ? reportEvidenceRows(items) : detailEvidenceRows(items, collateral)
	}

	return {
		operationsCatalogSection,
		captureOperationsRenderContext,
		restoreOperationsRenderContext,
		operationNumber,
		operationCounted,
		operationRatio,
		operationsHref,
		operationsTimelineFilters,
		operationsRiskSnapshotFilter,
		operationsDetailRoute,
		operationsSectionFilters,
		historyBlockRangeLabel,
		operationsDetailRouteKey,
		rawEvidence,
		detailEvidenceRows,
		detailEvidenceRowsFor,
	}
}
