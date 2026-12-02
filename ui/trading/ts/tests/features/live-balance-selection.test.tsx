import { DEFAULT_TRADE_SETTINGS } from '../../lib/tradeSettings.js'
import type { WriteClient } from '@zoltar/ui-core-shared/types/contracts.js'
import type { PublicClient } from '@zoltar/core-shared/evm/ethereum'
import { testDouble } from '@zoltar/ui-core-shared/tests/testUtils/testDouble.js'
import { waitForDom } from '../support/dom.js'
import { usePortfolioQueries, usePortfolioRefreshEffects } from '../../features/live/usePortfolioQueries.js'
import { createLatestRequestGuard } from '@zoltar/ui-core-shared/lib/requestGuard.js'
import { describe, expect, test } from 'bun:test'
import { render } from 'preact'
import { act } from 'preact/test-utils'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { installDomTestLifecycle } from '@zoltar/ui-core-shared/tests/testUtils/domTestLifecycle.js'
import { renderIntoDocument } from '@zoltar/ui-core-shared/tests/testUtils/renderIntoDocument.js'
import { withFakeClock } from '@zoltar/ui-core-shared/tests/testUtils/fakeClock.js'
import { useLiveTradingController } from '../../features/liveTradingController.js'
import { liveTradingControllerServices } from '../../features/liveTradingControllerHelpers.js'
import { shareBalanceScope, type LiveBalances, type LiveMarket } from '../../protocol/live.js'
import { createDeferred } from '@zoltar/ui-core-shared/tests/testUtils/deferred.js'
import { deploymentConfigurationFixture } from '../support/deploymentConfigurationFixture.js'
import { etherScaleMarketFixture } from '../support/liveMarketFixture.js'
import { connectedWalletServices, discoveryPage, offlineControllerServices } from '../support/liveTradingServices.js'

const account = `0x${'11'.repeat(20)}` as Address
const pool = `0x${'22'.repeat(20)}` as Address
const shareToken = `0x${'44'.repeat(20)}` as Address
const secondPool = `0x${'23'.repeat(20)}` as Address
const secondShareToken = `0x${'45'.repeat(20)}` as Address

type Controller = ReturnType<typeof useLiveTradingController>

async function flush() {
	await act(async () => {
		await Bun.sleep(5)
	})
	await act(async () => {
		await Promise.resolve()
		await Promise.resolve()
	})
}

const market = etherScaleMarketFixture({
	pool,
	shareToken,
	title: 'First market',
	description: 'Balance selection fixture',
	initialReportPriorityFeeAttoEthPerGas: 2_000_000_000n,
	shareTokenSupplyAttoShares: 100n * 10n ** 18n,
})
const secondMarket: LiveMarket = { ...market, pool: secondPool, shareToken: secondShareToken, questionId: 3n, title: 'Second market' }
const configuration = deploymentConfigurationFixture()

function balancesFor(selectedMarket: LiveMarket, multiplier: bigint): LiveBalances {
	return { scope: shareBalanceScope(selectedMarket), invalid: multiplier * 10n ** 18n, yes: multiplier * 10n ** 18n, no: multiplier * 10n ** 18n, lp: multiplier * 10n ** 18n }
}

describe('live balance selection', () => {
	let cleanupRendered: (() => Promise<void>) | undefined

	installDomTestLifecycle({
		afterTest: async () => {
			await cleanupRendered?.()
			cleanupRendered = undefined
		},
		url: 'http://localhost/?demo=0#/market',
	})

	test('retains per-pool errors and other balances while portfolio reads revalidate', async () => {
		const gate = createDeferred<void>()
		let revalidating = false
		const services = {
			...liveTradingControllerServices,
			createTradingPublicClient: () => testDouble<PublicClient>({}),
			loadLiveBalances: async (_client: unknown, selected: LiveMarket) => {
				if (revalidating) await gate.promise
				if (selected.pool === secondPool) throw new Error('Second pool unavailable')
				return { scope: shareBalanceScope(selected), invalid: 1n, yes: 2n, no: 3n, lp: 0n }
			},
		}
		const portfolioBalanceRequests = createLatestRequestGuard()
		const balanceRequests = createLatestRequestGuard()
		const accountRef = { current: account }
		let state: ReturnType<typeof usePortfolioQueries> | undefined
		function Probe({ markets }: { markets: readonly LiveMarket[] }) {
			const queries = usePortfolioQueries()
			state = queries
			usePortfolioRefreshEffects({ route: 'portfolio', configuration, account, selected: undefined, visibleMarkets: markets, marketRevision: markets, selectedUniverseId: '1', walletContextInvalidated: false, accountRef, queries, services, portfolioBalanceRequests, balanceRequests })
			return <div />
		}
		const rendered = await renderIntoDocument(<Probe markets={[market, secondMarket]} />)
		cleanupRendered = rendered.cleanup
		await waitForDom(() => state?.portfolioBalanceState === 'ready', 'portfolio balances')
		expect(state?.portfolioBalanceState).toBe('ready')
		expect(state?.portfolioEntries[1]?.error).toContain('Second pool unavailable')
		revalidating = true
		await act(() => {
			render(<Probe markets={[{ ...market }, { ...secondMarket }]} />, rendered.container)
		})
		await flush()
		expect(state?.portfolioBalanceState).toBe('ready')
		expect(state?.portfolioEntries[1]?.error).toContain('Second pool unavailable')
		expect(state?.portfolioEntries[0]?.balances?.yes).toBe(2n)
		gate.resolve()
		await flush()
	})

	test('gradual portfolio discovery reuses slow reads and skips queued pools after navigation', async () => {
		// The portfolio spaces balance reads a second apart; the fake clock moves past that spacing exactly, however loaded the runner is.
		await withFakeClock(async clock => {
			const first = createDeferred<void>()
			const calls: Address[] = []
			const services = {
				...liveTradingControllerServices,
				createTradingPublicClient: () => testDouble<PublicClient>({}),
				loadLiveBalances: async (_client: unknown, selected: LiveMarket) => {
					calls.push(selected.pool)
					await first.promise
					return balancesFor(selected, 1n)
				},
			}
			const portfolioBalanceRequests = createLatestRequestGuard()
			const balanceRequests = createLatestRequestGuard()
			const accountRef = { current: account }
			let state: ReturnType<typeof usePortfolioQueries> | undefined
			function Probe({ markets, route = 'portfolio' }: { markets: readonly LiveMarket[]; route?: string }) {
				const queries = usePortfolioQueries()
				state = queries
				usePortfolioRefreshEffects({ route, configuration, account, selected: undefined, visibleMarkets: markets, marketRevision: markets, selectedUniverseId: '1', walletContextInvalidated: false, accountRef, queries, services, portfolioBalanceRequests, balanceRequests })
				return <div />
			}
			const settle = async () => {
				await clock.advance(5)
				await act(async () => {
					await Promise.resolve()
					await Promise.resolve()
				})
			}
			const rendered = await renderIntoDocument(<Probe markets={[market]} />)
			cleanupRendered = rendered.cleanup
			await settle()
			await act(() => {
				render(<Probe markets={[market, secondMarket]} />, rendered.container)
			})
			await settle()
			expect(calls).toEqual([market.pool])
			await act(() => {
				render(<Probe markets={[market, secondMarket]} />, rendered.container)
			})
			first.resolve()
			for (let attempt = 0; attempt < 20 && state?.portfolioEntries[0]?.balances?.yes !== 10n ** 18n; attempt++) await settle()
			expect(state?.portfolioEntries[0]?.balances?.yes).toBe(10n ** 18n)
			expect(calls).toEqual([market.pool])
			await act(() => {
				render(<Probe markets={[]} route='market' />, rendered.container)
			})
			// Past the one-second read spacing, the queued second pool would have been read had navigation not skipped it.
			await clock.advance(1_000)
			await act(async () => {})
			expect(calls).toEqual([market.pool])
			expect(state?.portfolioEntries).toEqual([])
		})
	})

	async function renderController(initialRoute: string) {
		const pendingBalanceLoads: Array<{ pool: Address; resolve: (balances: LiveBalances) => void }> = []
		const walletListeners = new Map<string, (...args: unknown[]) => void>()
		Reflect.set(window, 'ethereum', {
			request: async () => undefined,
			on: (eventName: string, listener: (...args: unknown[]) => void) => walletListeners.set(eventName, listener),
			removeListener: (eventName: string) => walletListeners.delete(eventName),
		})
		const services = {
			...offlineControllerServices,
			discoverUniverses: async () => {
				throw new Error('Addressed routes must not run universe-only discovery')
			},
			discoverTradingMarketPage: async () => {
				throw new Error('Addressed routes must not page through markets')
			},
			discoverAddressedMarket: async (_client: unknown, _configuration: unknown, address: Address) => {
				const found = [market, secondMarket].find(candidate => candidate.pool.toLowerCase() === address.toLowerCase())
				if (found === undefined) throw new Error(`Unknown pool ${address}`)
				// Live discovery always builds fresh market objects; the balance read must key on the pool, not object identity.
				return discoveryPage([{ ...found }])
			},
			...connectedWalletServices(account, configuration.chainId),
			createTradingWalletClient: () => testDouble<WriteClient>({}),
			loadLiveBalances: async (_client: unknown, selectedMarket: LiveMarket) => {
				const load = createDeferred<LiveBalances>()
				pendingBalanceLoads.push({ pool: selectedMarket.pool, resolve: load.resolve })
				return await load.promise
			},
		}
		let controller: Controller | undefined
		const Harness = ({ route }: { route: string }) => {
			controller = useLiveTradingController({
				route,
				configuration,
				configurationError: undefined,
				selectedUniverseId: '1',
				urlUniverseId: undefined,
				onUniversesChange: () => undefined,
				onWorkflowLockChange: () => undefined,
				onWalletSummaryChange: () => undefined,
				walletSummaryRetryNonce: 0,
				settings: DEFAULT_TRADE_SETTINGS,

				services,
			})
			return null
		}
		const rendered = await renderIntoDocument(<Harness route={initialRoute} />)
		cleanupRendered = rendered.cleanup
		await flush()
		const current = () => {
			if (controller === undefined) throw new Error('Controller has not rendered')
			return controller
		}
		const setRoute = async (route: string) => {
			await act(() => {
				render(<Harness route={route} />, rendered.container)
			})
			await flush()
		}
		await act(async () => {
			await current().wallet.connect()
		})
		await flush()
		expect(current().wallet.account).toBe(account)
		expect(current().discovery.selected?.pool).toBe(pool)
		return { current, pendingBalanceLoads, setRoute }
	}

	async function resolveBalanceLoad(pendingBalanceLoads: Array<{ pool: Address; resolve: (balances: LiveBalances) => void }>, index: number, multiplier: bigint) {
		const load = pendingBalanceLoads[index]
		if (load === undefined) throw new Error(`Missing balance load ${index.toString()}`)
		const loadedMarket = load.pool === pool ? market : secondMarket
		await act(async () => {
			await load.resolve(balancesFor(loadedMarket, multiplier))
		})
		await flush()
	}

	test('re-rendering the current market route while balances load still completes with fresh balances', async () => {
		const { current, pendingBalanceLoads, setRoute } = await renderController(`market/${pool}`)
		expect(current().balances.selectedBalanceState).toBe('loading')
		expect(pendingBalanceLoads.map(load => load.pool)).toEqual([pool])

		await setRoute(`market/${pool}`)
		expect(current().balances.selectedBalanceState).toBe('loading')
		expect(pendingBalanceLoads.map(load => load.pool)).toEqual([pool])
		await resolveBalanceLoad(pendingBalanceLoads, 0, 1n)

		expect(current().balances.selectedBalanceState).toBe('ready')
		expect(current().balances.selectedBalances?.yes).toBe(10n ** 18n)
		expect(current().balances.selectedBalances?.scope.pool).toBe(pool)
	})

	test('re-rendering the current market route after balances are ready leaves balances ready', async () => {
		const { current, pendingBalanceLoads, setRoute } = await renderController(`market/${pool}`)
		await resolveBalanceLoad(pendingBalanceLoads, 0, 1n)
		expect(current().balances.selectedBalanceState).toBe('ready')

		await setRoute(`market/${pool}`)

		expect(pendingBalanceLoads.map(load => load.pool)).toEqual([pool])
		expect(current().balances.selectedBalanceState).toBe('ready')
		expect(current().balances.selectedBalances?.scope.pool).toBe(pool)
		expect(current().balances.selectedBalances?.yes).toBe(10n ** 18n)
	})

	test('switching market routes discards balances that resolve for the previous market', async () => {
		const { current, pendingBalanceLoads, setRoute } = await renderController(`market/${pool}`)
		expect(pendingBalanceLoads.map(load => load.pool)).toEqual([pool])

		await setRoute(`market/${secondPool}`)
		expect(current().discovery.selected?.pool).toBe(secondPool)
		expect(current().balances.selectedBalanceState).toBe('loading')
		expect(pendingBalanceLoads.map(load => load.pool)).toEqual([pool, secondPool])

		await resolveBalanceLoad(pendingBalanceLoads, 0, 1n)
		expect(current().balances.selectedBalanceState).toBe('loading')
		expect(current().balances.selectedBalances).toBeUndefined()

		await resolveBalanceLoad(pendingBalanceLoads, 1, 4n)
		expect(current().balances.selectedBalanceState).toBe('ready')
		expect(current().balances.selectedBalances?.scope.pool).toBe(secondPool)
		expect(current().balances.selectedBalances?.yes).toBe(4n * 10n ** 18n)
	})
})
