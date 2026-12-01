import { expect, test } from 'bun:test'
import { createVirtualClock } from './productionBrowserClock.ts'

const WORK_SETTLE = 50
const TIMER_SETTLE = 10

function createManualHost() {
	let realNow = 0
	let nextHandle = 1
	const timers = new Map<number, { due: number; callback: () => void }>()
	const errors: unknown[] = []
	const host = {
		clearTimeout: (handle: unknown) => {
			if (typeof handle === 'number') timers.delete(handle)
		},
		now: () => realNow,
		reportError: (error: unknown) => {
			errors.push(error)
		},
		setTimeout: (callback: () => void, milliseconds: number) => {
			const handle = nextHandle
			nextHandle += 1
			timers.set(handle, { callback, due: realNow + milliseconds })
			return handle
		},
	}
	// Advances real time, firing the host timers the clock armed in due order.
	const advanceReal = (milliseconds: number) => {
		const end = realNow + milliseconds
		for (;;) {
			let nextHandle: number | undefined
			let nextDue = Number.POSITIVE_INFINITY
			for (const [handle, timer] of timers) {
				if (timer.due < nextDue) {
					nextDue = timer.due
					nextHandle = handle
				}
			}
			if (nextHandle === undefined || nextDue > end) break
			const timer = timers.get(nextHandle)
			timers.delete(nextHandle)
			realNow = Math.max(realNow, nextDue)
			timer?.callback()
		}
		realNow = end
	}
	const clock = createVirtualClock(host, { timerSettleMilliseconds: TIMER_SETTLE, workSettleMilliseconds: WORK_SETTLE })
	return { advanceReal, clock, errors, realNow: () => realNow }
}

test('ordinary timers run in real time when nothing artificial is pending', () => {
	const { advanceReal, clock } = createManualHost()
	const fired: number[] = []
	clock.setTimeout(() => fired.push(clock.now()), 1_000)
	advanceReal(999)
	expect(fired).toEqual([])
	advanceReal(1)
	expect(fired).toEqual([1_000])
	expect(clock.offset()).toBe(0)
})

test('parallel artificial delays skip the clock once rather than once per delay', () => {
	const { advanceReal, clock, realNow } = createManualHost()
	const delivered: number[] = []
	for (let index = 0; index < 3; index += 1) clock.delay(10_000, () => delivered.push(clock.now()))
	advanceReal(WORK_SETTLE)
	expect(delivered).toEqual([10_000, 10_000, 10_000])
	expect(realNow()).toBe(WORK_SETTLE)
	expect(clock.offset()).toBe(10_000 - WORK_SETTLE)
})

test('a timer due before an artificial delay fires first at its own virtual time', () => {
	const { advanceReal, clock } = createManualHost()
	const events: string[] = []
	clock.delay(10_000, () => events.push(`rpc@${clock.now().toString()}`))
	clock.setTimeout(() => events.push(`poll@${clock.now().toString()}`), 3_000)
	advanceReal(WORK_SETTLE + TIMER_SETTLE)
	expect(events).toEqual(['poll@3000', 'rpc@10000'])
})

test('cleared timers do not fire during a skip and intervals tick once per period', () => {
	const { advanceReal, clock } = createManualHost()
	let cancelled = 0
	const ticks: number[] = []
	clock.clearTimer(clock.setTimeout(() => (cancelled += 1), 2_000))
	const interval = clock.setInterval(() => ticks.push(clock.now()), 4_000)
	clock.delay(10_000, () => clock.clearTimer(interval))
	advanceReal(1_000)
	expect(cancelled).toBe(0)
	expect(ticks).toEqual([4_000, 8_000])
})

test('the clock does not skip while a worker request is in flight', () => {
	const { advanceReal, clock } = createManualHost()
	let delivered = false
	clock.beginWork('0:1')
	clock.delay(10_000, () => (delivered = true))
	advanceReal(5_000)
	expect(delivered).toBe(false)
	expect(clock.offset()).toBe(0)
	clock.endWork('0:1')
	advanceReal(WORK_SETTLE - 1)
	expect(delivered).toBe(false)
	advanceReal(1)
	expect(delivered).toBe(true)
	expect(clock.now()).toBe(10_000)
})

test('a held clock lets artificial delays take real time until it is released', () => {
	const { advanceReal, clock } = createManualHost()
	const delivered: number[] = []
	clock.hold()
	clock.delay(10_000, () => delivered.push(clock.now()))
	clock.delay(20_000, () => delivered.push(clock.now()))
	advanceReal(10_000)
	expect(delivered).toEqual([10_000])
	expect(clock.offset()).toBe(0)
	clock.release()
	advanceReal(WORK_SETTLE)
	expect(delivered).toEqual([10_000, 20_000])
})

test('terminating a worker releases its in-flight requests', () => {
	const { advanceReal, clock } = createManualHost()
	let delivered = false
	clock.beginWork('3:init')
	clock.beginWork('3:7')
	clock.delay(10_000, () => (delivered = true))
	clock.endWorkWithPrefix('3:')
	advanceReal(WORK_SETTLE)
	expect(delivered).toBe(true)
})

const WORKER_MILLISECONDS = 200

function runSequentialReads(readCount: number) {
	const { advanceReal, clock, realNow } = createManualHost()
	const events: string[] = []
	let pendingResult: { readonly at: number; readonly answer: () => void } | undefined
	clock.setTimeout(() => events.push('timeout'), 30_000)
	const read = (remaining: number) => {
		clock.delay(10_000, () => {
			const key = `0:${remaining.toString()}`
			clock.beginWork(key)
			// The worker answers after real work, which the clock must not skip.
			pendingResult = {
				answer: () => {
					clock.endWork(key)
					events.push(`read@${clock.now().toString()}`)
					if (remaining > 1) read(remaining - 1)
				},
				at: realNow() + WORKER_MILLISECONDS,
			}
		})
	}
	read(readCount)
	for (let step = 0; step < 2_000; step += 1) {
		advanceReal(1)
		const result = pendingResult
		if (result === undefined || realNow() < result.at) continue
		pendingResult = undefined
		result.answer()
	}
	return events
}

test('two ten-second reads in a row finish within a thirty-second timeout', () => {
	expect(runSequentialReads(2)).toEqual(['read@10200', 'read@20400'])
})

test('three ten-second reads in a row still hit a thirty-second timeout', () => {
	expect(runSequentialReads(3)).toEqual(['read@10200', 'read@20400', 'timeout', 'read@30600'])
})

test('advanceBy fires the timers inside the window and stops at its end', async () => {
	const { advanceReal, clock } = createManualHost()
	const fired: number[] = []
	clock.setInterval(() => fired.push(clock.now()), 12_000)
	clock.setTimeout(() => fired.push(-1), 40_000)
	let resolved = false
	void clock.advanceBy(35_000).then(() => {
		resolved = true
	})
	for (let step = 0; step < 10; step += 1) advanceReal(TIMER_SETTLE)
	await Promise.resolve()
	expect(resolved).toBe(true)
	expect(fired).toEqual([12_000, 24_000])
	expect(clock.now()).toBeGreaterThanOrEqual(35_000)
	expect(clock.now()).toBeLessThan(36_000)
})

test('an error thrown by a timer is reported without stopping later timers', () => {
	const { advanceReal, clock, errors } = createManualHost()
	let later = false
	clock.setTimeout(() => {
		throw new Error('timer failed')
	}, 10)
	clock.setTimeout(() => (later = true), 10)
	advanceReal(10)
	expect(errors).toHaveLength(1)
	expect(later).toBe(true)
})
