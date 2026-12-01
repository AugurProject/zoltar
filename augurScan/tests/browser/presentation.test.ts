import { expect } from 'bun:test'
import { withBrowserPage } from '../../../tooling/ui/browserSmoke.mts'
import { browserTest, origin, qaViewports } from './browser-test.ts'

// Live updates flash and restore scroll in `requestAnimationFrame`. Two frames on the page's own clock
// cover that work; a fixed sleep in the test process could end before a loaded browser had painted.
const afterNextFrames = 'new Promise(resolve => requestAnimationFrame(() => requestAnimationFrame(() => resolve(true))))'

// The demo stream interval comes from `AUGURSCAN_DEMO_STREAM_INTERVAL_MS`: 2.5 s under `bun run qa:serve`, 500 ms under `test:browser:chromium`.
for (const viewport of qaViewports) {
	browserTest(
		`log toggles and live refresh preserve reading context at ${viewport.width}px`,
		async () => {
			await withBrowserPage(
				`${origin}/?demo=1&streamDemo=1`,
				viewport,
				async session => {
					const { evaluate, waitFor } = session
					await waitFor(`document.querySelectorAll('.event-name').length > 5`)
					expect(await evaluate(`document.querySelector('.activity-contract-link .contract-name').textContent`)).toBe('OpenOracle')
					expect(await evaluate(`document.querySelector('.cell-function')?.lastChild?.textContent`)).toBe('updateSettlementCollateral')
					expect(await evaluate(`document.querySelectorAll('.log-row a').length > 0`)).toBe(true)
					for (const selector of ['.chain-block .activity-target', '.activity-contract-link', '.cell-tx', '.cell-origin']) {
						expect(await evaluate(`document.querySelector('.log-row ${selector}').classList.contains('activity-target')`)).toBe(true)
					}
					await evaluate(`document.querySelector('.event-name').click()`)
					await waitFor(`!!document.querySelector('.event-detail-content .detail-grid')`)
					await evaluate(`document.querySelector('.event-name').click()`)
					expect(await evaluate(`!!document.querySelector('.event-detail-drawer')`)).toBe(false)
					await evaluate(`document.querySelector('.event-name').click()`)
					await waitFor(`!!document.querySelector('.event-detail-content .detail-grid')`)
					expect(await evaluate(`document.querySelector('.event-name').getAttribute('aria-expanded')`)).toBe('true')
					await evaluate(`document.querySelectorAll('.log-row')[1].querySelector('.event-name').click()`)
					await waitFor(`document.querySelectorAll('.event-detail-content .detail-grid').length === 2`)
					expect(await evaluate(`document.querySelectorAll('.event-name[aria-expanded="true"]').length`)).toBe(2)
					expect(await evaluate(`document.querySelector('.event-contract-link').href.includes('/address/')`)).toBe(true)
					expect(await evaluate(`document.querySelectorAll('.log-integrity, .event-detail-header button').length`)).toBe(0)
					await evaluate(`document.querySelector('details[data-disclosure-key="transaction-receipt"]').open = true; window.scrollTo(0, 650)`)
					const scroll = await evaluate('window.scrollY')
					await evaluate(`window.qaBlock = document.querySelector('.log-row').dataset.liveKey`)
					await waitFor(`document.querySelector('.log-row').dataset.liveKey !== window.qaBlock`)
					await evaluate(afterNextFrames)
					expect(await evaluate('window.scrollY')).toBe(scroll)
					expect(await evaluate(`document.querySelector('details[data-disclosure-key="transaction-receipt"]').open`)).toBe(true)
					expect(await evaluate(`document.querySelectorAll('.event-detail-drawer').length`)).toBe(2)
					await evaluate(`document.querySelectorAll('.event-name[aria-expanded="true"]')[1].click()`)
					expect(await evaluate(`document.querySelectorAll('.event-detail-drawer').length`)).toBe(1)
					await session.send('Page.navigate', { url: `${origin}/system?demo=1&streamDemo=1&tab=universes` })
					await waitFor(`document.querySelector('#state-detail')?.textContent.includes('Genesis universe')`)
					expect(await evaluate(`document.querySelector('.lineage-node rect').getBoundingClientRect().width <= 210`)).toBe(true)
					expect(await evaluate(`document.querySelector('.lineage-card h4').textContent`)).toBe('Zoltar universes')
					expect(await evaluate(`document.querySelector('.lineage-card').textContent.includes('Each edge')`)).toBe(false)
					expect(await evaluate(`document.querySelector('.history-coverage')?.hidden`)).toBe(true)
					await evaluate(`
					window.scrollTo(0, 600)
					window.qaStateUpdates = 0
					window.qaStateFlashed = false
					new MutationObserver(records => {
						if (records.some(record => record.type === 'childList')) window.qaStateUpdates++
						if (document.querySelector('#state-detail').classList.contains('live-changed')) window.qaStateFlashed = true
					}).observe(document.querySelector('#state-detail'), { childList: true, attributes: true, attributeFilter: ['class'] })
				`)
					const systemScroll = await evaluate('window.scrollY')
					await waitFor(`window.qaStateUpdates > 0`)
					await evaluate(afterNextFrames)
					expect(await evaluate('window.scrollY')).toBe(systemScroll)
					expect(await evaluate('window.qaStateFlashed')).toBe(false)
					await session.send('Page.navigate', { url: `${origin}/contracts?demo=1` })
					await waitFor(`document.querySelectorAll('.contract-row').length > 1`)
					expect(await evaluate(`document.querySelector('.contract-deployment time').dateTime.length > 0`)).toBe(true)
					expect(await evaluate(`(() => { const deployment = document.querySelector('.contract-deployment'); return deployment.querySelector('time').getBoundingClientRect().top >= deployment.querySelector('.deployment-status').getBoundingClientRect().bottom })()`)).toBe(true)
					expect(await evaluate(`document.querySelector('.brand-block img').src === document.querySelector('link[rel="icon"]').href`)).toBe(true)
					expect(await evaluate(`document.querySelectorAll('.contract-row .eyebrow, .contract-group-heading, .contract-row-facts, .contract-row .detail-tools').length`)).toBe(0)
					expect(await evaluate(`document.querySelector('.contract-row .deployment-status').getAttribute('href').includes('/block/')`)).toBe(true)
					expect(await evaluate(`document.querySelector('.contract-address-link').getAttribute('href').includes('/address/')`)).toBe(true)
					expect(await evaluate(`(() => { const rows = [...document.querySelectorAll('.contract-row')]; return rows[1].getBoundingClientRect().top >= rows[0].getBoundingClientRect().bottom })()`)).toBe(true)
					expect(await evaluate(`document.querySelector('#network-cards').closest('section').hidden`)).toBe(true)
					expect(await evaluate(`document.documentElement.scrollWidth <= innerWidth`)).toBe(true)
					await session.send('Page.navigate', { url: `${origin}/?demo=1&detailState=error` })
					await waitFor(`document.querySelectorAll('.log-row').length > 2`)
					await evaluate(`document.querySelectorAll('.log-row')[0].click(); document.querySelectorAll('.log-row')[1].click()`)
					await waitFor(`document.querySelector('.detail-error') && document.querySelector('.detail-grid')`)
					expect(await evaluate(`document.querySelectorAll('.event-detail-drawer').length`)).toBe(2)
					await evaluate(`document.querySelector('.detail-error .state-retry').click()`)
					await waitFor(`document.querySelectorAll('.event-detail-content .detail-grid').length === 2`)
					await evaluate(`document.querySelectorAll('.event-detail-drawer')[1].focus(); document.dispatchEvent(new KeyboardEvent('keydown', { key: 'Escape', bubbles: true }))`)
					expect(await evaluate(`document.querySelectorAll('.event-detail-drawer').length`)).toBe(1)
					await session.send('Page.navigate', { url: `${origin}/?demo=1&streamDemo=1&reorgDemo=1&logRemovedOnReorg=1` })
					await waitFor(`document.querySelectorAll('.log-row').length > 2`)
					await evaluate(`document.querySelectorAll('.log-row')[0].click(); document.querySelectorAll('.log-row')[1].click()`)
					await waitFor(`document.querySelectorAll('.event-detail-content .detail-grid').length === 2`)
					await waitFor(`document.querySelectorAll('.event-detail-content .detail-error').length === 2`)
					expect(await evaluate(`[...document.querySelectorAll('.detail-error')].every(error => error.textContent.includes('replaced'))`)).toBe(true)
					await session.send('Page.navigate', { url: `${origin}/?demo=1&detailState=loading` })
					await waitFor(`document.querySelectorAll('.log-row').length > 2`)
					await evaluate(`document.querySelectorAll('.log-row')[0].click(); document.querySelectorAll('.log-row')[1].click()`)
					await waitFor(`document.querySelectorAll('.event-detail-content[aria-busy="true"]').length === 2`)
					await evaluate(`document.querySelector('.log-row').click()`)
					expect(await evaluate(`document.querySelectorAll('.event-detail-drawer').length`)).toBe(1)
					expect(session.issues).toEqual([])
				},
				{ attempts: 200 },
			)
		},
		60_000,
	)
}
