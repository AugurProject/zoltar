import { describe, expect, test } from 'bun:test'
import { createPublicClient, custom, isHex } from '@zoltar/core-shared/evm/ethereum'
import { installActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { createFakeBackend } from '@zoltar/ui-core-shared/tests/testUtils/fakeBackend.js'
import { createDeferred } from '@zoltar/ui-core-shared/tests/testUtils/deferred.js'
import { feeAccountingRpcResult } from '../support/feeAccountingRpc.js'
import { act } from 'preact/test-utils'
import { render } from 'preact'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { installDomTestLifecycle } from '@zoltar/ui-core-shared/tests/testUtils/domTestLifecycle.js'
import { renderIntoDocument } from '@zoltar/ui-core-shared/tests/testUtils/renderIntoDocument.js'
import { fireEvent, waitFor } from '@zoltar/ui-core-shared/tests/testUtils/queries.js'
import { LivePositionControls, type PositionTicket, type TicketBalances, type TicketWallet } from '../../features/LivePositionControls.js'
import { MarketPosition } from '../../features/MarketPosition.js'
import { DEFAULT_TRADE_SETTINGS, type TradeSettings } from '../../lib/tradeSettings.js'
import { liveMarketFixture } from '../support/liveMarketFixture.js'
import { positionTicket } from '../support/positionTicket.js'

const eth = 10n ** 18n
const pool = `0x${'11'.repeat(20)}` as Address
const market = liveMarketFixture({ pool, endTime: 10_000n })
const connectedWallet: TicketWallet = { connected: true, networkMismatchReason: undefined, actionLabel: 'Connect wallet', walletEthAttoEth: eth, walletEthState: 'ready', connect: async () => undefined }
const disconnectedHoldings: TicketBalances = { balances: undefined, balanceState: 'disconnected', balanceError: undefined, retry: async () => undefined }
const readyHoldings: TicketBalances = { balances: { scope: { pool, shareToken: market.shareToken, invalidTokenId: 1n, yesTokenId: 2n, noTokenId: 3n }, yes: 0n, no: 0n, invalid: 0n, lp: 0n }, balanceState: 'ready', balanceError: undefined, retry: async () => undefined }

function buttonNamed(container: ParentNode, name: string) {
	const match = Array.from(container.querySelectorAll('button')).find(candidate => candidate.textContent === name)
	if (match === undefined) throw new Error(`Missing button ${name}`)
	return match
}

describe('trade ticket states', () => {
	let cleanup: (() => Promise<void>) | undefined
	let restoreEnvironment: (() => void) | undefined
	installDomTestLifecycle({
		afterTest: async () => {
			await cleanup?.()
			cleanup = undefined
			restoreEnvironment?.()
			restoreEnvironment = undefined
		},
		url: 'http://localhost/#/market',
	})

	async function renderTicket(ticket: PositionTicket, options: Readonly<{ nowSeconds?: bigint; holdings?: TicketBalances; market?: typeof market; onOpenSettlement?: () => void; onSettingsChange?: (settings: TradeSettings) => void }> = {}) {
		const rendered = await renderIntoDocument(
			<LivePositionControls
				market={options.market ?? market}
				nowSeconds={options.nowSeconds ?? 1n}
				settings={DEFAULT_TRADE_SETTINGS}
				onSettingsChange={options.onSettingsChange}
				ticket={ticket}
				wallet={connectedWallet}
				holdings={options.holdings ?? readyHoldings}
				externallyLocked={false}
				onOpenSettlement={options.onOpenSettlement}
			/>,
		)
		cleanup = rendered.cleanup
		return rendered.container
	}

	test('asks a disconnected visitor to connect instead of showing bare dashes for the position', async () => {
		const rendered = await renderIntoDocument(<MarketPosition market={market} holdings={disconnectedHoldings} wallet={connectedWallet} disabled={false} ownsBalanceError />)
		cleanup = rendered.cleanup
		const position = rendered.container.querySelector('.market-position')
		expect(position?.textContent).toContain('Connect a wallet to see your position')
		expect(position?.querySelector('.market-holdings')).toBeNull()
		expect(position?.textContent).not.toContain('—')
	})

	test('a closed market says trading has ended and points to Settlement', async () => {
		let settlementOpened = 0
		const container = await renderTicket(positionTicket(), { nowSeconds: 20_000n, onOpenSettlement: () => (settlementOpened += 1) })
		const notice = container.querySelector('.trade-ticket-closed')
		expect(notice?.textContent).toContain('Trading has ended for this market.')
		expect(container.textContent).not.toContain('Market closed to new positions.')
		await act(() => buttonNamed(container, 'Open settlement').click())
		expect(settlementOpened).toBe(1)
	})

	test('a buy Max fills the wallet ETH less the gas reserve', async () => {
		const amounts: string[] = []
		const container = await renderTicket(positionTicket({ setAmount: value => amounts.push(value) }))
		expect(container.querySelector('.trade-amount-shortcuts')?.getAttribute('aria-label')).toBe('Buy amount shortcuts')
		await act(() => buttonNamed(container, 'Max').click())
		expect(amounts).toEqual(['0.99'])
	})

	test('buy shortcuts offer 25% and 50% of the spendable ETH beside Max', async () => {
		const amounts: string[] = []
		const container = await renderTicket(positionTicket({ setAmount: value => amounts.push(value) }))
		await act(() => buttonNamed(container, '25%').click())
		await act(() => buttonNamed(container, '50%').click())
		expect(amounts).toEqual(['0.2475', '0.495'])
	})

	test('the outcome buttons carry the price if not Invalid', async () => {
		const container = await renderTicket(positionTicket())
		const picker = container.querySelector('.outcome-picker')
		expect(picker?.getAttribute('aria-label')).toBe('Outcome, with price if not Invalid')
		expect(Array.from(picker?.querySelectorAll('button') ?? []).map(button => button.textContent)).toEqual(['Yes 50.0%', 'No 50.0%'])
		// With no amount entered there is no odds preview, so the caption is what says what the percentages are conditional on.
		expect(container.querySelector('.trade-ticket-switchers')?.textContent).toContain('Price if not Invalid')
	})

	test('switching to Sell selects the outcome the wallet holds', async () => {
		const selections: string[] = []
		const record = { setMode: (mode: string) => selections.push(mode), setSide: (side: string) => selections.push(side) }
		const holdingNo: TicketBalances = { ...readyHoldings, balances: readyHoldings.balances === undefined ? undefined : { ...readyHoldings.balances, no: eth } }
		const container = await renderTicket(positionTicket(record), { holdings: holdingNo })
		await act(() => buttonNamed(container, 'Sell').click())
		expect(selections).toEqual(['exit', 'NO'])
		await cleanup?.()
		selections.length = 0
		// With nothing held on either side, or with the selected outcome held, the side stays.
		const unchanged = await renderTicket(positionTicket(record))
		await act(() => buttonNamed(unchanged, 'Sell').click())
		expect(selections).toEqual(['exit'])
	})

	test('an amount above the wallet balance is explained at the amount field', async () => {
		const container = await renderTicket(positionTicket({ amount: '2' }))
		const input = container.querySelector<HTMLInputElement>('input[name="amount"]')
		expect(input?.getAttribute('aria-invalid')).toBe('true')
		const describedBy = input?.getAttribute('aria-describedby')?.split(' ') ?? []
		expect(describedBy.map(id => container.ownerDocument.getElementById(id)?.textContent)).toContain('Insufficient ETH balance.')
	})

	test('a blocking field error stays visible beside the disabled action', async () => {
		const describedTexts = (container: HTMLElement) => (container.querySelector('.transaction-outcome .tx-action-button')?.getAttribute('aria-describedby')?.split(' ') ?? []).map(id => container.ownerDocument.getElementById(id)?.textContent ?? '')
		const besideAction = (container: HTMLElement) => container.querySelector('.transaction-outcome .tx-action-feedback')?.textContent ?? ''
		const overBalance = await renderTicket(positionTicket({ amount: '2' }))
		expect(besideAction(overBalance)).toContain('Insufficient ETH balance.')
		expect(describedTexts(overBalance).some(text => text.includes('Insufficient ETH balance.'))).toBeTrue()
	})

	test('Enter in the amount field submits only when the trade is ready', async () => {
		let submitted = 0
		const submit = async () => void (submitted += 1)
		const pressEnter = async (container: ParentNode) => {
			const input = container.querySelector('input[name="amount"]')
			if (input === null) throw new Error('Missing amount field')
			await act(() => fireEvent.keyDown(input, { key: 'Enter' }))
		}
		const empty = await renderTicket(positionTicket({ submit }))
		await pressEnter(empty)
		expect(submitted).toBe(0)
		await cleanup?.()
		// A submission in flight disables the button, and Enter with it.
		const submitting = await renderTicket(positionTicket({ amount: '0.5', state: 'submitting', submit }))
		await pressEnter(submitting)
		expect(submitted).toBe(0)
		await cleanup?.()
		const ready = await renderTicket(positionTicket({ amount: '0.5', submit }))
		await pressEnter(ready)
		expect(submitted).toBe(1)
	})

	test('the estimate leads with price, profit, and the resulting holding, and keeps a low price impact in the details', async () => {
		const container = await renderTicket(positionTicket({ amount: '0.5' }))
		const visible = container.querySelector('.transaction-review-details')?.textContent
		for (const phrase of ['Average price', 'Minimum received', 'Yes after trade']) expect(visible).toContain(phrase)
		// The profit is the payout shown beside the shares received less the ETH paid, with the return it makes.
		expect(visible).toMatch(/Profit if the question resolves Yes≈ \+[\d.]+ ETH \(\+[\d.]+%\)/)
		expect(visible).not.toContain('Price impact')
		const details = container.querySelector('.trade-estimate details')?.textContent
		for (const phrase of ['Price impact', 'Nominal LP fee', '0.3% · 0.0015 NO shares', 'you keep their Invalid shares', 'Holding fees reduce collateral payouts']) expect(details).toContain(phrase)
		// The headline states what each resolution pays: the bought outcome, the Invalid shares the buy keeps, and nothing on the other outcome.
		const headline = container.querySelector('.transaction-review-primary')?.textContent
		for (const phrase of ['You receive', 'if the question resolves Yes', 'Invalid insurance', 'if the question resolves Invalid', '0.00 ETH if No']) expect(headline).toContain(phrase)
		expect(container.querySelectorAll('.transaction-review-primary .trade-estimate-value-detail')).toHaveLength(2)
		expect(headline).not.toContain('0 ETH otherwise')
		expect(details).not.toContain('Invalid insurance')
		// The odds preview sits in the estimate, below the amount, so typing never moves the field.
		expect(container.querySelector('.trade-estimate .probability')).not.toBeNull()
		expect(container.querySelector('.position-controls > .probability')).toBeNull()
	})

	test.each([
		{ fee: eth / 10n, feeText: '0.1 ETH (25.06% of the pre-fee amount)', spent: '0.499 ETH', average: '62.74%', budgetAverage: '62.87%' },
		{ fee: eth / 1_000n, feeText: '0.001 ETH (0.2% of the pre-fee amount)', spent: '0.49999 ETH', average: '50.29%', budgetAverage: '50.3%' },
		{ fee: 1_234_567_890_123_456n, feeText: '0.001234567890123456 ETH (0.24% of the pre-fee amount)', spent: '0.499987654321098765 ETH', average: '50.32%', budgetAverage: '50.32%' },
	])('a live buy displays the resolved $feeText and prices only the quoted spend (#1838)', async ({ fee, feeText, spent, average, budgetAverage }) => {
		const quoted = liveMarketFixture({ ...market, requiresMintQuote: true, mintFees: { ...market.mintFees, minimumPurchaseFeeAttoEth: fee, annualFeeBps: 0n, purchaseFeePeriod: 604_800n, feePrincipalAttoEth: eth } })
		const blockReady = createDeferred<undefined>()
		const client = createPublicClient({
			transport: custom({
				async request({ method, params }) {
					if (method === 'eth_getBlockByNumber') {
						await blockReady.promise
						return { number: '0x1', hash: `0x${'01'.repeat(32)}`, timestamp: '0x1', transactions: [] }
					}
					if (method !== 'eth_call' || !Array.isArray(params)) throw new Error(`Unexpected RPC ${method}`)
					const call: unknown = params[0]
					if (typeof call !== 'object' || call === null || !('data' in call) || typeof call.data !== 'string' || !isHex(call.data)) throw new Error('Missing call data')
					const result = feeAccountingRpcResult(`0x${call.data.slice(2)}`, quoted, 1n)
					if (result === undefined) throw new Error(`Unexpected contract call ${call.data}`)
					return result
				},
			}),
		})
		restoreEnvironment = installActiveEnvironmentForTesting({ ...createFakeBackend(), createReadClient: () => client })
		const container = await renderTicket(positionTicket({ amount: '0.5' }), { market: quoted })
		expect(container.querySelector('.trade-estimate')).toBeNull()
		await act(async () => blockReady.resolve(undefined))
		await waitFor(() => expect(container.querySelector('.trade-estimate')).not.toBeNull())
		// Fee headroom stays in the wallet; the review names the executable spend separately from the budget.
		expect(container.querySelector('.trade-estimate details')?.textContent).toContain(`Purchase fee${feeText}`)
		expect(container.querySelector('.trade-estimate details')?.textContent).toContain(`Estimated collateral spent${spent}`)
		expect(container.querySelector('.transaction-review-details')?.textContent).toContain(`Average price${average}`)
		if (average !== budgetAverage) expect(container.querySelector('.transaction-review-details')?.textContent).not.toContain(`Average price${budgetAverage}`)
	})

	test('typing does not announce the estimate catching up, and the settled estimate is announced once', async () => {
		const ticketFor = (amount: string) => <LivePositionControls market={market} nowSeconds={1n} settings={DEFAULT_TRADE_SETTINGS} ticket={positionTicket({ amount })} wallet={connectedWallet} holdings={readyHoldings} externallyLocked={false} />
		const rendered = await renderIntoDocument(ticketFor('0.5'))
		cleanup = rendered.cleanup
		const feedback = () => rendered.container.querySelector('.transaction-outcome .tx-action-feedback')
		const quoteStatus = () => rendered.container.querySelector('.trade-quote-announcement')
		expect(quoteStatus()?.getAttribute('role')).toBe('status')
		const firstQuote = quoteStatus()?.textContent ?? ''
		expect(firstQuote).toMatch(/^Estimate: you receive ≈ [\d.]+ Yes\.$/)
		await act(() => render(ticketFor('0.25'), rendered.container))
		// The disabled button still says why, but the live region stays quiet while the amount settles.
		expect(feedback()?.textContent).toContain('Updating estimate…')
		expect(feedback()?.getAttribute('aria-live')).toBe('off')
		expect(quoteStatus()?.textContent).toBe(firstQuote)
		// The live region turns polite once the 250 ms estimate debounce settles.
		await waitFor(() => expect(feedback()?.getAttribute('aria-live')).toBe('polite'))
		expect(feedback()?.textContent).not.toContain('Updating estimate…')
		expect(quoteStatus()?.textContent).toMatch(/^Estimate: you receive ≈ [\d.]+ Yes\.$/)
		expect(quoteStatus()?.textContent).not.toBe(firstQuote)
	})

	test('a sale names its shares without a conditional payout and is held to the typed amount', async () => {
		const holdings: TicketBalances = { ...readyHoldings, balances: readyHoldings.balances === undefined ? undefined : { ...readyHoldings.balances, yes: 3n * eth, invalid: eth } }
		const container = await renderTicket(positionTicket({ mode: 'exit', amount: '0.5' }), { holdings })
		// The hint, the estimate, and the INVALID shortfall name share quantities; the ETH a sale pays is the estimate's own figure.
		const input = container.querySelector('input[name="amount"]')
		const hint = (input?.getAttribute('aria-describedby')?.split(' ') ?? []).map(id => container.ownerDocument.getElementById(id)?.textContent ?? '').join(' ')
		expect(hint).toContain('You hold 3 Yes')
		expect(hint).not.toContain('ETH if')
		expect(container.querySelector('.trade-estimate')?.textContent).not.toContain('ETH if')
		expect(container.querySelector('.transaction-review-details')?.textContent).toContain('Maximum sold')
		await cleanup?.()
		const short = await renderTicket(positionTicket({ mode: 'exit', amount: '2.5' }), { holdings })
		const explanation = short.querySelector('.trade-invalid-coverage')?.textContent ?? ''
		expect(explanation).toContain('This sale needs')
		expect(explanation).not.toContain('ETH if')
	})

	test('a buy waits for an unknown wallet ETH balance', async () => {
		const rendered = await renderIntoDocument(<LivePositionControls market={market} nowSeconds={1n} settings={DEFAULT_TRADE_SETTINGS} ticket={positionTicket({ amount: '0.5' })} wallet={{ ...connectedWallet, walletEthAttoEth: undefined, walletEthState: 'loading' }} holdings={readyHoldings} externallyLocked={false} />)
		cleanup = rendered.cleanup
		expect(buttonNamed(rendered.container, 'Buy Yes').disabled).toBeTrue()
		expect(rendered.container.querySelector('.transaction-outcome .tx-action-feedback')?.textContent).toContain('Loading wallet balances…')
	})

	test('slippage and validity can be changed from the estimate', async () => {
		const changes: TradeSettings[] = []
		const container = await renderTicket(positionTicket({ amount: '0.5' }), { onSettingsChange: settings => changes.push(settings) })
		const disclosures = Array.from(container.querySelectorAll('.trade-estimate details'))
		expect(disclosures.map(disclosure => disclosure.querySelector('summary')?.textContent)).toEqual(['Trade details', 'Slippage 0.5% · valid up to 20 min'])
		expect(container.textContent).not.toContain('change in Settings')
		await act(() => buttonNamed(container, '1%').click())
		expect(changes).toEqual([{ ...DEFAULT_TRADE_SETTINGS, slippageBps: 100n }])
	})

	test('a price that moved before signing reads as a warning to review, not as a failure', async () => {
		const requote = 'The price moved since your estimate: You receive ≈ 1 YES. The estimate has been refreshed; review it and press the button again.'
		const container = await renderTicket(positionTicket({ state: 'error', message: requote, requoteNotice: requote }))
		expect(container.querySelector('.notice.error')).toBeNull()
		const warning = container.querySelector('.notice.warning')
		expect(warning?.textContent).toBe(requote)
		expect(warning?.getAttribute('role')).toBe('status')
	})
})
