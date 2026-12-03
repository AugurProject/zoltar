import { minimumInitialCompleteSets, liquiditySlippageBounds } from '../../protocol/liquidity.js'
import { describe, expect, test } from 'bun:test'
import { installActiveEnvironmentForTesting, resetActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { createFakeBackend } from '@zoltar/ui-core-shared/tests/testUtils/fakeBackend.js'
import { testDouble } from '@zoltar/ui-core-shared/tests/testUtils/testDouble.js'
import type { ReadClient } from '@zoltar/ui-core-shared/wallet/clients.js'
import { createWalletClient, custom, type Address } from '@zoltar/core-shared/evm/ethereum'
import { act } from 'preact/test-utils'
import { installDomTestLifecycle } from '@zoltar/ui-core-shared/tests/testUtils/domTestLifecycle.js'
import { renderIntoDocument } from '@zoltar/ui-core-shared/tests/testUtils/renderIntoDocument.js'
import { withFakeClock } from '@zoltar/ui-core-shared/tests/testUtils/fakeClock.js'
import { shareBalanceScope, type LiveBalances, type LiveMarket } from '../../protocol/live.js'
import { LiveLiquidityControls, type LiveLiquidityServices } from '../../features/LiveLiquidityControls.js'
import { estimateLiquidity, formatInitialLockPercent, outcomeSharesValueAttoEth } from '../../features/live/liquidityEstimate.js'
import { DEFAULT_TRADE_SETTINGS } from '../../lib/tradeSettings.js'
import { deploymentConfigurationFixture } from '../support/deploymentConfigurationFixture.js'
import { etherScaleMarketFixture } from '../support/liveMarketFixture.js'
import { passthroughWorkflowPanelProps } from '../support/liveWorkflowPanelProps.js'

const account = `0x${'11'.repeat(20)}` as Address
const configuration = deploymentConfigurationFixture({ securityPoolFactory: `0x${'22'.repeat(20)}`, factory: `0x${'33'.repeat(20)}`, router: `0x${'44'.repeat(20)}` })
// Ten ETH back ten complete sets; the pool holds 50 YES, 50 NO, and 50 LP.
const openMarket = etherScaleMarketFixture()
// The question ended: the pool still holds liquidity but takes no new risk.
const closedMarket = etherScaleMarketFixture({ tradingStatus: 1, endTime: 1n })
const services: LiveLiquidityServices = {
	submitFreshLiquidity: async () => {
		throw new Error('Unexpected send')
	},
}

function renderPanel(market: LiveMarket, connected: boolean, balances: LiveBalances | undefined = undefined, quoteServices = services, walletClient: Parameters<typeof LiveLiquidityControls>[0]['walletClient'] = undefined) {
	return renderIntoDocument(
		<LiveLiquidityControls
			{...passthroughWorkflowPanelProps}
			configuration={configuration}
			market={market}
			balances={balances}
			balanceState={connected ? 'ready' : 'disconnected'}
			account={connected ? account : undefined}
			walletClient={walletClient}
			walletEthAttoEth={connected ? 10n ** 18n : undefined}
			walletEthStatus={connected ? 'ready' : 'disconnected'}
			settings={DEFAULT_TRADE_SETTINGS}
			nowSeconds={100n}
			refresh={async () => undefined}
			services={quoteServices}
		/>,
	)
}

/** A connected wallet whose every request fails, for tests that need the submit action rather than the connect step. */
function offlineWalletClient() {
	return createWalletClient({
		account,
		transport: custom({
			request: async () => {
				throw new Error('Unexpected wallet read')
			},
		}),
	})
}

function amountInput() {
	const input = document.querySelector('input[name="amount"]')
	if (!(input instanceof HTMLInputElement)) throw new Error('Missing amount input')
	return input
}

async function typeAmount(value: string) {
	const input = amountInput()
	await act(() => {
		input.value = value
		input.dispatchEvent(new Event('input', { bubbles: true }))
	})
}

// Longer than any quote debounce the liquidity panel has used, so a timer-started wallet read would have fired.
const QUIET_PERIOD_MILLISECONDS = 400

/** Advances the fake clock past the quiet period and settles any read a timer started. */
async function passQuietPeriod(clock: Readonly<{ advance: (milliseconds: number) => Promise<void> }>) {
	await clock.advance(QUIET_PERIOD_MILLISECONDS)
	await act(async () => {})
}

function operationButtons() {
	return Array.from(document.querySelectorAll('[aria-label="Liquidity operation"] button')).filter(button => button instanceof HTMLButtonElement)
}

function operationButton(label: string) {
	const match = operationButtons().find(button => button.textContent?.trim() === label)
	if (match === undefined) throw new Error(`Missing ${label} operation`)
	return match
}

function amountErrorText() {
	const describedBy = amountInput().getAttribute('aria-describedby') ?? ''
	return describedBy
		.split(' ')
		.map(id => document.getElementById(id)?.textContent ?? '')
		.join(' ')
}

describe('liquidity panel', () => {
	installDomTestLifecycle({ afterTest: resetActiveEnvironmentForTesting })

	test('explains token funding blocked by a disconnected wallet with the shared reason, not the connect button label', async () => {
		const tokenMarket = etherScaleMarketFixture({ collateral: { token: `0x${'55'.repeat(20)}`, symbol: 'USDC', decimals: 6, native: false } })
		const rendered = await renderPanel(tokenMarket, false)
		try {
			await typeAmount('0.1')
			const approval = Array.from(document.querySelectorAll('button')).find(button => button.textContent?.trim() === 'Approve USDC')
			if (approval === undefined) throw new Error('Missing approval button')
			expect(approval.disabled).toBe(true)
			const description = approval.getAttribute('aria-describedby')
			expect(description === null ? undefined : document.getElementById(description)?.textContent).toBe('Connect wallet to continue.')
		} finally {
			await rendered.cleanup()
		}
	})

	test('marks a USDC liquidity amount against its token balance at both the field and action', async () => {
		installActiveEnvironmentForTesting({
			...createFakeBackend(),
			createReadClient: () => testDouble<ReadClient>({ readContract: async () => 1_000_000n }),
		})
		const market = etherScaleMarketFixture({ collateral: { token: `0x${'55'.repeat(20)}`, symbol: 'USDC', decimals: 6, native: false } })
		const rendered = await renderPanel(market, true, undefined, services, offlineWalletClient())
		try {
			await typeAmount('2')
			expect(amountErrorText()).toContain('USDC')
			expect(amountInput().getAttribute('aria-invalid')).toBe('true')
			expect(Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Add liquidity')?.disabled).toBe(true)
			await typeAmount('0.5')
			expect(amountInput().getAttribute('aria-invalid')).not.toBe('true')
		} finally {
			await rendered.cleanup()
		}
	})

	test.each([0n, 10n ** 17n])('blocks additions that would mint more than the available capacity (%s)', async capacity => {
		const market = { ...openMarket, availableMintingCapacityAttoEth: capacity }
		const rendered = await renderPanel(market, true, undefined, services, offlineWalletClient())
		try {
			await typeAmount('0.2')
			const action = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Add liquidity')
			expect(action?.disabled).toBe(true)
			expect(document.body.textContent?.includes('mint')).toBe(true)
			if (capacity !== 0n) {
				await typeAmount('0.1')
				expect(action?.disabled).toBe(false)
			}
		} finally {
			await rendered.cleanup()
		}
	})

	test.each([
		{ fee: 10n ** 17n, feeText: '0.1 ETH', spentText: '0.499 ETH' },
		{ fee: 10n ** 15n, feeText: '0.001 ETH', spentText: '0.49999 ETH' },
		{ fee: 1_234_567_890_123_456n, feeText: '0.001234567890123456 ETH', spentText: '0.499987654321098765 ETH' },
	])('preserves quoted fee and spend precision for a 0.5 ETH budget ($feeText)', async ({ fee, feeText, spentText }) => {
		const market = etherScaleMarketFixture({ mintFees: { minimumPurchaseFeeAttoEth: fee, annualFeeBps: 0n, purchaseFeePeriod: 604_800n, feePrincipalAttoEth: 10n ** 18n } })
		const rendered = await renderPanel(market, false)
		try {
			await typeAmount('0.5')
			const preview = document.querySelector('section[aria-label="Liquidity estimate"]')?.textContent
			expect(preview).toContain(`Purchase fee${feeText} (`)
			expect(preview).toContain(`Estimated collateral spent${spentText}`)
		} finally {
			await rendered.cleanup()
		}
	})

	test('previews additions instantly without wallet requests', async () => {
		await withFakeClock(async clock => {
			let requests = 0
			const walletClient = createWalletClient({
				account,
				transport: custom({
					request: async () => {
						requests++
						throw new Error('Unexpected wallet read')
					},
				}),
			})
			const rendered = await renderPanel(openMarket, true, undefined, services, walletClient)
			try {
				await typeAmount('0.1')
				await passQuietPeriod(clock)
				expect(document.body.textContent).not.toContain('Getting a quote…')
				expect(document.querySelector('section[aria-label="Liquidity estimate"]')?.textContent).toContain('0.1 LP')
				const action = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Add liquidity')
				expect(action?.disabled).toBe(false)
				expect(requests).toBe(0)
			} finally {
				await rendered.cleanup()
			}
		})
	})

	test('offers explicit acceptance of a large initial lock instead of an editable percentage', async () => {
		const rendered = await renderPanel({ ...openMarket, pair: undefined, lpTotalSupply: 0n }, true, undefined, services, offlineWalletClient())
		try {
			await typeAmount('0.00000000000001')
			expect(document.querySelector('input[name="maximumLock"]')).toBeNull()
			const acceptance = document.querySelector('input[name="acceptInitialLock"]')
			if (!(acceptance instanceof HTMLInputElement)) throw new Error('Missing permanent lock acceptance')
			const action = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Create market and add liquidity')
			expect(document.body.textContent).toContain('Accept 10% permanent LP lock')
			expect(acceptance.checked).toBe(false)
			expect(action?.disabled).toBe(true)
			await act(() => acceptance.click())
			expect(acceptance.checked).toBe(true)
			expect(action?.disabled).toBe(false)
			await act(() => acceptance.click())
			expect(acceptance.checked).toBe(false)
			expect(action?.disabled).toBe(true)
			await act(() => acceptance.click())
			await typeAmount('0.00000000000002')
			expect(acceptance.checked).toBe(false)
			expect(action?.disabled).toBe(true)
			await typeAmount('0.0000000000001')
			expect(document.querySelector('input[name="acceptInitialLock"]')).toBeNull()
			expect(action?.disabled).toBe(false)
		} finally {
			await rendered.cleanup()
		}
	})

	test('previews initialization instantly without any wallet quote requests', async () => {
		await withFakeClock(async clock => {
			let requests = 0
			const walletClient = createWalletClient({
				account,
				transport: custom({
					request: async () => {
						requests++
						throw new Error('Unexpected wallet read')
					},
				}),
			})
			const rendered = await renderPanel({ ...openMarket, pair: undefined, lpTotalSupply: 0n }, true, undefined, services, walletClient)
			try {
				await typeAmount('0.1')
				expect(document.querySelector('section[aria-label="Liquidity estimate"]')?.textContent).toContain('0.1000 Invalid')
				expect(document.querySelector('section[aria-label="Liquidity estimate"]')?.textContent).toContain('Estimate from your price and the current collateral rate. Rechecked before your wallet opens.')
				expect(document.body.textContent).not.toContain('Getting a quote…')
				await passQuietPeriod(clock)
				expect(requests).toBe(0)
				const action = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Create market and add liquidity')
				expect(action?.disabled).toBe(false)
				expect(requests).toBe(0)
			} finally {
				await rendered.cleanup()
			}
			// An existing trading pool without liquidity is only initialized, so the action does not claim to create the market.
			const existing = await renderPanel({ ...openMarket, yesReserve: 0n, noReserve: 0n, lpTotalSupply: 0n }, true, undefined, services, walletClient)
			try {
				const labels = Array.from(document.querySelectorAll('button')).map(button => button.textContent)
				expect(labels).toContain('Add first liquidity')
				expect(labels).not.toContain('Create market and add liquidity')
			} finally {
				await existing.cleanup()
			}
		})
	})

	test('explains malformed and over-precise amounts with one specific message each, at the field and the action', async () => {
		const rendered = await renderPanel(openMarket, true, undefined, services, offlineWalletClient())
		try {
			await typeAmount('1.2.3')
			expect(amountInput().getAttribute('aria-invalid')).toBe('true')
			// Repeated separators are rejected in every locale; the message names the separators the locale accepts.
			expect(amountErrorText()).toContain('as the decimal separator, without thousands separators.')
			await typeAmount(`0.${'1'.repeat(19)}`)
			expect(amountErrorText()).toContain('Use no more than 18 decimal places.')
			await typeAmount('abc')
			expect(amountErrorText()).toContain('Enter a number, such as 1.5.')
			// The action names the same problem instead of asking for an amount the field already holds.
			expect(document.querySelector('.tx-action-feedback')?.textContent).toContain('Enter a number, such as 1.5.')
			await typeAmount('-1')
			expect(amountErrorText()).toContain('Enter an amount greater than 0.')
			await typeAmount('0')
			await act(() => operationButton('Remove').click())
			await typeAmount('1e3')
			expect(amountErrorText()).toContain('Enter a number, such as 1.5.')
		} finally {
			await rendered.cleanup()
		}
	})

	test('keeps ETH back for gas at the field and the action when a deposit would use the whole balance', async () => {
		const rendered = await renderPanel(openMarket, true, undefined, services, offlineWalletClient())
		try {
			await typeAmount('1')
			expect(amountErrorText()).toContain('Leave 0.01 ETH in the wallet for gas.')
			const action = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Add liquidity')
			expect(action?.disabled).toBe(true)
			await typeAmount('0.99')
			expect(amountErrorText()).not.toContain('for gas')
			expect(action?.disabled).toBe(false)
		} finally {
			await rendered.cleanup()
		}
	})

	test('Max removes the exact LP balance, and the removal preview names what is removed and the minimum signed for', async () => {
		const lp = 1_234_567_890_123_456_789n
		const rendered = await renderPanel(openMarket, true, { scope: shareBalanceScope(openMarket), invalid: 0n, yes: 0n, no: 0n, lp }, services, offlineWalletClient())
		try {
			await act(() => operationButton('Remove').click())
			const max = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Max')
			if (max === undefined) throw new Error('Missing Max')
			await act(() => max.click())
			// The full-precision balance, not a rounded figure that would leave LP behind.
			expect(amountInput().value).toBe('1.234567890123456789')
			const removal = document.querySelector('section[aria-label="Liquidity estimate"]')
			expect(removal?.textContent).toContain('You remove')
			expect(removal?.textContent).not.toContain('You provide')
			// The LP withdraws the same quantity of Yes and No; the 0.5% default slippage bounds each minimum, shown rounded down.
			expect(removal?.textContent).toContain('Minimum received1.2283 Yes / 1.2283 No')
			expect(Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Remove liquidity')?.disabled).toBe(false)
		} finally {
			await rendered.cleanup()
		}
	})

	test('six-decimal collateral keeps LP Max and parsing at 18 decimals (#1716)', async () => {
		const lp = 1_234_567_890_123_456_789n
		const tokenMarket = { ...openMarket, collateral: { token: `0x${'55'.repeat(20)}` as const, symbol: 'USDC', decimals: 6, native: false } }
		const rendered = await renderPanel(tokenMarket, true, { scope: shareBalanceScope(openMarket), invalid: 0n, yes: 0n, no: 0n, lp }, services, offlineWalletClient())
		try {
			await act(() => operationButton('Remove').click())
			const max = Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Max')
			if (max === undefined) throw new Error('Missing Max')
			await act(() => max.click())
			// The full-precision balance, not a rounded figure that would leave LP behind.
			expect(amountInput().value).toBe('1.234567890123456789')
			const removal = document.querySelector('section[aria-label="Liquidity estimate"]')
			expect(removal?.textContent).toContain('You remove')
			expect(removal?.textContent).not.toContain('You provide')
			// The LP withdraws the same quantity of Yes and No; the 0.5% default slippage bounds each minimum, shown rounded down.
			expect(removal?.textContent).toContain('1.2346 LP')
			expect(Array.from(document.querySelectorAll('button')).find(button => button.textContent === 'Remove liquidity')?.disabled).toBe(false)
		} finally {
			await rendered.cleanup()
		}
	})

	test('shows the minimum LP an addition signs for', async () => {
		const rendered = await renderPanel(openMarket, true)
		try {
			await typeAmount('0.1')
			// 0.1 ETH mints 0.1 LP; the 0.5% default slippage makes 0.0995 LP the signed minimum.
			expect(document.querySelector('section[aria-label="Liquidity estimate"]')?.textContent).toContain('Minimum received0.0995 LP')
			expect(document.querySelector('section[aria-label="Liquidity estimate"]')?.textContent).toContain('Maximum deposit0.1005 Yes / 0.1005 No')
		} finally {
			await rendered.cleanup()
		}
	})

	for (const questionOutcome of [0, 1, 2] as const) {
		test(`removal guidance identifies the payout of LP shares for final outcome ${questionOutcome}`, async () => {
			const market = { ...closedMarket, questionOutcome }
			const rendered = await renderPanel(market, true, { scope: shareBalanceScope(market), invalid: 0n, yes: 0n, no: 0n, lp: 10n ** 18n })
			try {
				expect(operationButton('Remove').getAttribute('aria-pressed')).toBe('true')
				expect(document.body.textContent).toContain(questionOutcome === 0 ? 'Neither Yes nor No pays out after an Invalid resolution.' : 'redeem the winning shares')
			} finally {
				await rendered.cleanup()
			}
		})
	}

	test('opens on Remove when the market no longer takes new liquidity', async () => {
		const rendered = await renderPanel(closedMarket, true, { scope: shareBalanceScope(closedMarket), invalid: 0n, yes: 0n, no: 0n, lp: 10n ** 18n })
		try {
			expect(operationButton('Remove').getAttribute('aria-pressed')).toBe('true')
			expect(operationButton('Add').disabled).toBe(true)
			expect(operationButton('Add').getAttribute('aria-description')).toBe('Question ended')
			// Short badge reasons are completed as sentences so they read like the other stacked reasons.
			expect(document.body.textContent).toContain('Add unavailable: Question ended.')
		} finally {
			await rendered.cleanup()
		}
	})

	test('offers Initialize only while the pool is empty', async () => {
		const initialized = await renderPanel(openMarket, true)
		try {
			expect(operationButtons().map(button => button.textContent?.trim())).toEqual(['Add', 'Remove'])
			expect(operationButton('Add').getAttribute('aria-pressed')).toBe('true')
		} finally {
			await initialized.cleanup()
		}
		const empty = await renderPanel({ ...openMarket, yesReserve: 0n, noReserve: 0n, lpTotalSupply: 0n }, true)
		try {
			expect(operationButtons().map(button => button.textContent?.trim())).toEqual(['Create market', 'Add', 'Remove'])
			expect(operationButton('Create market').getAttribute('aria-pressed')).toBe('true')
			expect(operationButton('Add').getAttribute('aria-description')).toBe('Create the market first.')
			expect(operationButton('Remove').getAttribute('aria-description')).toBe('The market has no liquidity yet.')
			// The reasons are also visible text, so touch users do not depend on a hover tooltip.
			expect(Array.from(document.querySelectorAll('.operation-switcher-reasons li')).map(item => item.textContent)).toEqual(['Add unavailable: Create the market first.', 'Remove unavailable: The market has no liquidity yet.'])
		} finally {
			await empty.cleanup()
		}
	})

	test('estimates a deposit and a removal from public pool state before a wallet connects', async () => {
		const rendered = await renderPanel(openMarket, false)
		try {
			await typeAmount('1')
			const estimate = document.querySelector('section[aria-label="Liquidity estimate"]')
			expect(estimate?.textContent).toContain('1 LP')
			expect(estimate?.textContent).toContain('1.0000 Invalid')
			expect(estimate?.textContent).toContain('Estimate from the current trading pool state.')
			expect(estimate?.textContent).not.toContain('Connect a wallet to submit.')
			await act(() => operationButton('Remove').click())
			await typeAmount('5')
			const removal = document.querySelector('section[aria-label="Liquidity estimate"]')
			expect(removal?.textContent).toContain('5 Yes')
			expect(removal?.textContent).toContain('5 No')
			// Each received share states its payout as a caption under the amount, like the LP it is paid from.
			expect(removal?.querySelector('.portfolio-holding-yes .payout-caption')?.textContent?.trim()).toBe('5.00 ETH if the question resolves Yes')
			expect(removal?.textContent).not.toContain('5 Yes (')
			expect(removal?.textContent).toContain('Worth about 5.00 ETH at the current trading pool price')
			expect(document.body.textContent).toContain('If you hold matching Invalid shares, you can sell insured shares on the Trade tab.')
			expect(document.body.textContent).not.toContain('raw Yes and No')
		} finally {
			await rendered.cleanup()
		}
	})

	test('points a closed-market removal to complete-set redemption', async () => {
		const rendered = await renderPanel(closedMarket, false)
		try {
			expect(document.body.textContent).toContain('redeem them with matching Invalid shares as complete sets on the Settlement tab')
		} finally {
			await rendered.cleanup()
		}
	})
})

describe('public liquidity estimate', () => {
	test('mirrors the router deposit, initialization, and pair removal arithmetic', () => {
		const skewed = etherScaleMarketFixture({ yesReserve: 20n * 10n ** 18n, noReserve: 80n * 10n ** 18n, lpTotalSupply: 40n * 10n ** 18n })
		// NO is the larger reserve, so all minted NO goes in and YES is used in proportion.
		expect(estimateLiquidity(skewed, 'add', 10n ** 18n, undefined)).toEqual({ operation: 'add', amount: 10n ** 18n, liquidity: 5n * 10n ** 17n, completeSets: 10n ** 18n, yesUsed: 25n * 10n ** 16n, noUsed: 10n ** 18n, invalidReturned: 10n ** 18n, yesReturned: 75n * 10n ** 16n, noReturned: 0n })
		expect(estimateLiquidity(skewed, 'remove', 4n * 10n ** 18n, undefined)).toEqual({ operation: 'remove', amount: 4n * 10n ** 18n, yesOut: 2n * 10n ** 18n, noOut: 8n * 10n ** 18n })
		const initialization = estimateLiquidity({ ...skewed, yesReserve: 0n, noReserve: 0n, lpTotalSupply: 0n }, 'initialize', 10n ** 18n, 7_500n)
		expect(initialization).toMatchObject({ operation: 'initialize', yesUsed: 10n ** 18n / 3n, noUsed: 10n ** 18n, liquidity: 10n ** 18n / 3n - 1_000n })
		expect(estimateLiquidity(skewed, 'remove', 41n * 10n ** 18n, undefined)).toBeUndefined()
		// A dust position still exits when only its scarce side rounds to zero; a removal that returns nothing does not.
		const dust = etherScaleMarketFixture({ yesReserve: 5_000n, noReserve: 500n, lpTotalSupply: 1_001n })
		expect(estimateLiquidity(dust, 'remove', 1n, undefined)).toEqual({ operation: 'remove', amount: 1n, yesOut: 4n, noOut: 0n })
		expect(estimateLiquidity({ ...dust, yesReserve: 500n }, 'remove', 1n, undefined)).toBeUndefined()
		expect(estimateLiquidity(skewed, 'add', 0n, undefined)).toBeUndefined()
		expect(estimateLiquidity(skewed, 'initialize', 10n ** 18n, undefined)).toBeUndefined()
	})

	test('values returned shares at the conditional pool price', () => {
		// YES trades at 80% and NO at 20%: two YES and eight NO are worth 1.6 + 1.6 ETH.
		const skewed = etherScaleMarketFixture({ yesReserve: 20n * 10n ** 18n, noReserve: 80n * 10n ** 18n })
		expect(outcomeSharesValueAttoEth(skewed, 2n * 10n ** 18n, 8n * 10n ** 18n)).toBe(32n * 10n ** 17n)
	})
})

test('initial LP lock acceptance survives slippage and permits an explicit larger lock', () => {
	const expectation = { expectedLiquidity: 99_000n, expectedYes: 0n, expectedNo: 0n, expectedYesDeposit: 100_000n, expectedNoDeposit: 100_000n }
	for (const limit of [1n, 100n, 333n, 5_000n, 10_000n]) {
		const threshold = minimumInitialCompleteSets(limit, 5_000n)
		const bounds = liquiditySlippageBounds({ ...expectation, expectedLiquidity: threshold - 1_000n, maximumInitialLockBps: limit }, 500n)
		expect(bounds.minimumLiquidity).toBe(threshold - 1_000n)
		expect(1_000n * 10_000n <= threshold * limit).toBe(true)
		if (threshold > 1_001n) expect(1_000n * 10_000n > (threshold - 1n) * limit).toBe(true)
		else expect(threshold).toBe(1_001n)
	}
	expect(liquiditySlippageBounds({ ...expectation, maximumInitialLockBps: 100n }, 500n).minimumLiquidity).toBe(99_000n)
	expect(liquiditySlippageBounds({ ...expectation, maximumInitialLockBps: 5_000n }, 500n).minimumLiquidity).toBe(94_050n)
	expect(() => minimumInitialCompleteSets(0n, 5_000n)).toThrow()
	expect(() => minimumInitialCompleteSets(10_001n, 5_000n)).toThrow()
})

test('initial lock percentages distinguish exact, approximate and sub-display fractions', () => {
	expect(formatInitialLockPercent(100_000n)).toBe('1%')
	expect(formatInitialLockPercent(100_001n)).toBe('≈ 0.99999%')
	expect(formatInitialLockPercent(10n ** 18n)).toBe('<0.000001%')
	expect(() => formatInitialLockPercent(1_000n)).toThrow()
})

test('explicit initial-lock acceptance preserves the exact LP minimum despite slippage', () => {
	const expected = { expectedLiquidity: 98_999n, expectedYes: 0n, expectedNo: 0n, expectedYesDeposit: 99_999n, expectedNoDeposit: 99_999n, minimumInitialLiquidity: 98_999n }
	expect(liquiditySlippageBounds(expected, 500n).minimumLiquidity).toBe(98_999n)
	expect(liquiditySlippageBounds({ ...expected, maximumInitialLockBps: 100n }, 500n).minimumLiquidity).toBe(99_000n)
})
