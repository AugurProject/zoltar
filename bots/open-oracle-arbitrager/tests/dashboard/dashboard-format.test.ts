import { describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/bot-shared/ethereum'
import {
	blockAgeLabel,
	botStatusLabels,
	chartPointX,
	chartTimeTickIndexes,
	connectivityControlsDisabled,
	countLabel,
	exactAmount,
	marketPoolStrategyUse,
	marketAvailabilityPresentation,
	marketPriceChartDescription,
	networkTargetStatus,
	opportunityCountLabel,
	opportunityDecisionReason,
	pauseControlState,
	persistedConnectivity,
	pollRetryStatus,
	requiredSignerPrivateKey,
	selectedTokenPriceHistory,
	signerControlState,
	statePollingFailureMessage,
	sumSignedDecimals,
	transactionKindLabel,
} from '#dashboard/dashboard-format'
import { venueLabel } from '#core/venue-strategy'

describe('dashboard exact ETH formatting', () => {
	test('describes scheduled and active automatic retries at the top of the dashboard', () => {
		const now = Date.parse('2026-08-17T12:00:00.000Z')
		expect(pollRetryStatus({ lastError: 'RPC failed', lastPollFailureAt: '2026-08-17T11:59:58.000Z', lastRetryAt: undefined, nextRetryAt: '2026-08-17T12:00:05.000Z', retryInProgress: false }, now)).toEqual({
			label: 'Retry in 5s',
			state: 'scheduled',
		})
		expect(pollRetryStatus({ lastError: 'RPC failed', lastPollFailureAt: '2026-08-17T12:00:01.000Z', lastRetryAt: '2026-08-17T12:00:00.000Z', nextRetryAt: '2026-08-17T12:00:05.000Z', retryInProgress: false }, now + 2_000)).toEqual({
			label: 'Retry in 3s',
			state: 'scheduled',
		})
		expect(pollRetryStatus({ lastError: 'RPC failed', lastPollFailureAt: '2026-08-17T11:59:58.000Z', lastRetryAt: undefined, nextRetryAt: '2026-08-17T12:00:05.000Z', retryInProgress: false }, now + 5_000)).toEqual({
			label: 'Retry due',
			state: 'due',
		})
		expect(pollRetryStatus({ lastError: 'RPC failed', lastPollFailureAt: '2026-08-17T11:59:58.000Z', lastRetryAt: '2026-08-17T12:00:05.000Z', nextRetryAt: undefined, retryInProgress: true }, now + 5_500)).toEqual({
			label: 'Retrying now',
			state: 'retrying',
		})
	})

	test('shows the server-sanitized poll cause and describes the attempted operation for local failures', () => {
		expect(statePollingFailureMessage(new Error('The bot tried to read blockchain data through an RPC endpoint, but it failed: request timed out. Automatic retry remains active.'))).toBe('The bot tried to read blockchain data through an RPC endpoint, but it failed: request timed out. Automatic retry remains active.')
		expect(statePollingFailureMessage(new Error('Failed to fetch'))).toBe('The bot tried to load the latest operator state for the dashboard, but it failed: Failed to fetch. Automatic retry remains active.')
	})

	test('renders execution venue names without exposing snapshot slugs', () => {
		expect(venueLabel('uniswap-v2')).toBe('Uniswap V2')
		expect(venueLabel('uniswap-v3')).toBe('Uniswap V3')
		expect(venueLabel('uniswap-v4')).toBe('Uniswap V4')
		expect(venueLabel(undefined)).toBe('Unknown')
	})

	test('distinguishes the optional Uniswap V2 route from the default V3 route', () => {
		expect(marketPoolStrategyUse(true, 'Uniswap V2')).toBe('Optional execution route')
		expect(marketPoolStrategyUse(true, 'Uniswap V3')).toBe('Execution route')
		expect(marketPoolStrategyUse(true, 'SushiSwap V2')).toBe('Monitoring only')
		expect(marketPoolStrategyUse(false, 'Uniswap V2')).toBe('Monitoring only')
	})

	test('preserves signed sub-micro, 18-decimal, and beyond-safe-integer totals', () => {
		expect(exactAmount('-0.0000004', 'ETH')).toBe('-0.0000004 ETH')
		expect(exactAmount('0.123456789012345678', 'ETH')).toBe('0.123456789012345678 ETH')
		expect(exactAmount('9007199254740993.000000000000000001', 'ETH')).toBe('9007199254740993.000000000000000001 ETH')
	})

	test('sums signed decimal strings without floating-point precision loss', () => {
		expect(sumSignedDecimals(['9007199254740993.000000000000000001', '-9007199254740993', '-0.0000004'])).toBe('-0.000000399999999999')
	})

	test('never maps an empty Set signer form to the clear-signer request', () => {
		expect(() => requiredSignerPrivateKey('  ')).toThrow('Enter a private key')
		const key = `0x${'ab'.repeat(32)}`
		expect(requiredSignerPrivateKey(`  ${key}  `)).toBe(key)
		// A malformed key is refused in the browser with the expected format, instead of a generic bot refusal after the round trip.
		expect(() => requiredSignerPrivateKey('ab'.repeat(32))).toThrow('0x followed by 64 hexadecimal characters')
		expect(() => requiredSignerPrivateKey('0x1234')).toThrow('0x followed by 64 hexadecimal characters')
	})

	test('keeps every signer control locked throughout a pending request', () => {
		expect(signerControlState({ hasQueuedSigner: true, hasWallet: true, privateKey: '0xchanged', requestPending: true })).toEqual({
			clearDisabled: true,
			inputDisabled: true,
			setDisabled: true,
		})
	})

	test('keeps emergency pause available while locking resume without current network identity', () => {
		expect(pauseControlState({ connected: false, networkConfigured: true, paused: false, snapshotAvailable: true })).toEqual({ confirmDisabled: true, pauseDisabled: false })
		expect(pauseControlState({ connected: false, networkConfigured: true, paused: true, snapshotAvailable: true })).toEqual({ confirmDisabled: true, pauseDisabled: true })
		expect(pauseControlState({ connected: true, networkConfigured: false, paused: true, snapshotAvailable: true })).toEqual({ confirmDisabled: true, pauseDisabled: true })
		expect(pauseControlState({ connected: true, networkConfigured: true, paused: true, snapshotAvailable: true })).toEqual({ confirmDisabled: false, pauseDisabled: false })
		expect(pauseControlState({ connected: false, networkConfigured: false, paused: false, snapshotAvailable: false })).toEqual({ confirmDisabled: true, pauseDisabled: true })
	})

	test('loads focused chain, RPC, and quorum fields from persisted settings', () => {
		expect(persistedConnectivity({ connectivity: { publicRpcUrls: ['https://sepolia.example/'], quorumRpcUrls: ['https://quorum.example/'], readRpcUrl: 'https://sepolia.example/', rpcQuorum: 2 }, network: 'sepolia' })).toEqual({
			connectivity: { publicRpcUrls: ['https://sepolia.example/'], readRpcUrl: 'https://sepolia.example/' },
			network: 'sepolia',
			quorumRpcUrls: ['https://quorum.example/'],
			rpcQuorum: 2,
		})
		expect(persistedConnectivity({ connectivity: { publicRpcUrls: [42], quorumRpcUrls: [], readRpcUrl: 'https://rpc.example/', rpcQuorum: 1 }, network: 'mainnet' })).toBeUndefined()
		expect(persistedConnectivity({ connectivity: { publicRpcUrls: ['https://rpc.example/'], quorumRpcUrls: [], readRpcUrl: 'https://rpc.example/', rpcQuorum: 3 }, network: 'mainnet' })).toBeUndefined()
	})

	test('keeps connectivity controls locked through refreshes and labels an applying network target', () => {
		expect(connectivityControlsDisabled(true, true)).toBe(true)
		expect(connectivityControlsDisabled(true, false)).toBe(false)
		expect(connectivityControlsDisabled(false, false)).toBe(true)
		expect(networkTargetStatus('mainnet', 'sepolia')).toBe('Applying sepolia; the last snapshot was mainnet.')
		expect(networkTargetStatus('sepolia', 'sepolia')).toBeUndefined()
	})

	test('shows block delay against the operator computer without hiding clock skew', () => {
		expect(blockAgeLabel('1000', 1_012_400)).toBe('seen 12s ago')
		expect(blockAgeLabel('1000', 995_000)).toBe('5s ahead of local clock')
		expect(blockAgeLabel(undefined, 1_012_400)).toBe('timestamp unavailable')
	})

	test('clears populated bot labels when the dashboard disconnects', () => {
		expect(botStatusLabels(undefined)).toEqual({ mode: 'Mode —', status: '—' })
	})

	test('renders every operator lifecycle state without conflating failures with running', () => {
		expect(botStatusLabels({ mode: 'dry-run', paused: false, status: 'syncing' })).toEqual({ mode: 'Dry run', status: 'Syncing' })
		expect(botStatusLabels({ mode: 'execute', paused: false, status: 'running' })).toEqual({ mode: 'Live armed', status: 'Running' })
		expect(botStatusLabels({ mode: 'execute', paused: false, status: 'error' })).toEqual({ mode: 'Live armed', status: 'Error' })
		expect(botStatusLabels({ mode: 'execute', paused: false, status: 'stopped' })).toEqual({ mode: 'Live armed', status: 'Stopped' })
		expect(botStatusLabels({ mode: 'execute', paused: false, status: 'paused' })).toEqual({ mode: 'Live armed', status: 'Paused' })
		expect(botStatusLabels({ mode: 'execute', paused: true, status: 'syncing' })).toEqual({ mode: 'Live armed', status: 'Paused' })
	})

	test('uses arbitrary token symbols in inventory and approval labels', () => {
		expect(opportunityDecisionReason({ decision: 'insufficient-inventory', tokenSymbol: 'USDC' })).toBe('Wallet lacks the required WETH or USDC')
		expect(transactionKindLabel({ kind: 'approval-token', tokenSymbol: 'USDC' })).toBe('approve USDC')
		expect(transactionKindLabel({ kind: 'approval-weth', tokenSymbol: 'WETH' })).toBe('approval weth')
	})

	test('shows the scan reason for skipped reports and counts them apart from evaluated ones', () => {
		expect(opportunityDecisionReason({ decision: 'skipped', reason: '2 pools exceed the 100 tick spot/TWAP limit' })).toBe('2 pools exceed the 100 tick spot/TWAP limit')
		expect(opportunityCountLabel([])).toBe('0 evaluated')
		expect(opportunityCountLabel([{ decision: 'unprofitable' }, { decision: 'eligible' }])).toBe('2 evaluated')
		expect(opportunityCountLabel([{ decision: 'unprofitable' }, { decision: 'skipped' }])).toBe('1 evaluated · 1 skipped')
	})

	test('describes risk limits as capital and UTC-day gas-spend controls', () => {
		expect(opportunityDecisionReason({ decision: 'tracked-position', tokenSymbol: 'REP' })).toBe('Report already has a journaled position')
		expect(opportunityDecisionReason({ decision: 'risk-limit', tokenSymbol: 'REP' })).toBe('A concurrent-position, position-notional, total-locked-capital, or UTC-day gas-spend limit blocks execution')
		expect(opportunityDecisionReason({ decision: 'market-risk', tokenSymbol: 'REP' })).toBe('The executable DEX price is not confirmed by reliable centralized-market price and depth')
	})

	test('describes current-head pool samples without claiming one sample per unseen block', () => {
		expect(marketPriceChartDescription([{ blockNumber: '100' }, { blockNumber: '100' }, { blockNumber: '103' }])).toBe('3 current-head pool samples spanning observed heads at blocks 100 through 103. Exact recent values follow the chart in a table.')
		expect(marketPriceChartDescription([{ blockNumber: '100' }])).toBe('1 current-head pool sample spanning observed heads at blocks 100 through 100. Exact recent values follow the chart in a table.')
	})

	test('renders singular counts and centers a one-record chart point', () => {
		expect(countLabel(1, 'pool')).toBe('1 pool')
		expect(countLabel(2, 'pool')).toBe('2 pools')
		expect(countLabel(1, 'report path')).toBe('1 report path')
		expect(countLabel(1, 'entry', 'entries')).toBe('1 entry')
		expect(chartPointX(0, 1, 1_000)).toBe(500)
		expect(chartPointX(1, 3, 1_000)).toBe(500)
	})

	test('counts only the selected token price history shown in the chart', () => {
		const first = '0x0000000000000000000000000000000000000001' as Address
		const second = '0x0000000000000000000000000000000000000002' as Address
		const shared = { blockNumber: '1', pool: first, priceWeth: '1', sampledAt: '2026-07-28T00:00:00.000Z', symbol: 'REP', token: first, venue: 'Uniswap V3 0.3%' }
		const points = [shared, { ...shared, blockNumber: '2', token: first }, { ...shared, symbol: 'OTHER', token: second }]
		expect(selectedTokenPriceHistory(points, first)).toHaveLength(2)
		expect(selectedTokenPriceHistory(points, second)).toHaveLength(1)
	})

	test('suppresses a middle time tick that would collide with an endpoint', () => {
		expect(chartTimeTickIndexes([0, 1, 100], false, 1_000, 120)).toEqual([0, 2])
		expect(chartTimeTickIndexes([0, 50, 100], false, 1_000, 120)).toEqual([0, 1, 2])
		expect(chartTimeTickIndexes([0, 50, 100], true, 320, 120)).toEqual([0, 2])
		expect(chartTimeTickIndexes([100, 100], false, 1_000, 120)).toEqual([0])
	})
})

test('hides JSON parser internals when the state response is unreadable', () => {
	expect(statePollingFailureMessage(new SyntaxError('Unexpected token U in JSON'))).toBe('The state server returned an unreadable response. Automatic retry remains active; check the dashboard server if the next attempt also fails.')
})

test('presents unavailable deployments and liquidity as informative status', () => {
	const notice = {
		kind: 'missing-deployment' as const,
		chainId: 11155111,
		contracts: [
			{ name: 'Uniswap V3 factory', address: '0x0000000000000000000000000000000000000000' as const },
			{ name: 'OpenOracle', address: '0x0000000000000000000000000000000000000000' as const },
		],
	}
	expect(marketAvailabilityPresentation(notice)).toEqual({ title: 'Deployment unavailable', detail: 'Uniswap V3 factory, OpenOracle: no contract at the configured addresses on chain 11155111. Availability is checked automatically.' })
	expect(botStatusLabels({ paused: false, status: 'error', mode: 'dry-run', marketAvailability: notice }).status).toBe('Not deployed')
	expect(marketAvailabilityPresentation({ kind: 'no-execution-pools', chainId: 1 })?.title).toBe('No execution pools')
	expect(marketAvailabilityPresentation(undefined)).toBeUndefined()
	expect(botStatusLabels({ paused: false, status: 'stopped', mode: 'dry-run', marketAvailability: notice }).status).toBe('Stopped')
	expect(botStatusLabels({ paused: false, status: 'error', mode: 'dry-run', marketAvailability: { kind: 'no-execution-pools', chainId: 1 } }).status).toBe('Error')
})
