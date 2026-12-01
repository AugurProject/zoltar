import { expect, test } from 'bun:test'
import { getSimulationBlockPollIntervalMilliseconds } from '../lib/activeEnvironment.js'
import { blockPollIntervalMilliseconds } from '../lib/dataRefresh.js'
import { installDomTestLifecycle } from './testUtils/domTestLifecycle.js'

installDomTestLifecycle()

const location = (hash: string, search = '') => ({ hash, hostname: 'localhost', search })

test('a simulation reads its block poll interval from the hash query', () => {
	expect(getSimulationBlockPollIntervalMilliseconds(location('#/watchlist?simulate=1&simBlockPollMs=1000'))).toBe(1_000)
	expect(getSimulationBlockPollIntervalMilliseconds(location('#/watchlist', '?simulate=1&simBlockPollMs=250'))).toBe(250)
})

test('the interval is ignored outside simulation', () => {
	expect(getSimulationBlockPollIntervalMilliseconds(location('#/watchlist?simBlockPollMs=1000'))).toBeUndefined()
})

test('malformed or out-of-range intervals fall back to the default', () => {
	for (const value of ['', 'abc', '1e3', '-5', '99', '60001', '1000.5']) expect(getSimulationBlockPollIntervalMilliseconds(location(`#/?simulate=1&simBlockPollMs=${value}`))).toBeUndefined()
	expect(getSimulationBlockPollIntervalMilliseconds(location('#/?simulate=1&simBlockPollMs=100'))).toBe(100)
	expect(getSimulationBlockPollIntervalMilliseconds(location('#/?simulate=1&simBlockPollMs=60000'))).toBe(60_000)
})

test('the block watcher keeps the simulation default when no interval is requested', () => {
	window.history.replaceState({}, '', '/#/watchlist?simulate=1')
	expect(blockPollIntervalMilliseconds(true)).toBe(30_000)
	window.history.replaceState({}, '', '/#/watchlist?simulate=1&simBlockPollMs=1500')
	expect(blockPollIntervalMilliseconds(true)).toBe(1_500)
	expect(blockPollIntervalMilliseconds(false)).toBe(12_000)
	window.history.replaceState({}, '', '/')
})
