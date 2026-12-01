import { expect } from 'bun:test'
import { type DevToolsSession, withBrowserPage } from '../../../tooling/ui/browserSmoke.mts'
import { browserTest, desktopViewport, mobileViewport, origin } from './browser-test.ts'

// Each journey opens its own page: a single long journey shared one test budget, and on a loaded CI
// runner the slowdown across all of its steps added up to a timeout that did not name the slow step.
browserTest(
	'the activity log renders and global search opens a block on its own network',
	async () => {
		await withBrowserPage(`${origin}/?demo=1`, desktopViewport, async session => {
			const { evaluate, waitFor } = session
			await waitFor(`document.querySelector('.log-row .cell-tx') !== null`)
			await waitFor(`(cell => cell.scrollWidth <= cell.clientWidth)(document.querySelector('.log-row .cell-time'))`)
			await waitFor(`document.querySelector('#connection-label')?.textContent.includes('live · #23,184,712')`)
			expect(await evaluate(`document.querySelector('.log-row .activity-summary-text')?.textContent.length > 0`)).toBe(true)
			await evaluate(`document.dispatchEvent(new KeyboardEvent('keydown', { key: '/', bubbles: true }))`)
			await waitFor(`document.activeElement?.id === 'global-search-input'`)
			await evaluate(`document.querySelector('#global-search-input').value = '23184711'; document.querySelector('#global-search-input').dispatchEvent(new Event('input', { bubbles: true }))`)
			await waitFor(`document.querySelector('#global-search-results a') !== null`)
			expect(await evaluate(`document.querySelector('#global-search-results').textContent.includes('Block #23184711')`)).toBe(true)
			await evaluate(`document.querySelector('#global-network-filter').value = '11155111'; document.querySelector('#global-network-apply').click()`)
			await waitFor(`new URL(location.href).searchParams.get('chainId') === '11155111'`)
			await evaluate(`document.querySelector('#global-search-results a').click()`)
			await waitFor(`location.pathname.startsWith('/block/') && document.querySelector('#explorer-content .static-grid') !== null`)
			expect(await evaluate(`new URL(location.href).searchParams.get('chainId')`)).toBe('1')
			expect(await evaluate(`document.querySelector('#global-network-filter').value`)).toBe('1')
			expect(await evaluate(`document.querySelector('#explorer-content h2')?.textContent`)).not.toBe('Evidence unavailable')
			await waitFor(`document.querySelector('#global-search-results').hidden`)
			await evaluate(`history.back()`)
			await waitFor(`location.pathname === '/' && document.querySelector('.log-row .cell-tx') !== null`)
		})
	},
	30_000,
)

browserTest(
	'transaction evidence opens its event, and history returns through the linked block',
	async () => {
		await withBrowserPage(`${origin}/?demo=1`, desktopViewport, async session => {
			const { evaluate, waitFor } = session
			await waitFor(`document.querySelector('.log-row .cell-tx') !== null`)
			await evaluate(`document.querySelector('#global-network-filter').value = '1'; document.querySelector('#global-network-apply').click()`)
			await waitFor(`new URL(location.href).searchParams.get('chainId') === '1' && document.querySelector('.log-row .cell-tx') !== null`)
			await evaluate(`document.querySelector('.log-row .cell-tx').click()`)
			await waitFor(`location.pathname.startsWith('/tx/') && document.querySelector('#explorer-content .static-grid') !== null`)
			expect(await evaluate(`document.querySelectorAll('#explorer-content a[href^="https://"]').length`)).toBe(1)
			await evaluate(`document.querySelector('#explorer-content .explorer-evidence-row a[href*="log="]').click()`)
			await waitFor(`location.pathname === '/' && location.search.includes('log=') && document.querySelector('.log-row') !== null`)
			await waitFor(`document.querySelector('.event-detail-drawer')?.dataset.triggerKey === new URL(location.href).searchParams.get('log') && document.querySelector('.event-detail-content')?.getAttribute('aria-busy') === 'false'`)
			expect(await evaluate(`document.querySelectorAll('.event-detail-drawer').length`)).toBe(1)
			await evaluate(`history.back()`)
			await waitFor(`location.pathname.startsWith('/tx/') && document.querySelector('#explorer-content .static-grid') !== null`)
			await evaluate(`document.querySelector('#explorer-content a[href*="/block/"]').click()`)
			await waitFor(`location.pathname.startsWith('/block/') && document.querySelector('#explorer-content .static-grid') !== null`)
			await evaluate(`history.back()`)
			await waitFor(`location.pathname.startsWith('/tx/') && document.querySelector('#explorer-content .static-grid') !== null`)
			await evaluate(`document.querySelector('#global-network-filter').value = '11155111'; document.querySelector('#global-network-apply').click()`)
			await waitFor(`location.search.includes('chainId=11155111') && document.querySelector('#explorer-content h2')?.textContent === 'Evidence unavailable'`)
		})
	},
	30_000,
)

browserTest(
	'a block with more than 250 indexed transactions notes the truncation',
	async () => {
		await withBrowserPage(`${origin}/block/23184711?demo=1&chainId=1&block251=1`, desktopViewport, async ({ evaluate, waitFor }) => {
			await waitFor(`document.querySelector('#explorer-content h3')?.textContent === 'First 250 transactions'`)
			expect(await evaluate(`document.querySelector('#explorer-content .data-note')?.textContent`)).toContain('More indexed transactions')
		})
	},
	30_000,
)

browserTest(
	'the operations overview shows pool accounting without vault positions',
	async () => {
		await withBrowserPage(`${origin}/operations?demo=1&chainId=1`, desktopViewport, async ({ evaluate, waitFor }) => {
			await waitFor(`document.querySelector('#operations-content')?.textContent.includes('Pool accounting')`)
			expect(await evaluate(`document.querySelector('#operations-content')?.textContent.includes('Vault position')`)).toBe(false)
		})
	},
	30_000,
)

browserTest(
	'the address list exports CSV, switches to cards, and opens an address profile',
	async () => {
		await withBrowserPage(`${origin}/addresses?demo=1`, desktopViewport, async ({ evaluate, waitFor }) => {
			await waitFor(`document.querySelector('.data-table tbody tr') !== null`)
			expect(await evaluate(`document.title`)).toBe('Addresses · augurScan')
			expect(await evaluate(`document.querySelector('#rich-sort').value`)).toBe('transactions')
			expect(await evaluate(`document.querySelector('.data-table tbody tr td:nth-child(2)')?.textContent`)).toBe('912.000000000000000001 REP · 0x221657…f5c9bb')
			await evaluate(`const createObjectURL = URL.createObjectURL.bind(URL); URL.createObjectURL = blob => { window.exportedCsv = blob.text(); return createObjectURL(blob) }; document.querySelector('.data-table-toolbar button').click()`)
			await waitFor(`window.exportedCsv !== undefined`)
			expect(await evaluate(`window.exportedCsv`)).toContain('"912.000000000000000001","REP","0x221657')
			expect(await evaluate(`document.querySelector('#richlist-table').hidden === false && document.querySelector('#richlist-shell').hidden === true`)).toBe(true)
			await evaluate(`document.querySelector('#rich-view-toggle').click()`)
			await waitFor(`location.search.includes('view=cards') && document.querySelector('#richlist-table').hidden && !document.querySelector('#richlist-shell').hidden`)
			expect(await evaluate(`document.querySelector('#richlist-rows')?.textContent`)).toContain('Pool associations')
			await evaluate(`document.querySelector('#richlist-rows .rich-address').click()`)
			await waitFor(`document.querySelector('.address-profile-panel .rich-position') !== null`)
			expect(await evaluate(`new URL(document.querySelector('#address-back').href).pathname`)).toBe('/addresses')
			expect(await evaluate(`document.querySelector('#address-profile')?.textContent ?? document.body.textContent`)).toContain('Question ledgers')
		})
	},
	30_000,
)

browserTest(
	'a question deep link selects its canonical entity in a large catalog',
	async () => {
		await withBrowserPage(`${origin}/question/501?demo=1&chainId=1&entity501=1`, desktopViewport, async ({ evaluate, waitFor }) => {
			await waitFor(`document.querySelector('#state-detail')?.textContent.includes('Question 501')`)
			expect(await evaluate(`document.querySelector('#state-detail .state-detail-title')?.textContent`)).toBe('Question 501')
			expect(await evaluate(`document.querySelector('#entity-count')?.textContent`)).toBe('501')
			expect(await evaluate(`document.querySelectorAll('#entity-list .entity-row[data-key="1:501"]').length`)).toBe(1)
		})
	},
	30_000,
)

browserTest(
	'an unknown route shows the not-found page',
	async () => {
		await withBrowserPage(`${origin}/richlist?demo=1`, desktopViewport, async ({ evaluate, waitFor }) => {
			await waitFor(`document.title === 'Page not found · augurScan'`)
			expect(await evaluate(`document.querySelector('#not-found').hidden`)).toBe(false)
		})
	},
	30_000,
)

browserTest(
	'canonical question identity survives network selection, section reloads, and entity selection',
	async () => {
		const firstQuestion = '7346511098237401928374'
		const secondQuestion = '8721049384720193847201'
		await withBrowserPage(`${origin}/question/${firstQuestion}?demo=1`, desktopViewport, async session => {
			const { evaluate, waitFor } = session
			await waitFor(`new URL(location.href).searchParams.get('chainId') === '1' && document.querySelector('#state-detail')?.getAttribute('aria-busy') === 'false'`)
			expect(await evaluate(`document.querySelector('#state-detail .state-detail-title')?.textContent`)).toContain('ETH/USD reference price')
			const overviewForkCount = await evaluate(`[...document.querySelectorAll('#state-detail .metric-card')].find(card => card.querySelector('span')?.textContent === 'Universe forks')?.querySelector('strong')?.textContent`)
			expect(overviewForkCount).toBe('1')
			await evaluate(`document.querySelector('.entity-detail-tabs a[href*="tab=usage"]').click()`)
			await waitFor(`new URL(location.href).searchParams.get('tab') === 'usage' && document.querySelector('#state-detail h4')?.textContent === 'Protocol usage'`)
			expect(await evaluate(`[...document.querySelectorAll('#state-detail .static-field')].find(field => field.querySelector('span')?.textContent === 'Universe forks using this question')?.querySelector('code')?.textContent`)).toBe(overviewForkCount)
			const usageUrl = await evaluate(`location.href`)
			await session.send('Page.navigate', { url: String(usageUrl) })
			await waitFor(`document.querySelector('#state-detail')?.getAttribute('aria-busy') === 'false'`)
			expect(await evaluate(`document.querySelector('.entity-detail-tabs a[aria-current="page"]')?.textContent`)).toBe('Usage')
			expect(await evaluate(`document.querySelector('#state-detail h4')?.textContent`)).toBe('Protocol usage')
			await evaluate(`document.querySelector('.entity-row[data-key="1:${secondQuestion}"]')?.click()`)
			await waitFor(`location.pathname === '/question/${secondQuestion}'`)
			expect(await evaluate(`document.querySelector('#state-detail .state-detail-title')?.textContent`)).toContain('2030 global mean temperature')
			await evaluate(`document.querySelector('#global-network-filter').value = '11155111'; document.querySelector('#global-network-apply').click()`)
			await waitFor(`new URL(location.href).searchParams.get('chainId') === '11155111' && document.querySelector('#state-detail')?.getAttribute('aria-busy') === 'false'`)
			expect(await evaluate(`document.querySelector('#state-detail')?.textContent`)).toContain('Entity not found in this network.')
			await session.send('Page.navigate', { url: `${origin}/universe/4102938471029384710293847?demo=1` })
			await waitFor(`new URL(location.href).searchParams.get('chainId') === '1' && document.querySelector('#state-detail')?.getAttribute('aria-busy') === 'false'`)
			expect(await evaluate(`document.querySelector('#state-detail')?.textContent`)).toContain(`0x${4102938471029384710293847n.toString(16)}`)
			expect(await evaluate(`document.querySelector('#state-detail .state-detail-title')?.textContent`)).not.toBe('Genesis universe')
		})
	},
	30_000,
)

const catalogTest = (name: string, query: string, viewport: typeof desktopViewport, run: (session: DevToolsSession) => Promise<void>, { attempts, timeout = 30_000 }: { attempts?: number; timeout?: number } = {}) =>
	browserTest(
		name,
		async () => {
			await withBrowserPage(`${origin}/system?demo=1&chainId=1&${query}`, viewport, run, attempts === undefined ? { exceptions: 'ignore' } : { exceptions: 'ignore', attempts })
		},
		timeout,
	)

catalogTest('the system catalog can load and find questions beyond its initial page', 'tab=questions&entity1201=1', desktopViewport, async session => {
	const { evaluate, waitFor } = session
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 1,201'`)
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-count')?.textContent === '1,000 of 1,201'`)
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-list')?.textContent.includes('Question 1201')`)
	expect(await evaluate(`document.querySelector('#entity-count')?.textContent`)).toContain('1,201')
	await session.send('Page.navigate', { url: session.pageUrl })
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 1,201'`)
	await evaluate(`document.querySelector('#entity-search').value = 'Question 1201'; document.querySelector('#entity-search').dispatchEvent(new Event('input', { bubbles: true }))`)
	await waitFor(`document.querySelectorAll('#entity-list .entity-row').length === 1 && document.querySelector('#entity-list')?.textContent.includes('Question 1201')`)
	expect(await evaluate(`document.querySelector('#entity-list .entity-row')?.textContent`)).toContain('Question 1201')
	await session.send('Page.navigate', { url: `${origin}/question/1201?demo=1&chainId=1&entity1201=1` })
	await waitFor(`document.querySelector('#state-detail .state-detail-title')?.textContent === 'Question 1201'`)
	expect(await evaluate(`document.querySelector('#state-detail .state-detail-title')?.textContent`)).toBe('Question 1201')
})

catalogTest('large catalogs use one catalog request per additional page', 'tab=questions&entity5001=1', desktopViewport, async ({ evaluate, waitFor }) => {
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 5,001'`)
	const startedAt = Date.now()
	for (let page = 2; page <= 6; page++) {
		const previousRequests = Number(await evaluate(`window.__augurScanCatalogRequests`))
		await evaluate(`document.querySelector('#entity-load-more').click()`)
		await waitFor(`document.querySelectorAll('#entity-list .entity-row').length === ${page * 500}`)
		expect(Number(await evaluate(`window.__augurScanCatalogRequests`)) - previousRequests).toBe(1)
	}
	expect(Date.now() - startedAt).toBeLessThan(10_000)
})

catalogTest('the system catalog restarts pagination when an earlier entity disappears', 'tab=questions&entity1201=1&catalogShiftOnMore=1', desktopViewport, async ({ evaluate, waitFor }) => {
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 1,201'`)
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 1,200'`)
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-count')?.textContent === '1,000 of 1,200'`)
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-count')?.textContent === '1,200'`)
	const identities = await evaluate(`Array.from(document.querySelectorAll('#entity-list .entity-row'), row => row.getAttribute('data-key'))`)
	expect(identities).toEqual(Array.from({ length: 1_200 }, (_, index) => `1:${index + 2}`))
})

catalogTest('the system catalog restarts pagination after a same-size reorder', 'tab=questions&entity1201=1&catalogShiftOnMore=replace', mobileViewport, async ({ evaluate, waitFor }) => {
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 1,201'`)
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-list .entity-row')?.getAttribute('data-key') === '1:2'`)
	expect(await evaluate(`document.querySelector('#entity-count')?.textContent`)).toBe('500 of 1,201')
	expect(await evaluate(`document.querySelectorAll('#entity-list .entity-row').length`)).toBe(500)
})

for (const { name, query, restartedRow } of [
	{ name: 'loading more restarts when an inactive catalog shifts', query: 'tab=questions&catalogDual501=1', restartedRow: `document.querySelector('#entity-list .entity-row')?.getAttribute('data-key') === '1:0x0000000000000000000000000000000000000002'` },
	{
		name: 'loading more detects an interior replacement in an inactive catalog',
		query: 'tab=questions&catalogDual501=1&catalogInteriorReplace=1',
		restartedRow: `document.querySelector('#entity-list .entity-row:nth-child(100)')?.getAttribute('data-key') === '1:0x00000000000000000000000000000000000000c9'`,
	},
]) {
	catalogTest(name, query, desktopViewport, async ({ evaluate, waitFor }) => {
		await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 501'`)
		await evaluate(`document.querySelector('#entity-load-more').click()`)
		await waitFor(`document.querySelector('#entity-load-more')?.disabled === false`)
		await evaluate(`document.querySelector('#tab-pools').click()`)
		await waitFor(restartedRow)
		expect(await evaluate(`document.querySelector('#entity-count')?.textContent`)).toBe('500 of 501')
	})
}

catalogTest('pool lifecycle and checkpoints remain available after loading a later catalog page', 'tab=pools&pool501=1', desktopViewport, async session => {
	const { evaluate, waitFor } = session
	await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 501'`)
	expect(await evaluate(`document.querySelector('#entity-list .entity-row:first-child .entity-row-meta')?.textContent`)).toContain('…000001')
	expect(await evaluate(`document.querySelector('#entity-list .entity-row:nth-child(2) .entity-row-meta')?.textContent`)).toContain('…000002')
	await evaluate(`document.querySelector('#entity-load-more').click()`)
	await waitFor(`document.querySelector('#entity-count')?.textContent === '501'`)
	await evaluate(`document.querySelector('#entity-list .entity-row:last-child')?.click()`)
	await waitFor(`document.querySelector('#state-detail')?.getAttribute('aria-busy') === 'false'`)
	const detail = String(await evaluate(`document.querySelector('#state-detail')?.textContent`))
	expect(detail).toContain('Fork migration')
	expect(detail).toContain('42')
	expect(detail).not.toContain('No lifecycle event yet')
	expect(detail).not.toContain('No checkpoint')
	expect(detail).toContain('Collateral is shown in WETH')
})

catalogTest(
	'live refresh reconciles the loaded pool page and its accounting',
	'tab=pools&pool501=1&pool501Live=1&streamDemo=1',
	desktopViewport,
	async session => {
		const { evaluate, waitFor } = session
		await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 501'`)
		await evaluate(`document.querySelector('#entity-load-more').click()`)
		await waitFor(`document.querySelector('#entity-count')?.textContent === '501'`)
		const requestsBeforeLive = Number(await evaluate(`window.__augurScanCatalogRequests`))
		const sequenceBeforeLive = Number(await evaluate(`window.__augurScanLiveSequence`))
		await evaluate(`document.querySelector('#entity-list .entity-row:last-child')?.click()`)
		await waitFor(`document.querySelector('#state-detail')?.textContent.includes('Fork migration')`)
		await waitFor(`document.querySelector('#state-detail')?.textContent.includes('Pool forked')`)
		const detail = String(await evaluate(`document.querySelector('#state-detail')?.textContent`))
		expect(detail).toContain('84')
		expect(detail).not.toContain('No checkpoint')
		expect(detail).toContain('Collateral is shown in WETH')
		const requestsAfterLive = Number(await evaluate(`window.__augurScanCatalogRequests`))
		const sequenceAfterLive = Number(await evaluate(`window.__augurScanLiveSequence`))
		expect(requestsAfterLive - requestsBeforeLive).toBeLessThanOrEqual(2 * (sequenceAfterLive - sequenceBeforeLive))
	},
	{ attempts: 150, timeout: 25_000 },
)

catalogTest(
	'live refresh restarts loaded catalog pages after a page-boundary shift',
	'tab=pools&pool501=1&pool501LiveShift=1&streamDemo=1',
	mobileViewport,
	async ({ evaluate, waitFor }) => {
		await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 501'`)
		await evaluate(`document.querySelector('#entity-load-more').click()`)
		await waitFor(`document.querySelector('#entity-count')?.textContent === '501'`)
		await waitFor(`document.querySelector('#entity-list .entity-row')?.getAttribute('data-key') === '1:0x0000000000000000000000000000000000000002'`)
		expect(await evaluate(`document.querySelector('#entity-count')?.textContent`)).toBe('500 of 501')
		await evaluate(`document.querySelector('#entity-load-more').click()`)
		await waitFor(`document.querySelector('#entity-count')?.textContent === '501'`)
		expect(await evaluate(`document.querySelector('#entity-list .entity-row:last-child')?.getAttribute('data-key')`)).toBe('1:0x00000000000000000000000000000000000001f6')
	},
	{ attempts: 150, timeout: 25_000 },
)

catalogTest(
	'live refresh restarts when an interior identity changes between pages',
	'tab=pools&pool501=1&pool501LiveInterior=1&streamDemo=1',
	mobileViewport,
	async ({ evaluate, waitFor }) => {
		await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 501'`)
		await evaluate(`document.querySelector('#entity-load-more').click()`)
		await waitFor(`document.querySelector('#entity-count')?.textContent === '501'`)
		await waitFor(`document.querySelector('#entity-count')?.textContent === '500 of 501' && document.querySelector('#entity-list .entity-row:nth-child(100)')?.getAttribute('data-key') === '1:0x00000000000000000000000000000000000000c9'`)
		expect(await evaluate(`document.querySelectorAll('#entity-list .entity-row').length`)).toBe(500)
	},
	{ attempts: 150, timeout: 25_000 },
)

catalogTest('final partial history page keeps focus on the coverage notice', 'tab=pools&stateHistoryMore=1&fromBlock=1', desktopViewport, async ({ waitFor, evaluate }) => {
	await waitFor("document.querySelector('.state-history-more') !== null")
	await evaluate("document.querySelector('.state-history-more').click()")
	await waitFor("document.activeElement?.classList.contains('state-history-complete')")
	expect(await evaluate('document.activeElement?.textContent')).toContain('Requested range is partially indexed')
})
