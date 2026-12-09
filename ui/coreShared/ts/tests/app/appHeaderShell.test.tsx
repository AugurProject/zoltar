/// <reference types="bun-types" />

import { describe, expect, mock, test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import { render } from 'preact'
import { act } from 'preact/test-utils'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { HeaderToolbar } from '../../components/HeaderToolbar.js'
import { AppHeaderShell } from '../../app/components/AppHeaderShell.js'
import { ProtocolAppFrame } from '../../app/components/ProtocolAppFrame.js'
import { mountApp } from '../../app/appRoot.js'
import type { SimulationController } from '../../simulation/controller.js'

import { fireEvent, waitFor, within } from '../testUtils/queries'
import { installDomEnvironment } from '../testUtils/domEnvironment.js'
import { installTestRouting } from '../testUtils/testRouting.js'
import { renderIntoDocument } from '../testUtils/renderIntoDocument.js'

function createSimulationController(): SimulationController {
	const selectedAccount = '0x00000000000000000000000000000000000000a1' as Address
	return {
		accounts: [selectedAccount],
		advanceTime: async () => undefined,
		bootstrapError: undefined,
		bootstrapLabel: undefined,
		bootstrapProgress: undefined,
		bootstrapWarning: undefined,
		blockCountSinceReset: 0n,
		currentScenario: 'baseline',
		currentTimestamp: 1n,
		dispose: async () => undefined,
		exportState: async () => '{}',
		isActive: true,
		isBootstrapped: true,
		isBootstrapping: false,
		advanceBlock: async () => undefined,
		mintRep: async () => undefined,
		queryDelayMilliseconds: 0,
		repPerEthPrice: 10n ** 18n,
		repPerUsdcPrice: 10n ** 6n,
		reset: async () => undefined,
		selectAccount: async () => undefined,
		selectedAccount,
		setQueryDelayMilliseconds: async () => undefined,
		setRepPerEthPrice: async () => undefined,
		setRepPerUsdcPrice: async () => undefined,
		setTransactionDelayMilliseconds: async () => undefined,
		setWalletMode: async () => undefined,
		walletMode: 'connected',
		simulationSource: {
			kind: 'scenario',
			scenario: 'baseline',
		},
		subscribe: () => () => undefined,
		transactionCountSinceReset: 0n,
		transactionDelayMilliseconds: 0,
		waitUntilReady: async () => undefined,
	}
}

describe('AppHeaderShell', () => {
	test('always shows a skip link and focuses app content without changing the hash', async () => {
		installTestRouting()
		const domEnvironment = installDomEnvironment('http://localhost/#/zoltar?simulate=1')
		const appContent = document.createElement('main')
		appContent.id = 'app-content'
		appContent.tabIndex = -1
		document.body.appendChild(appContent)

		const overview = <div>Overview</div>
		const tabNavigation = { onRouteChange: () => undefined, route: 'zoltar', tabs: [{ hash: '#/zoltar', label: 'Zoltar', route: 'zoltar' }] }
		const onRefresh = mock(async () => undefined)
		const withoutSimulation = await renderIntoDocument(<AppHeaderShell renderOverview={({ navigation, settingsMenu }) => <HeaderToolbar brand='App' controls={overview} navigation={navigation} settings={settingsMenu} />} simulationController={undefined} tabNavigation={tabNavigation} onRefresh={onRefresh} />)

		try {
			const skipLink = within(withoutSimulation.container).getByRole('button', { name: 'Skip to main content' })
			fireEvent.click(skipLink)
			expect(document.activeElement).toBe(appContent)
		} finally {
			await withoutSimulation.cleanup()
		}

		const beforeHash = domEnvironment.window.location.hash
		const withSimulation = await renderIntoDocument(
			<AppHeaderShell renderOverview={({ navigation, settingsMenu }) => <HeaderToolbar brand='App' controls={overview} navigation={navigation} settings={settingsMenu} />} simulationController={createSimulationController()} tabNavigation={tabNavigation} onRefresh={onRefresh} />,
		)

		try {
			const skipLink = within(withSimulation.container).getByRole('button', { name: 'Skip to main content' })
			fireEvent.click(skipLink)

			expect(document.activeElement).toBe(appContent)
			expect(domEnvironment.window.location.hash).toBe(beforeHash)
		} finally {
			await withSimulation.cleanup()
			appContent.remove()
			domEnvironment.cleanup()
		}
	})

	test('renders secondary views only while the current route is a primary tab', async () => {
		installTestRouting()
		const domEnvironment = installDomEnvironment('http://localhost/#/zoltar')
		const tabs = [
			{ hash: '#/deploy', label: 'Deploy', route: 'deploy' },
			{ hash: '#/zoltar', label: 'Zoltar', route: 'zoltar' },
		]
		const secondaryNavigation = { ariaLabel: 'Zoltar views', onChange: () => undefined, options: [{ href: '#/zoltar?zoltarView=questions', label: 'Browse questions', value: 'questions' }], value: 'questions' }
		for (const [route, expectSecondary] of [
			['zoltar', true],
			['deploy', true],
			['not-found', false],
		] as const) {
			const rendered = await renderIntoDocument(
				<AppHeaderShell
					renderOverview={({ navigation, settingsMenu }) => <HeaderToolbar brand='App' controls={<div>Overview</div>} navigation={navigation} settings={settingsMenu} />}
					secondaryNavigation={secondaryNavigation}
					simulationController={undefined}
					tabNavigation={{ onRouteChange: () => undefined, route, tabs }}
					onRefresh={async () => undefined}
				/>,
			)
			try {
				expect(within(rendered.container).queryByRole('navigation', { name: 'Zoltar views' }) !== null).toBe(expectSecondary)
			} finally {
				await rendered.cleanup()
			}
		}
		domEnvironment.cleanup()
	})

	test("promotes a single section's views into the top bar instead of stacking a second tab row", async () => {
		installTestRouting()
		const domEnvironment = installDomEnvironment('http://localhost/#/zoltar')
		const secondaryNavigation = {
			ariaLabel: 'Zoltar views',
			onChange: () => undefined,
			options: [
				{ href: '#/zoltar?zoltarView=questions', label: 'Browse questions', value: 'questions' },
				{ href: '#/zoltar?zoltarView=create', label: 'Create question', value: 'create' },
			],
			value: 'questions',
		}
		const singleTab = await renderIntoDocument(
			<AppHeaderShell
				renderOverview={({ navigation, settingsMenu }) => <HeaderToolbar brand='App' controls={<div>Overview</div>} navigation={navigation} settings={settingsMenu} />}
				secondaryNavigation={secondaryNavigation}
				simulationController={undefined}
				tabNavigation={{ onRouteChange: () => undefined, route: 'zoltar', showProtocolGuide: false, tabs: [{ hash: '#/zoltar', label: 'Zoltar', route: 'zoltar' }] }}
				onRefresh={async () => undefined}
			/>,
		)
		try {
			const navigation = within(singleTab.container).getByRole('navigation', { name: 'Zoltar views' })
			expect(navigation.closest('.header-toolbar-navigation')).not.toBeNull()
			expect(within(navigation).getByRole('link', { name: 'Browse questions' }).getAttribute('aria-current')).toBe('page')
			expect(singleTab.container.querySelector('.route-subnav-region')).toBeNull()
			expect(within(singleTab.container).queryByRole('navigation', { name: 'Application sections' })).toBeNull()
		} finally {
			await singleTab.cleanup()
			domEnvironment.cleanup()
		}
	})

	test('keeps primary sections in the top bar, section views in one segmented row, and the guide in settings', async () => {
		installTestRouting()
		const domEnvironment = installDomEnvironment('http://localhost/#/security-pools')
		const secondaryNavigation = { ariaLabel: 'Question ledgers views', onChange: () => undefined, options: [{ href: '#/security-pools', label: 'Browse questions', value: 'browse' }], value: 'browse' }
		const withGuide = await renderIntoDocument(
			<AppHeaderShell
				renderOverview={({ navigation, settingsMenu }) => <HeaderToolbar brand='App' controls={<div>Overview</div>} navigation={navigation} settings={settingsMenu} />}
				secondaryNavigation={secondaryNavigation}
				simulationController={undefined}
				tabNavigation={{
					onRouteChange: () => undefined,
					route: 'security-pools',
					tabs: [
						{ hash: '#/security-pools', label: 'Question ledgers', route: 'security-pools' },
						{ hash: '#/open-oracle', label: 'OpenOracle', route: 'open-oracle' },
					],
				}}
				onRefresh={async () => undefined}
			/>,
		)
		try {
			const queries = within(withGuide.container)
			expect(queries.getByRole('navigation', { name: 'Application sections' }).closest('.header-toolbar-navigation')).not.toBeNull()
			const views = queries.getByRole('navigation', { name: 'Question ledgers views' })
			expect(views.closest('.app-chrome')).toBeNull()
			expect(views.querySelector('.view-tabs.segmented')).not.toBeNull()
			expect(queries.queryByRole('link', { name: 'Protocol guide' })).toBeNull()
			fireEvent.click(queries.getByRole('button', { name: 'Settings' }))
			expect(
				within(queries.getByRole('dialog', { name: 'Application settings' }))
					.getByRole('link', { name: 'Protocol guide' })
					.getAttribute('href'),
			).toBe('https://augurproject.github.io/statoblast/docs/documentation.html')
		} finally {
			await withGuide.cleanup()
			domEnvironment.cleanup()
		}
	})

	test('supports a custom main-content target', async () => {
		const domEnvironment = installDomEnvironment('http://localhost/#/markets')
		const appContent = document.createElement('main')
		appContent.id = 'main-content'
		document.body.appendChild(appContent)
		const rendered = await renderIntoDocument(<AppHeaderShell mainElementId='main-content' renderOverview={() => <header>Trading navigation</header>} simulationController={undefined} onRefresh={async () => undefined} />)

		try {
			expect(rendered.container.textContent).toContain('Trading navigation')
			fireEvent.click(within(rendered.container).getByRole('button', { name: 'Skip to main content' }))
			expect(document.activeElement).toBe(appContent)
		} finally {
			await rendered.cleanup()
			appContent.remove()
			domEnvironment.cleanup()
		}
	})

	test('moves focus into settings and restores it when Escape closes the dialog', async () => {
		const domEnvironment = installDomEnvironment('http://localhost/#/markets')
		const rendered = await renderIntoDocument(<AppHeaderShell renderOverview={({ navigation, settingsMenu }) => <HeaderToolbar brand='App' controls={<div>Overview</div>} navigation={navigation} settings={settingsMenu} />} simulationController={undefined} onRefresh={async () => undefined} />)
		try {
			const settingsButton = within(rendered.container).getByRole('button', { name: 'Settings' })
			fireEvent.click(settingsButton)
			const networkSelect = within(rendered.container).getByRole('combobox', { name: 'RPC network' })
			await waitFor(() => expect(document.activeElement).toBe(networkSelect))
			fireEvent.keyDown(document, { key: 'Escape' })
			await waitFor(() => expect(within(rendered.container).queryByRole('dialog')).toBeNull())
			expect(document.activeElement).toBe(settingsButton)
		} finally {
			await rendered.cleanup()
			domEnvironment.cleanup()
		}
	})

	test('puts wallet details first in the settings menu, before the application content', async () => {
		const domEnvironment = installDomEnvironment('http://localhost/#/markets')
		const rendered = await renderIntoDocument(
			<AppHeaderShell
				renderOverview={({ navigation, renderSettingsMenu }) => <HeaderToolbar brand='App' controls={<div>Overview</div>} navigation={navigation} settings={renderSettingsMenu(<section className='test-wallet-details'>Wallet details</section>)} />}
				settingsContent={<div className='test-app-status'>Refresh</div>}
				simulationController={undefined}
				onRefresh={async () => undefined}
			/>,
		)
		try {
			fireEvent.click(within(rendered.container).getByRole('button', { name: 'Settings' }))
			const dialog = within(rendered.container).getByRole('dialog')
			const wallet = dialog.querySelector('.test-wallet-details')
			const status = dialog.querySelector('.test-app-status')
			if (wallet === null || status === null) throw new Error('Expected wallet details and application content in the settings menu')
			expect(dialog.firstElementChild).toBe(wallet)
			expect(wallet.compareDocumentPosition(status) & Node.DOCUMENT_POSITION_FOLLOWING).toBeTruthy()
		} finally {
			await rendered.cleanup()
			domEnvironment.cleanup()
		}
	})
})

describe('ProtocolAppFrame', () => {
	test("replaces every app's static loading placeholder when the application frame mounts", async () => {
		// mountApp removes the placeholder only when it is the page's top-level frame; any other markup would leave "Loading…" on the page.
		const repositoryRoot = join(import.meta.dir, '..', '..', '..', '..', '..')
		for (const page of ['ui/zoltar/index.html', 'ui/statoblast/index.html', 'ui/trading/index.html', 'ui/openoracle/index.html', 'tooling/ui/index.production.html']) {
			const placeholder = /<body[^>]*>[\s\S]*?(<div class="app-frame">[\s\S]*?<\/div>)/.exec(readFileSync(join(repositoryRoot, page), 'utf8'))?.[1]
			if (placeholder === undefined) throw new Error(`Missing the loading placeholder in ${page}`)
			const domEnvironment = installDomEnvironment('http://localhost/?genesis=yes#/zoltar')
			try {
				document.body.innerHTML = placeholder
				await act(async () => {
					await mountApp({
						applicationTitle: 'Zoltar',
						initialize: async () => undefined,
						root: () => (
							<ProtocolAppFrame accountAddress={undefined} currentBlockNumber={undefined} currentTimestamp={undefined} header={<div>Header</div>} heading={<h1>Page</h1>} notices={undefined} routeContentDisabled={false} transactionRouteKey='zoltar'>
								<p>Content</p>
							</ProtocolAppFrame>
						),
					})
				})
				expect(document.querySelectorAll('.app-frame')).toHaveLength(1)
				expect(document.querySelectorAll('main')).toHaveLength(1)
				expect(document.body.textContent).not.toMatch(/Loading/)
				expect(document.body.textContent).toContain('Content')
			} finally {
				await act(() => render(null, document.body))
				domEnvironment.cleanup()
			}
		}
	})

	test('puts the chrome in the banner landmark, notices below it, and the page heading at the start of the main content', async () => {
		const domEnvironment = installDomEnvironment('http://localhost/#/zoltar')
		const rendered = await renderIntoDocument(
			<ProtocolAppFrame accountAddress={undefined} currentBlockNumber={undefined} currentTimestamp={undefined} header={<div id='frame-header'>Header</div>} heading={<h1 id='frame-heading'>Page</h1>} notices={<div id='frame-notices'>Notices</div>} routeContentDisabled={false} transactionRouteKey='zoltar'>
				<p id='frame-content'>Content</p>
			</ProtocolAppFrame>,
		)
		try {
			const banners = rendered.container.querySelectorAll('header')
			const mains = rendered.container.querySelectorAll('main')
			const banner = banners[0]
			const main = mains[0]
			if (banners.length !== 1 || mains.length !== 1 || banner === undefined || main === undefined) throw new Error('Expected one banner and one main landmark')
			// The chrome is a top-level header (the banner landmark) beside main, never nested inside it.
			expect(banner.parentElement).toBe(main.parentElement)
			expect(banner.nextElementSibling).toBe(main)
			expect(Array.from(banner.children, child => child.id)).toEqual(['frame-header'])
			// A notice appearing or clearing must not move the header's controls, so notices follow the header.
			expect(Array.from(main.children, child => child.id)).toEqual(['frame-notices', 'app-content'])
			// Focus moved to the heading on a page change continues into the content with the next Tab.
			const appContent = document.getElementById('app-content')
			expect(appContent?.firstElementChild?.id).toBe('frame-heading')
			expect(appContent?.querySelector('#frame-content')).not.toBeNull()
		} finally {
			await rendered.cleanup()
			domEnvironment.cleanup()
		}
	})
})
