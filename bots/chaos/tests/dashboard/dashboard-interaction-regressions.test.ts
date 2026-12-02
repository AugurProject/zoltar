import { writeViewportScreenshot } from '../../../../tooling/ui/chromiumDevTools.mts'
import { expect } from 'bun:test'
import { CONFIGURATION_REVISION_CONFLICT } from '@zoltar/bot-shared/config/durable-file'
import { startDashboardServer } from '../../src/dashboard/dashboard-server.ts'
import { CONFIGURATION_COMMITTED_SAFELY_PAUSED } from '../../src/runtime/configuration-commit.ts'
import { browserTest, CHROMIUM_STARTUP_BUDGET_MILLISECONDS } from '../support/chromium.ts'
import { connectToChromium, inertDashboardControls, refreshDashboard, state, walletAddress } from '../support/dashboard-harness.ts'

type Controller = Parameters<typeof startDashboardServer>[1]
type Browser = Awaited<ReturnType<typeof connectToChromium>>

const pendingHash = `0x${'cd'.repeat(32)}`
const strategy = {
	allowHighRiskOperations: false,
	allowIrreversibleOperations: false,
	enabledEcosystems: ['open-oracle'],
	initializeGenesisUniverse: false,
	maximumEthPerOperation: '0.05',
	maximumGasCostEth: '0.02',
	maximumRepPerOperation: '10',
	minimumEthReserve: '0.05',
	minimumRepReserve: '10',
	selectableOperationAllowlist: [],
	workflowValidForBlocks: 288,
}

function configuration(revision: string) {
	return {
		hasSigner: true,
		revision,
		settings: {
			connectivity: { publicRpcUrls: ['https://submit.example/'], quorumRpcUrls: [], readRpcUrl: 'https://read.example/', rpcQuorum: 1 },
			network: { chainId: 11_155_111, name: 'sepolia' },
			networkConfigured: true,
			paused: true,
			runtime: { execute: false },
			scheduler: { maximumDelaySeconds: 3_600, minimumDelaySeconds: 60 },
			strategy,
		},
		signerAddress: walletAddress,
	}
}

/**
 * Runs one scenario against a dashboard whose controller methods the scenario overrides, then closes both. The scenario's
 * `refresh` returns once a focus refresh that read the server after it was requested has rendered.
 */
async function withDashboard(overrides: Partial<Controller>, path: string, scenario: (cdp: Browser, refresh: () => Promise<void>) => Promise<void>) {
	const { getConfiguration = () => configuration('revision-1'), getState = () => state({ wallet: walletAddress }) } = overrides
	let reads = 0
	const dashboard = startDashboardServer(0, {
		...inertDashboardControls,
		...overrides,
		getConfiguration: () => {
			reads += 1
			return getConfiguration()
		},
		getState: () => {
			reads += 1
			return getState()
		},
	})
	let browser: Browser | undefined
	try {
		const cdp = await connectToChromium()
		browser = cdp
		await cdp.command('Page.navigate', { url: new URL(path, dashboard.url).href })
		await cdp.waitFor("document.querySelector('#mode-badge')?.textContent === 'Dry run'", { message: 'dashboard did not load' })
		const refresh = async () => await refreshDashboard(cdp, () => reads)
		await scenario(cdp, refresh)
		expect(cdp.issues.filter(issue => issue.kind === 'pageerror')).toEqual([])
	} finally {
		await browser?.close()
		dashboard.stop(true)
	}
}

/** Opens the first catalog operation, previews it, and clicks Execute once the preview completes. */
async function previewAndExecuteFirstOperation(cdp: Browser) {
	const executeButton = "document.querySelector('#operation-dialog .operation-actions button:nth-child(2)')"
	await cdp.waitFor("document.querySelector('.operation-open') !== null", { message: 'catalog did not render' })
	await cdp.evaluate("(() => { for (const group of document.querySelectorAll('.catalog-group')) group.open = true; document.querySelector('.operation-open').click() })()")
	await cdp.waitFor("document.querySelector('#operation-input-amount') !== null && document.querySelector('#operation-dialog fieldset')?.disabled === false", { message: 'operation did not load' })
	await cdp.evaluate("document.querySelector('#operation-dialog form').requestSubmit()")
	await cdp.waitFor(`${executeButton}.disabled === false`, { message: 'preview did not complete' })
	await cdp.evaluate(`${executeButton}.click()`)
}

function gate() {
	let release = () => {}
	const opened = new Promise<void>(resolve => {
		release = resolve
	})
	return { opened, release: () => release() }
}

browserTest(
	'a slow mutation from this page does not report the dashboard as unavailable',
	async () => {
		const save = gate()
		let saves = 0
		await withDashboard(
			{
				setConnectivity: async () => {
					saves += 1
					await save.opened
				},
			},
			'/settings',
			async cdp => {
				await cdp.waitFor("document.querySelector('#connectivity-fields')?.disabled === false && document.querySelector('#read-rpc-url')?.value !== ''", { message: 'connectivity form did not load' })
				await cdp.evaluate("document.querySelector('#connectivity-form').requestSubmit()")
				for (let attempt = 0; attempt < 100 && saves === 0; attempt++) await Bun.sleep(25)
				expect(saves).toBe(1)
				// The server answers reads only after the mutation; the 1 s state timeout would otherwise fire here.
				await cdp.evaluate("window.dispatchEvent(new Event('focus'))")
				await Bun.sleep(2_300)
				expect(await cdp.evaluate("({ error: document.querySelector('#global-error')?.classList.contains('hidden'), configuration: document.querySelector('#configuration-status')?.classList.contains('error') })")).toEqual({ error: true, configuration: false })
				save.release()
				await cdp.waitFor("document.querySelector('#connectivity-status')?.textContent === 'Chain and RPCs passed server-side validation and were saved.' && document.querySelector('#connectivity-fields')?.disabled === false", { message: 'connectivity save did not settle' })
				expect(await cdp.evaluate("document.querySelector('#global-error')?.classList.contains('hidden')")).toBe(true)
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'unchanged alerts, recovery rows, and submitting recovery forms survive a state refresh',
	async () => {
		const reconcile = gate()
		let reconciliations = 0
		await withDashboard(
			{
				getState: () =>
					state({
						alerts: [{ message: 'Safety pause is latched', severity: 'error', actionHref: '/recovery', actionLabel: 'Review recovery' }],
						obligations: [{ blockers: [], id: 'obligation-1', label: 'Finalize report', status: 'failed', updatedAt: '2026-10-01T00:00:00.000Z' }],
						pendingTransactions: [{ hash: pendingHash, label: 'Wrap WETH', nonce: 7, status: 'submitted', submittedAt: new Date().toISOString() }],
						wallet: walletAddress,
					}),
				setObligation: async () => {
					reconciliations += 1
					await reconcile.opened
				},
			},
			'/recovery',
			async (cdp, refresh) => {
				await cdp.waitFor("document.querySelector('#pending-transactions .stack-row') !== null && document.querySelector('#obligations .stack-row') !== null && document.querySelector('#operator-alerts li') !== null", { message: 'recovery items did not render' })
				await cdp.evaluate("for (const selector of ['#operator-alerts li', '#pending-transactions .stack-row', '#obligations .stack-row', '#obligation-id option', '#coverage-summary .coverage-card']) document.querySelector(selector).dataset.kept = 'true'")
				await refresh()
				expect(await cdp.evaluate("['#operator-alerts li', '#pending-transactions .stack-row', '#obligations .stack-row', '#obligation-id option', '#coverage-summary .coverage-card'].map(selector => document.querySelector(selector)?.dataset.kept)")).toEqual(['true', 'true', 'true', 'true', 'true'])

				await cdp.evaluate("(() => { document.querySelector('#obligation-reason').value = 'Verified the revert was canonical.'; document.querySelector('#obligation-confirmation').value = 'RETRY VERIFIED SAFE FAILURE'; document.querySelector('#obligation-form').requestSubmit() })()")
				for (let attempt = 0; attempt < 100 && reconciliations === 0; attempt++) await Bun.sleep(25)
				expect(reconciliations).toBe(1)
				// A refresh requested while the request is in flight must not re-enable the form for a second submission.
				await cdp.evaluate("window.dispatchEvent(new Event('focus'))")
				await Bun.sleep(300)
				expect(await cdp.evaluate("document.querySelector('#obligation-fields')?.disabled")).toBe(true)
				reconcile.release()
				await cdp.waitFor("document.querySelector('#obligation-status')?.textContent === 'Lifecycle reconciliation saved.' && document.querySelector('#obligation-fields')?.disabled === false", { message: 'lifecycle reconciliation did not settle' })
				expect(reconciliations).toBe(1)
				expect(await cdp.evaluate("[document.querySelector('#obligation-confirmation')?.getAttribute('aria-describedby'), document.querySelector('#cancellation-confirmation')?.closest('label')?.textContent?.trim(), document.querySelector('#candidate-confirmation')?.closest('label')?.textContent?.trim()]")).toEqual([
					'obligation-confirmation-help',
					'Type VERIFY NONCE CANCELLATION to confirm',
					'Type CLEAR RECOVERY CANDIDATE to confirm',
				])
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'page links navigate in place, name the page, and move focus to its heading',
	async () => {
		await withDashboard({}, '/settings', async cdp => {
			await cdp.waitFor("document.querySelector('#settings-fields')?.disabled === false", { message: 'policy form did not load' })
			expect(await cdp.evaluate('document.title')).toBe('Settings · Zoltar chaos bot')
			// An unsaved policy edit must survive following the help text's catalog link and coming back.
			await cdp.evaluate("(() => { window.pageInstance = 'original'; const input = document.querySelector('#min-delay'); input.value = '120'; input.dispatchEvent(new InputEvent('input', { bubbles: true })); document.querySelector('#selectable-operation-catalog-link').click() })()")
			await cdp.waitFor("location.pathname === '/catalog' && document.body.dataset.page === 'catalog'", { message: 'catalog link did not navigate' })
			expect(await cdp.evaluate("({ instance: window.pageInstance, title: document.title, focused: document.activeElement?.id, current: document.querySelector('.section-nav a[aria-current=\"page\"]')?.getAttribute('href') })")).toEqual({
				instance: 'original',
				title: 'Operation catalog · Zoltar chaos bot',
				focused: 'catalog-title',
				current: '/catalog',
			})
			await cdp.evaluate('history.back()')
			await cdp.waitFor("location.pathname === '/settings' && document.body.dataset.page === 'settings'", { message: 'history did not return to settings' })
			expect(await cdp.evaluate("({ instance: window.pageInstance, draft: document.querySelector('#min-delay')?.value, title: document.title })")).toEqual({ instance: 'original', draft: '120', title: 'Settings · Zoltar chaos bot' })

			// Cancelling the policy review must not leave the form reporting a save in progress.
			await cdp.evaluate("document.querySelector('#settings-form').requestSubmit()")
			await cdp.waitFor("document.querySelector('.operator-confirm-dialog')?.open === true", { message: 'policy review did not open' })
			expect(await cdp.evaluate("[...document.querySelectorAll('.operator-review-row strong')].map(label => label.textContent)")).toEqual(['Minimum random delay'])
			await cdp.evaluate("document.querySelector('.operator-confirm-dialog .dialog-actions button.secondary')?.click()")
			await cdp.waitFor("document.querySelector('.operator-confirm-dialog') === null && document.querySelector('#settings-fields')?.disabled === false", { message: 'policy review did not close' })
			expect(await cdp.evaluate("document.querySelector('#settings-save-status')?.textContent")).toBe('Save cancelled. Your edits are still unsaved.')
		})
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'retirement lists its blockers and positions and reconciles an unknown request outcome',
	async () => {
		let cancellations = 0
		await withDashboard(
			{
				getState: () =>
					state({
						profileId: 'profile:blocked',
						retirement: {
							blockers: [{ category: 'pending-transaction', details: 'Wrap WETH is still pending', nextEligibleAt: '2026-10-02T12:00:00.000Z' }],
							positions: [{ fee: 3000, owner: walletAddress, pool: `0x${'22'.repeat(20)}`, status: 'needs-collection', tickLower: -120, tickUpper: 120 }],
							recipient: walletAddress,
							status: 'blocked',
						},
						wallet: walletAddress,
					}),
				setRetirement: () => {
					cancellations += 1
					const error = new Error('activation did not complete')
					error.name = CONFIGURATION_COMMITTED_SAFELY_PAUSED
					throw error
				},
			},
			'/recovery',
			async (cdp, refresh) => {
				await cdp.waitFor("document.querySelector('#retirement-status')?.textContent === 'blocked'", { message: 'retirement did not render' })
				expect(await cdp.evaluate("({ hidden: document.querySelector('#retirement-details')?.hidden, blockers: [...document.querySelectorAll('#retirement-blockers li')].map(item => item.textContent), positions: [...document.querySelectorAll('#retirement-positions li')].map(item => item.textContent) })")).toEqual({
					hidden: false,
					blockers: [expect.stringMatching(/^pending transaction: Wrap WETH is still pending · next attempt .*2026/)],
					positions: [`needs collection · pool 0x${'22'.repeat(20)} · owner ${walletAddress} · ticks -120 to 120 · fee 3000`],
				})
				await cdp.evaluate("document.querySelector('#retirement-blockers li').dataset.kept = 'true'")
				await refresh()
				expect(await cdp.evaluate("document.querySelector('#retirement-blockers li')?.dataset.kept")).toBe('true')
				expect(await cdp.evaluate('document.documentElement.scrollWidth <= innerWidth')).toBe(true)

				await cdp.evaluate("document.querySelector('#retirement-cancel').click()")
				await cdp.waitFor("document.querySelector('.operator-confirm-dialog')?.open === true", { message: 'cancel confirmation did not open' })
				await cdp.evaluate("(() => { const input = document.querySelector('.operator-confirm-dialog input'); input.value = 'CANCEL DRAIN'; input.dispatchEvent(new Event('input', { bubbles: true })); setTimeout(() => document.querySelector('#operator-confirm-submit')?.click(), 0) })()")
				await cdp.waitFor("document.querySelector('#retirement-action-status')?.textContent === 'The request outcome was unknown. Current state was reloaded; review it before another mutation.'", { message: 'unknown retirement outcome was not reconciled' })
				expect(cancellations).toBe(1)
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'a stale dashboard cannot confirm an earlier resume preflight',
	async () => {
		let unavailable = false
		const mutations: unknown[] = []
		await withDashboard(
			{
				getState: () => {
					if (unavailable) throw new Error('State is temporarily unavailable')
					return state({ wallet: walletAddress })
				},
				setPaused: value => {
					mutations.push(value)
				},
			},
			'/overview',
			async (cdp, refresh) => {
				await cdp.evaluate("document.querySelector('#pause-button').click()")
				await cdp.waitFor("document.querySelector('#resume-dialog').open && !document.querySelector('#confirm-resume').disabled")
				unavailable = true
				await refresh()
				await cdp.evaluate("document.querySelector('#confirm-resume').click()")
				await cdp.waitFor("document.querySelector('#resume-dialog').open && document.querySelector('#confirm-resume').disabled", { attempts: 20 })
				expect(mutations).toEqual([])
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'resume preflight reloads state first and refuses a stale checklist while the scan age keeps counting',
	async () => {
		let failState = false
		let stateReads = 0
		const lastScanAt = new Date(Date.now() - 5_000).toISOString()
		await withDashboard(
			{
				getState: () => {
					stateReads += 1
					if (failState) throw new Error('intentional state-read failure')
					return state({ lastScanAt, wallet: walletAddress })
				},
			},
			'/overview',
			async cdp => {
				await cdp.waitFor("document.querySelector('#pause-button')?.textContent === 'Resume'", { message: 'paused dashboard did not load' })
				const readsBeforeOpen = stateReads
				await cdp.evaluate("document.querySelector('#pause-button').click()")
				await cdp.waitFor("document.querySelector('#resume-dialog')?.open === true", { message: 'resume dialog did not open' })
				expect(stateReads).toBeGreaterThan(readsBeforeOpen)
				expect(await cdp.evaluate("({ stale: document.querySelector('#resume-stale-warning')?.classList.contains('hidden'), disabled: document.querySelector('#confirm-resume')?.disabled })")).toEqual({ stale: true, disabled: false })
				await cdp.evaluate("document.querySelector('#cancel-resume').click()")

				failState = true
				const scanAge = await cdp.evaluate("document.querySelector('#last-scan')?.textContent")
				await cdp.evaluate("document.querySelector('#pause-button').click()")
				await cdp.waitFor("document.querySelector('#resume-dialog')?.open === true", { message: 'resume dialog did not open on stale state' })
				expect(await cdp.evaluate("({ stale: document.querySelector('#resume-stale-warning')?.classList.contains('hidden'), disabled: document.querySelector('#confirm-resume')?.disabled })")).toEqual({ stale: false, disabled: true })
				// No state arrives any more, yet the header age must keep advancing.
				await cdp.waitFor(`document.querySelector('#last-scan')?.textContent !== ${JSON.stringify(scanAge)} && document.querySelector('#last-scan')?.textContent?.startsWith('Scanned ')`, { message: 'scan age froze while state reads failed' })
				expect(await cdp.evaluate("document.querySelector('#operator-health')?.textContent?.includes('Not tracked · limit 0.05 ETH per workflow')")).toBe(true)
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'an execution that never started is not re-attached when its operation reopens',
	async () => {
		const execution = gate()
		const actions: unknown[] = []
		await withDashboard(
			{
				getState: () => state({ evaluations: [{ definition: { classification: 'selectable', ecosystem: 'open-oracle', id: 'open-oracle.weth.wrap', independentlyExecutable: true, label: 'Wrap WETH' }, eligibility: { blockers: [], eligible: true } }], wallet: walletAddress }),
				setOperation: async value => {
					const action = typeof value === 'object' && value !== null ? Reflect.get(value, 'action') : undefined
					actions.push(action)
					if (action === 'status') return { execution: null }
					if (action === 'execute') {
						await execution.opened
						throw new Error('The bot is completing another operation. Retry shortly')
					}
					return {
						blockers: [],
						candidates: [],
						coverage: [],
						fields: [{ advanced: false, key: 'amount', kind: 'amount', label: 'Amount', value: '73' }],
						mode: 'dry-run',
						steps: [{ arguments: '[]', label: 'Wrap WETH', method: 'deposit', to: `0x${'11'.repeat(20)}`, value: '73' }],
						...(action === 'preview' ? { expiresAt: Date.now() + 60_000, previewId: 'preview-1' } : {}),
					}
				},
			},
			'/catalog',
			async (cdp, refresh) => {
				await previewAndExecuteFirstOperation(cdp)
				for (let attempt = 0; attempt < 100 && !actions.includes('execute'); attempt++) await Bun.sleep(25)
				await cdp.evaluate("(() => { const dialog = document.querySelector('#operation-dialog'); dialog.addEventListener('close', () => { window.qaClosed = true }, { once: true }); dialog.close() })()")
				// Let the dialog's close event land before the request fails, as it does when an operator closes it mid-request.
				await cdp.waitFor('window.qaClosed === true', { message: 'operation dialog close event did not fire' })
				execution.release()
				// The refresh reads the server only after this page's execute request settles, so its rejection has been handled.
				await refresh()
				await cdp.evaluate("document.querySelector('.operation-open').click()")
				await cdp.waitFor("document.querySelector('#operation-input-amount') !== null && document.querySelector('#operation-dialog fieldset')?.disabled === false", { message: 'operation did not reload' })
				expect(actions).not.toContain('status')
				expect(await cdp.evaluate("document.querySelector('#operation-dialog [role=status]')?.textContent")).not.toContain('Execution status unavailable')
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'an unanswered operation status poll does not stop state polling',
	async () => {
		const status = gate()
		const actions: unknown[] = []
		let stateReads = 0
		try {
			await withDashboard(
				{
					getState: () => {
						stateReads += 1
						return state({ evaluations: [{ definition: { classification: 'selectable', ecosystem: 'open-oracle', id: 'open-oracle.weth.wrap', independentlyExecutable: true, label: 'Wrap WETH' }, eligibility: { blockers: [], eligible: true } }], wallet: walletAddress })
					},
					setOperation: async value => {
						const action = typeof value === 'object' && value !== null ? Reflect.get(value, 'action') : undefined
						actions.push(action)
						if (action === 'status') {
							await status.opened
							return { execution: null }
						}
						if (action === 'execute') return { execution: { message: 'Checking current state…', status: 'pending' } }
						return {
							blockers: [],
							candidates: [],
							coverage: [],
							fields: [{ advanced: false, key: 'amount', kind: 'amount', label: 'Amount', value: '73' }],
							mode: 'dry-run',
							steps: [],
							...(action === 'preview' ? { expiresAt: Date.now() + 60_000, previewId: 'preview-1' } : {}),
						}
					},
				},
				'/catalog',
				async cdp => {
					await previewAndExecuteFirstOperation(cdp)
					for (let attempt = 0; attempt < 100 && !actions.includes('status'); attempt++) await Bun.sleep(25)
					expect(actions).toContain('status')
					// The status request now hangs inside the server's mutation queue. State polling must still run and,
					// because the server cannot answer the read, mark the retained snapshot stale instead of waiting.
					await cdp.evaluate("window.dispatchEvent(new Event('focus'))")
					await cdp.waitFor("document.querySelector('#global-error')?.classList.contains('hidden') === false && document.querySelector('#operator-health')?.textContent?.includes('Dashboard state is stale') === true", {
						attempts: 320,
						message: 'state polling stopped behind an unanswered status poll',
					})
					status.release()
					const readsAfterRelease = stateReads
					await cdp.evaluate("window.dispatchEvent(new Event('focus'))")
					await cdp.waitFor("document.querySelector('#global-error')?.classList.contains('hidden') === true", { message: 'state polling did not recover after the status poll answered' })
					expect(stateReads).toBeGreaterThan(readsAfterRelease)
				},
			)
		} finally {
			status.release()
		}
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'a policy save reviewed before a concurrent execution-mode change cannot overwrite it',
	async () => {
		let revision = 'revision-1'
		let execute = false
		const saves: unknown[] = []
		await withDashboard(
			{
				getConfiguration: () => {
					const current = configuration(revision)
					return { ...current, settings: { ...current.settings, runtime: { execute } } }
				},
				setSettings: value => {
					saves.push(value)
					if (typeof value !== 'object' || value === null || Reflect.get(value, 'revision') === revision) return
					const conflict = new Error('revision conflict')
					conflict.name = CONFIGURATION_REVISION_CONFLICT
					throw conflict
				},
			},
			'/settings',
			async (cdp, refresh) => {
				await cdp.waitFor("document.querySelector('#settings-fields')?.disabled === false", { message: 'policy form did not load' })
				await cdp.evaluate("(() => { const input = document.querySelector('#min-delay'); input.value = '120'; input.dispatchEvent(new InputEvent('input', { bubbles: true })); document.querySelector('#settings-form').requestSubmit() })()")
				await cdp.waitFor("document.querySelector('.operator-confirm-dialog')?.open === true", { message: 'policy review did not open' })
				// Another client arms live execution while the review is open, and a poll observes it.
				revision = 'revision-2'
				execute = true
				await refresh()
				await cdp.evaluate("document.querySelector('#operator-confirm-submit')?.click()")
				await cdp.waitFor("document.querySelector('.operator-confirm-dialog') === null", { message: 'policy review did not close' })
				// The reviewed save leaves after the dialog closes; wait until the page has handled the server's conflict answer.
				await cdp.waitFor("document.querySelector('#settings-save-status')?.textContent === 'Configuration changed after these values were loaded. Reload and review the current policy before saving again.'", { attempts: 400, message: 'reviewed policy save did not settle' })
				expect(saves).toHaveLength(1)
				// The reviewed patch carries the old mode, so it may only travel under the revision it was built from.
				expect(saves.map(save => (typeof save === 'object' && save !== null ? Reflect.get(save, 'revision') : undefined)).filter(sent => sent !== 'revision-1')).toEqual([])
				await refresh()
				expect(await cdp.evaluate("({ save: document.querySelector('#save-settings')?.disabled, status: document.querySelector('#settings-save-status')?.textContent })")).toEqual({
					save: true,
					status: 'Configuration changed elsewhere. Discard these edits and reload before saving.',
				})
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'clicking the section link of the page already shown adds no history entry',
	async () => {
		await withDashboard({}, '/recovery', async cdp => {
			const before = await cdp.evaluate('history.length')
			await cdp.evaluate('(() => { const link = document.querySelector(\'.section-nav a[href="/recovery"]\'); link.click(); link.click() })()')
			expect(await cdp.evaluate('({ length: history.length, path: location.pathname, page: document.body.dataset.page })')).toEqual({ length: before, path: '/recovery', page: 'recovery' })
			await cdp.evaluate('document.querySelector(\'.section-nav a[href="/catalog"]\').click()')
			expect(await cdp.evaluate('history.length')).toBe(Number(before) + 1)
		})
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)

browserTest(
	'readiness distinguishes allowlist exclusions, lifecycle plans, and random candidates',
	async () => {
		let randomAllowed = false
		let eligible = true
		let lifecycleEligible = true
		let enabled = true
		const evaluations = () => [
			{ id: 'wrap', label: 'Wrap WETH', ecosystem: 'open-oracle', classification: 'selectable', eligible, enabled, randomAllowed, randomEligible: randomAllowed && eligible, lifecycleEligible: false, candidateCount: eligible ? 1 : 0, blockers: eligible ? [] : ['Insufficient ETH'], prerequisites: [] },
			{ id: 'settle', label: 'Settle report', ecosystem: 'open-oracle', classification: 'lifecycle-obligation', eligible: lifecycleEligible, enabled: true, randomAllowed: false, randomEligible: false, lifecycleEligible, candidateCount: lifecycleEligible ? 1 : 0, blockers: [], prerequisites: [] },
		]
		await withDashboard(
			{
				getConfiguration: () => {
					const current = configuration('revision-1')
					return { ...current, settings: { ...current.settings, strategy: { ...strategy, selectableOperationAllowlist: randomAllowed ? ['wrap'] : [] } } }
				},
				getState: () => state({ wallet: walletAddress, operationEvaluations: evaluations() }),
			},
			'/',
			async (cdp, refresh) => {
				async function capture(name: string) {
					const directory = process.env['CHAOS_QA_SCREENSHOTS']
					if (directory === undefined) return
					const response = await cdp.command('Page.captureScreenshot', { format: 'png', captureBeyondViewport: false })
					const data = typeof response === 'object' && response !== null ? Reflect.get(response, 'data') : undefined
					if (typeof data !== 'string') throw new Error('Missing readiness screenshot')
					await Bun.write(`${directory}/${name}.png`, Buffer.from(data, 'base64'))
				}
				for (const { width, height } of [
					{ width: 1440, height: 900 },
					{ width: 390, height: 844 },
				]) {
					await cdp.command('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 500 })
					randomAllowed = false
					eligible = true
					lifecycleEligible = true
					await cdp.command('Page.navigate', { url: new URL('/', String(await cdp.evaluate('location.origin'))).href })
					await cdp.waitFor("document.querySelector('#coverage-summary')?.textContent.includes('New random work disabled by allowlist')", { message: 'allowlist explanation missing' })
					expect(await cdp.evaluate("document.querySelector('#eligible-count')?.textContent")).toBe('0/0')
					expect(await cdp.evaluate("document.querySelector('#coverage-summary .coverage-card:nth-child(3) strong')?.textContent")).toBe('0/0')
					expect(await cdp.evaluate("document.querySelector('#coverage-summary')?.textContent")).toContain('Lifecycle ready: 1')
					await cdp.evaluate("document.querySelector('#coverage-summary').scrollIntoView({block: 'center'})")
					await capture(`readiness-blocked-${width}`)
					randomAllowed = true
					await refresh()
					await cdp.waitFor("document.querySelector('#coverage-summary')?.textContent.includes('Random work: ready for selection')", { message: 'random readiness missing' })
					expect(await cdp.evaluate("document.querySelector('#eligible-count')?.textContent")).toBe('1/1')
					expect(await cdp.evaluate("document.querySelector('#coverage-summary .coverage-card:nth-child(3) strong')?.textContent")).toBe('1/1')
					await capture(`readiness-ready-${width}`)
					enabled = false
					await refresh()
					expect(await cdp.evaluate("document.querySelector('#eligible-count')?.textContent")).toBe('0/1')
					expect(await cdp.evaluate("document.querySelector('#coverage-summary .coverage-card:nth-child(3) strong')?.textContent")).toBe('0/1')
					enabled = true
					eligible = false
					await refresh()
					await cdp.waitFor("document.querySelector('#coverage-summary')?.textContent.includes('No selected random work is ready. Follow-up work is ready.')", { message: 'lifecycle explanation missing' })
					expect(await cdp.evaluate("document.querySelector('#eligible-count')?.textContent")).toBe('0/1')
					expect(await cdp.evaluate("document.querySelector('#coverage-summary .coverage-card:nth-child(3) strong')?.textContent")).toBe('0/1')
					await capture(`readiness-lifecycle-${width}`)
					lifecycleEligible = false
					await refresh()
					await cdp.waitFor("document.querySelector('#coverage-summary')?.textContent.includes('No random operation has an eligible plan')", { message: 'empty readiness missing' })
					await capture(`readiness-empty-${width}`)
					randomAllowed = false
					eligible = true
					lifecycleEligible = true
					await cdp.command('Page.navigate', { url: new URL('/catalog', String(await cdp.evaluate('location.origin'))).href })
					await cdp.waitFor("document.querySelector('[data-operation-id=wrap]')?.textContent.includes('Excluded from random selection')", { message: 'catalog exclusion missing' })
					expect(await cdp.evaluate("document.querySelector('[data-operation-id=wrap] .operation-open')?.disabled")).toBe(false)
					await cdp.evaluate("document.querySelector('#catalog-rows details').open = true; document.querySelector('[data-operation-id=wrap]').scrollIntoView({block: 'center'})")
					expect(await cdp.evaluate("document.querySelector('[data-operation-id=wrap] .badge').getBoundingClientRect().height > 0")).toBe(true)
					expect(await cdp.evaluate("document.querySelector('[data-selection-toggle=wrap]')?.checked")).toBe(false)
					await capture(`catalog-excluded-${width}`)
					expect(await cdp.evaluate('document.documentElement.scrollWidth > innerWidth')).toBe(false)
					await cdp.evaluate("const blockedFilter = document.querySelector('#catalog-eligibility-filter'); blockedFilter.value = 'blocked'; blockedFilter.dispatchEvent(new Event('change', {bubbles: true}))")
					expect(await cdp.evaluate("document.querySelectorAll('#catalog-rows tr').length")).toBe(0)
					lifecycleEligible = false
					await refresh()
					expect(await cdp.evaluate("[...document.querySelectorAll('#catalog-rows tr')].map(row => row.dataset.operationId).filter(Boolean)")).toEqual(['settle'])
					lifecycleEligible = true
					await refresh()
					await cdp.evaluate("const readyFilter = document.querySelector('#catalog-eligibility-filter'); readyFilter.value = 'eligible'; readyFilter.dispatchEvent(new Event('change', {bubbles: true}))")
					expect(await cdp.evaluate("document.querySelectorAll('#catalog-rows tr').length")).toBe(0)
					await cdp.evaluate("const filter = document.querySelector('#catalog-eligibility-filter'); filter.value = 'random-excluded'; filter.dispatchEvent(new Event('change', {bubbles: true}))")
					expect(await cdp.evaluate("[...document.querySelectorAll('#catalog-rows tr')].map(row => row.dataset.operationId).filter(Boolean)")).toEqual(['wrap'])
				}
				expect(cdp.issues.filter(issue => issue.kind === 'console-error' || issue.kind === 'pageerror')).toEqual([])
			},
		)
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 30_000,
)

browserTest(
	'names pool and pair lifecycle states in the ecosystem topology',
	async () => {
		await withDashboard({ getState: () => state({ topology: { anchorBlock: '123', complete: true, universes: [], pools: [{ address: walletAddress, universeId: '0', systemState: 1 }], reports: [], auctions: [], pairs: [{ address: walletAddress, universeId: '0', status: 6 }] } }) }, '/ecosystem', async cdp => {
			await cdp.waitFor("document.querySelector('#topology-pools')?.textContent?.includes('Pool forked')", { message: 'pool lifecycle label did not render' })
			expect(await cdp.evaluate("document.querySelector('#topology-pairs')?.textContent?.includes('Uninitialized')")).toBe(true)
			for (const [width, height] of [
				[1440, 900],
				[390, 844],
			] as const) {
				await cdp.command('Emulation.setDeviceMetricsOverride', { width, height, deviceScaleFactor: 1, mobile: width < 600 })
				expect(await cdp.evaluate('document.body.scrollWidth <= document.documentElement.clientWidth')).toBe(true)
				const screenshots = process.env['CHAOS_QA_SCREENSHOTS']
				if (screenshots !== undefined)
					for (const id of ['topology-pools', 'topology-pairs']) {
						await cdp.evaluate(`document.getElementById('${id}')?.scrollIntoView({ block: 'center' })`)
						await writeViewportScreenshot((method, parameters) => cdp.command(method, parameters), `${screenshots}/ecosystem-${id}-${width}x${height}.png`)
					}
			}
		})
	},
	CHROMIUM_STARTUP_BUDGET_MILLISECONDS + 20_000,
)
