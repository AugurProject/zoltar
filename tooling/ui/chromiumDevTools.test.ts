import { expect, test } from 'bun:test'
import { createPageEvaluator } from './chromiumDevTools.mts'
import type { DevToolsCommand } from './devToolsCommands.mts'

// Every evaluation resolves after `delayMilliseconds` with the next value from `values`, then repeats the last one.
const slowPage = (delayMilliseconds: number, values: readonly unknown[]) => {
	let evaluations = 0
	const send: DevToolsCommand = async () => {
		const value = values[Math.min(evaluations, values.length - 1)]
		evaluations++
		await Bun.sleep(delayMilliseconds)
		return { result: { value } }
	}
	return { evaluations: () => evaluations, send }
}

test('waitFor stops at its time limit even when every evaluation is slow', async () => {
	// 5 polls of 20 ms is a 100 ms limit. Counting polls instead would take 5 × (200 + 20) ms.
	const page = slowPage(200, [false])
	const { waitFor } = createPageEvaluator(page.send)
	const started = performance.now()
	await expect(waitFor('ready', { attempts: 5, intervalMilliseconds: 20 })).rejects.toThrow('Timed out after 100ms: ready')
	expect(performance.now() - started).toBeLessThan(700)
	expect(page.evaluations()).toBe(1)
})

test('waitFor resolves once the expression holds within the limit', async () => {
	const page = slowPage(1, [false, false, true])
	const { waitFor } = createPageEvaluator(page.send)
	await waitFor('ready', { attempts: 50, intervalMilliseconds: 5 })
	expect(page.evaluations()).toBe(3)
})

test('waitFor evaluates at least once with a zero limit and keeps the last failure', async () => {
	const send: DevToolsCommand = async () => ({ exceptionDetails: { text: 'page not ready' } })
	const { waitFor } = createPageEvaluator(send)
	await expect(waitFor('ready', { attempts: 0, retryFailures: true })).rejects.toThrow('Timed out after 0ms: ready (last error: page not ready)')
})
