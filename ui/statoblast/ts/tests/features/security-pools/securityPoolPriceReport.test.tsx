import { MAINNET_NETWORK_PROFILE } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { expect, test } from 'bun:test'
import { render } from 'preact'
import { act } from 'preact/test-utils'
import { renderIntoDocument } from '@zoltar/ui-core-shared/tests/testUtils/renderIntoDocument.js'
import { installDomTestLifecycle } from '@zoltar/ui-core-shared/tests/testUtils/domTestLifecycle.js'
import { resetActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { waitFor } from '@zoltar/ui-core-shared/tests/testUtils/queries.js'
import { unscopedTransaction } from '@zoltar/ui-core-shared/transactions/transactionScope.js'
import { SecurityPoolPriceReport } from '@zoltar/ui-statoblast-shared/features/security-pools/components/SecurityPoolPriceReport.js'
import { accountPriceTarget, branchPriceTarget, type SecurityPoolPriceParameters } from '@zoltar/ui-statoblast-shared/features/security-pools/hooks/useSecurityPoolPrice.js'
import * as copy from '@zoltar/ui-statoblast-shared/copy/securityPoolPrice.js'
import { capitalSnapshot, owner, unit } from './capitalFixture.js'
import { priceFeed, priceFixture, priceOracle } from './priceFixture.js'
const lifecycle = installDomTestLifecycle({ afterTest: resetActiveEnvironmentForTesting })

test('the REP price workflow keeps recovery available outside older reports and dates the active report timeline', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'universeId', 0n)
	fixture.values['pendingReportId'] = 9n
	fixture.game.settlementTimestamp = 900n
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='universe' target={accountPriceTarget(capitalSnapshot())} actions={actions} bidder={owner} />)
	lifecycle.trackRendered(view)
	const button = (name: string) => Array.from(view.container.querySelectorAll('button')).find(candidate => candidate.textContent === name)
	await waitFor(() => expect(view.container.textContent).toContain('Report #9'))
	expect(view.container.querySelectorAll('.statoblast-price-progress time')).toHaveLength(2)
	expect(button(copy.recover)?.closest('details')).toBeNull()
	expect(button(copy.recover)?.disabled).toBe(false)
	expect(view.container.querySelectorAll('.statoblast-price-actions > li')).toHaveLength(6)
	expect(button('Refresh report status')).toBeUndefined()
})

test('a forked pool keeps an older report ID entered before the first authenticated read', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'universeId', 0n)
	fixture.values['pendingReportId'] = 0n
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const report = (ready: boolean) => <SecurityPoolPriceReport returnFundsOnly scope='universe' target={ready ? accountPriceTarget(capitalSnapshot()) : undefined} actions={actions} bidder={owner} />
	const view = lifecycle.trackRendered(await renderIntoDocument(report(false)))
	const field = [...view.container.querySelectorAll('input')].find(input => input.labels?.[0]?.textContent === copy.reportId)
	if (field === undefined) throw new Error('Missing report ID field')
	await act(() => {
		field.value = '9'
		field.dispatchEvent(new Event('input', { bubbles: true }))
	})
	await act(() => render(report(true), view.container))
	await waitFor(() => expect(view.container.textContent).toContain('Report #9'))
	expect(field.value).toBe('9')
})
test('branch report keeps preparation, wrap, editable approvals and recovery controls visible in fixed order', async () => {
	const fixture = priceFixture()
	const fork = await fixture.fork()
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='branch' target={undefined} actions={actions} />)
	lifecycle.trackRendered(view)
	const labels = () => Array.from(view.container.querySelectorAll('button')).map(button => button.textContent ?? '')
	const initial = labels()
	const originalButtons = Array.from(view.container.querySelectorAll('button'))
	for (const name of ['Prepare price feed', 'Approve Collateral', 'Approve REP', 'Report branch price', 'Settle price report', 'Recover settled report', 'Return released Collateral', 'Return released REP']) expect(initial.some(label => label.includes(name))).toBe(true)
	expect(Array.from(view.container.querySelectorAll('button')).filter(button => !button.disabled)).toHaveLength(0)
	await act(() => render(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} />, view.container))
	await waitFor(() => expect(view.container.textContent).toContain('already prepared'))
	const afterPrepare = Array.from(view.container.querySelectorAll('button')).filter(button => button.textContent !== 'Wrap ETH for report')
	expect(afterPrepare).toEqual(originalButtons)
	expect(originalButtons[0]?.textContent).toBe(copy.preparedStep)
	expect(originalButtons[0]?.disabled).toBe(true)
	expect(view.container.querySelectorAll('.card .card')).toHaveLength(0)
	const input = Array.from(view.container.querySelectorAll('input')).find(input => input.closest('.field')?.querySelector('label')?.textContent?.includes('REP price (REP per'))
	if (input === undefined) throw new Error('Missing REP price input')
	await act(() => {
		input.value = '2'
		input.dispatchEvent(new Event('input', { bubbles: true }))
	})
	await waitFor(() => expect(Array.from(view.container.querySelectorAll('button')).find(button => button.textContent === 'Wrap ETH for report')?.disabled).toBe(false))
	for (const button of Array.from(view.container.querySelectorAll('button'))) expect(button.textContent === 'Wrap ETH for report' || originalButtons.includes(button)).toBe(true)
	const requestButton = Array.from(view.container.querySelectorAll('button')).find(button => button.textContent === 'Report branch price')
	expect(requestButton?.disabled).toBe(true)
	expect(view.container.textContent).toContain('Insufficient collateral to fund the report.')
	await act(() => render(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={{ ...actions, busy: 'wrapSecurityPoolPrice' }} />, view.container))
	expect(view.container.textContent).toContain('Wrapping ETH…')
	expect(view.container.querySelectorAll('button').length).toBe(initial.length + 1)
})

test('an unreported feed has no accepted price until its first accepted settlement', async () => {
	const fixture = priceFixture()
	fixture.values['lastPrice'] = 0n
	fixture.values['lastSettlementTimestamp'] = 0n
	const fork = await fixture.fork()
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	let refresh: (() => Promise<unknown>) | undefined
	const view = await renderIntoDocument(
		<SecurityPoolPriceReport
			scope='branch'
			target={branchPriceTarget(fork)}
			actions={actions}
			registerPageRefresh={refreshPage => {
				refresh = refreshPage
				return () => {
					refresh = undefined
				}
			}}
		/>,
	)
	lifecycle.trackRendered(view)
	const acceptedPrice = () =>
		Array.from(view.container.querySelectorAll('.metric-label'))
			.find(label => label.textContent === 'Last accepted price (REP per WETH)')
			?.parentElement?.querySelector('.metric-field-value')?.textContent
	await waitFor(() => expect(view.container.textContent).toContain('already prepared'))
	expect(acceptedPrice()).toBe('—')
	fixture.values['lastPrice'] = 3n * 10n ** 18n
	fixture.values['lastSettlementTimestamp'] = 900n
	if (refresh === undefined) throw new Error('Missing report refresh action')
	const refreshReport = refresh
	let completed: Promise<unknown> | undefined
	await act(() => {
		completed = refreshReport()
	})
	await waitFor(() => expect(acceptedPrice()).toBe('3.00'))
	await completed
})

test('six-decimal reports label the released collateral accurately and omit native wrapping', async () => {
	const fixture = priceFixture()
	fixture.values['collateralToken'] = MAINNET_NETWORK_PROFILE.usdcAddress
	fixture.values['minimumToken1ReportAttoEth'] = 2_000_000n
	fixture.values['lastPrice'] = 10n ** 30n
	fixture.values['pendingReportId'] = 9n
	fixture.game.token1 = MAINNET_NETWORK_PROFILE.usdcAddress
	fixture.game.currentAmount1 = 2_000_000n
	fixture.set(priceOracle, 'tokenHolder', 2_000_001n)
	const fork = await fixture.fork()
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} />)
	lifecycle.trackRendered(view)
	await waitFor(() => expect(view.container.textContent).toContain(copy.releasedToken('USDC')))
	expect(view.container.textContent).toContain('REP price (REP per USDC)')
	expect(view.container.textContent).toContain('Last accepted price (REP per USDC)')
	const credit = Array.from(view.container.querySelectorAll('.metric-label')).find(label => label.textContent === copy.releasedToken('USDC'))?.parentElement
	await waitFor(() => expect(credit?.textContent).toContain('2.00 USDC'))
	const button = (name: string) => Array.from(view.container.querySelectorAll('button')).find(candidate => candidate.textContent === name)
	expect(button('Return released USDC')?.disabled).toBe(false)
	expect(button('Return released REP')?.disabled).toBe(false)
	expect(view.container.textContent).not.toContain('ETH to wrap')
	expect(view.container.textContent).not.toContain('Wrap ETH for report')
	expect(view.container.textContent).not.toContain(copy.releasedToken('WETH'))
	expect(view.container.textContent).toContain(copy.scopes.branch.releasedRep)
})

test('the wallet’s OpenOracle balance is returnable per token while its report is still pending', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'universeId', 0n)
	fixture.values['pendingReportId'] = 9n
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const report = (snapshot: ReturnType<typeof capitalSnapshot>) => <SecurityPoolPriceReport scope='universe' target={accountPriceTarget(snapshot)} actions={actions} bidder={owner} />
	const view = lifecycle.trackRendered(await renderIntoDocument(report(capitalSnapshot())))
	const button = (name: string) => Array.from(view.container.querySelectorAll('button')).find(candidate => candidate.textContent === name)
	const balanceSection = () => Array.from(view.container.querySelectorAll('section')).find(section => section.querySelector('h2, h3, h4')?.textContent === copy.openOracleBalance)
	await waitFor(() => expect(button(copy.withdrawToken('WETH'))?.disabled).toBe(false))
	// Recovery waits for settlement, but the balance does not.
	await waitFor(() => expect(view.container.textContent).toContain('Report #9'))
	expect(view.container.textContent).toContain(copy.notSettled)
	expect(button(copy.withdrawToken('REP'))?.disabled).toBe(false)
	expect(button(copy.withdrawToken('WETH'))?.closest('details')).toBeNull()
	expect(balanceSection()?.textContent).toContain(copy.releasedToken('WETH'))
	expect(balanceSection()?.textContent).toContain(copy.scopes.universe.releasedRep)
	expect(view.container.querySelector('.statoblast-price-progress')?.querySelectorAll('li')).toHaveLength(3)
	expect(view.container.textContent).not.toContain('Funds returned')
	// Older reports keep recovery by report ID and hold no withdrawal controls.
	const older = Array.from(view.container.querySelectorAll('details')).find(details => details.querySelector('summary')?.textContent === copy.olderReports)
	expect(older?.querySelectorAll('button')).toHaveLength(0)
	expect(older?.textContent).toContain(copy.latestReportHint)

	// Each return lands in a new block, which the balance reloads.
	fixture.setHoldings(1n, 4n * unit + 1n)
	await act(() => render(report(capitalSnapshot({ blockNumber: 11n, blockHash: `0x${'11'.repeat(32)}` })), view.container))
	await waitFor(() => expect(view.container.textContent).toContain(copy.noTokenFunding('WETH')))
	expect(button(copy.withdrawToken('WETH'))?.disabled).toBe(true)
	expect(button(copy.withdrawToken('REP'))?.disabled).toBe(false)
	expect(balanceSection()).toBeDefined()
})

async function renderReportWithPrice(fixture: ReturnType<typeof priceFixture>, price: string, referencePrice?: bigint) {
	const fork = await fixture.fork()
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} referencePrice={referencePrice} />)
	lifecycle.trackRendered(view)
	await waitFor(() => expect(view.container.textContent).toContain('already prepared'))
	const input = Array.from(view.container.querySelectorAll('input')).find(input => input.closest('.field')?.querySelector('label')?.textContent?.includes('REP price (REP per'))
	if (input === undefined) throw new Error('Missing REP price input')
	await act(() => {
		input.value = price
		input.dispatchEvent(new Event('input', { bubbles: true }))
	})
	return view
}

test('a price far from the feed price warns before any funds move and leaves the request available', async () => {
	const fixture = priceFixture()
	fixture.values['lastPrice'] = 300n * 10n ** 18n
	fixture.values['lastSettlementTimestamp'] = 1n
	const view = await renderReportWithPrice(fixture, '0.0033')
	await waitFor(() => expect(view.container.textContent?.replaceAll('\u00a0', ' ')).toContain('This looks inverted (WETH per REP). Enter REP per WETH; the last accepted price is 300.00 REP per WETH.'))
	expect(view.container.querySelector('.initial-price-input [aria-live="polite"]')?.textContent).toContain('looks inverted')
	const describedBy = view.container.querySelector('.initial-price-input input')?.getAttribute('aria-describedby') ?? ''
	expect(
		describedBy
			.split(' ')
			.map(id => document.getElementById(id)?.textContent ?? '')
			.join(' '),
	).toContain('looks inverted')
	expect(Array.from(view.container.querySelectorAll('button')).find(button => button.textContent === 'Wrap ETH for report')?.disabled).toBe(false)
})

test('a new branch feed compares against the security pool price until it has its own', async () => {
	const fixture = priceFixture()
	fixture.values['lastPrice'] = 0n
	fixture.values['lastSettlementTimestamp'] = 0n
	const view = await renderReportWithPrice(fixture, '3000', 300n * 10n ** 18n)
	await waitFor(() => expect(view.container.textContent?.replaceAll('\u00a0', ' ')).toContain('More than double the last accepted price of 300.00 REP per WETH.'))
})

test('a price with no reference to compare against shows no warning', async () => {
	const fixture = priceFixture()
	fixture.values['lastPrice'] = 0n
	fixture.values['lastSettlementTimestamp'] = 0n
	const view = await renderReportWithPrice(fixture, '3000')
	expect(view.container.textContent).not.toContain('last accepted price of')
})

test('a branch reload keeps comparing against the feed price, never the security pool price', async () => {
	const fixture = priceFixture()
	fixture.values['lastPrice'] = 900n * 10n ** 18n
	fixture.values['lastSettlementTimestamp'] = 1n
	const fork = await fixture.fork()
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const referencePrice = 300n * 10n ** 18n
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} referencePrice={referencePrice} />)
	lifecycle.trackRendered(view)
	await waitFor(() => expect(view.container.textContent).toContain('already prepared'))
	const input = Array.from(view.container.querySelectorAll('input')).find(input => input.closest('.field')?.querySelector('label')?.textContent?.includes('REP price (REP per'))
	if (input === undefined) throw new Error('Missing REP price input')
	const propose = async (price: string) => {
		await act(() => {
			input.value = price
			input.dispatchEvent(new Event('input', { bubbles: true }))
		})
	}
	const warning = () => view.container.querySelector('.initial-price-input [aria-live="polite"]')?.textContent?.replaceAll('\u00a0', ' ')
	// 850 is fine against the feed but more than double the security pool price.
	await propose('850')
	expect(warning()).toBe('')
	await act(() => render(<SecurityPoolPriceReport scope='branch' target={undefined} actions={actions} referencePrice={referencePrice} />, view.container))
	expect(warning()).toBe('')
	await act(() => render(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} referencePrice={referencePrice} />, view.container))
	await waitFor(() => expect(view.container.textContent).toContain('already prepared'))
	// 3000 warns against the feed, and that warning must survive the reload unchanged.
	await propose('3000')
	const feedWarning = 'More than double the last accepted price of 900.00 REP per WETH. Check the price before sending.'
	expect(warning()).toBe(feedWarning)
	await act(() => render(<SecurityPoolPriceReport scope='branch' target={undefined} actions={actions} referencePrice={referencePrice} />, view.container))
	expect(warning()).toBe(feedWarning)
})

test('the universe report has no feed preparation, branch deadline or branch wording', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'universeId', 0n)
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='universe' target={accountPriceTarget(capitalSnapshot())} actions={actions} bidder={owner} />)
	lifecycle.trackRendered(view)
	// The funding guard replaces the loading reason once the feed has loaded.
	await waitFor(() => expect(view.container.textContent).toContain(copy.priceInvalid))
	expect(view.container.textContent).toContain(copy.pricePage)
	const labels = Array.from(view.container.querySelectorAll('button')).map(button => button.textContent ?? '')
	expect(labels).toContain(copy.scopes.universe.request)
	expect(labels).not.toContain(copy.prepare)
	const metrics = Array.from(view.container.querySelectorAll('.metric-label')).map(label => label.textContent)
	expect(view.container.textContent).toContain(copy.acceptedPrice)
	expect(metrics).not.toContain(copy.reportingDeadline)
	expect(view.container.textContent).toContain(copy.validUntil)
	expect(view.container.textContent).not.toMatch(/branch/i)
})

test('a pending universe request leaves the branch report on the same page idle', async () => {
	const fixture = priceFixture()
	const fork = await fixture.fork()
	// The universe report's request ID; the branch report keeps the unsuffixed one.
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: 'requestSecurityPoolPrice:universe', ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(
		<>
			<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} />
			<SecurityPoolPriceReport scope='universe' target={accountPriceTarget(capitalSnapshot())} actions={actions} bidder={owner} />
		</>,
	)
	lifecycle.trackRendered(view)
	const labels = Array.from(view.container.querySelectorAll('button')).map(button => button.textContent)
	expect(labels).toContain(copy.scopes.universe.requesting)
	expect(labels).toContain(copy.scopes.branch.request)
	expect(labels).not.toContain(copy.scopes.branch.requesting)
})

test('a custom approval amount survives block reloads and a folded report', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'universeId', 0n)
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const account = capitalSnapshot()
	const target = accountPriceTarget(account)
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='universe' target={target} actions={actions} bidder={owner} />)
	lifecycle.trackRendered(view)
	await waitFor(() => expect(view.container.textContent).toContain(copy.priceInvalid))
	const approval = () =>
		Array.from(view.container.querySelectorAll('.approval-amount-field'))
			.find(field => field.querySelector('.approval-amount-label')?.textContent === 'WETH approval amount')
			?.querySelector('input')
	await act(() => {
		const input = approval()
		if (input === undefined || input === null) throw new Error('Missing WETH approval amount')
		input.value = '7'
		input.dispatchEvent(new Event('input', { bubbles: true }))
	})
	// Each block reloads the feed under a new block hash; folding removes the target.
	await act(() => render(<SecurityPoolPriceReport scope='universe' target={accountPriceTarget({ ...account, blockHash: `0x${'12'.repeat(32)}` })} actions={actions} bidder={owner} />, view.container))
	expect(approval()?.value).toBe('7')
	await act(() => render(<SecurityPoolPriceReport scope='universe' target={undefined} actions={actions} bidder={owner} />, view.container))
	expect(approval()?.value).toBe('7')
	await act(() => render(<SecurityPoolPriceReport scope='universe' target={target} actions={actions} bidder={owner} />, view.container))
	await waitFor(() => expect(view.container.textContent).toContain(copy.priceInvalid))
	expect(approval()?.value).toBe('7')
})

test('report bounty displays the payable next-block budget (#1695)', async () => {
	const fixture = priceFixture()
	fixture.setBaseFee(1_000_000_000n)
	const fork = await fixture.fork()
	const actions: SecurityPoolPriceParameters['actions'] = { scope: unscopedTransaction, busy: undefined, ownerReason: undefined, runSecurityPoolAction: async () => undefined }
	const view = await renderIntoDocument(<SecurityPoolPriceReport scope='branch' target={branchPriceTarget(fork)} actions={actions} />)
	lifecycle.trackRendered(view)
	await waitFor(() => expect(view.container.textContent).toContain('already prepared'))
	const bounty = view.container.querySelector('.statoblast-price-bounty')
	expect(bounty?.querySelector('dt')?.textContent).toBe(copy.bountyPaidByYou)
	expect(bounty?.querySelector('dd .currency-value')?.getAttribute('title')).toContain('0.175825874625000101')
})
