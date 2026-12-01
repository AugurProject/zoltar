/**
 * Page-side hooks for the production browser tests in `tooling/ui/productionBuild.test.ts`.
 *
 * `installProductionBrowserHooks` and `createVirtualClock` are injected into every page with
 * `Function.prototype.toString`, so both must stay self-contained.
 *
 * The hooks record the simulation worker's RPC methods and can hold every RPC for `?rpcDelay=<ms>`. With
 * `?virtualTime=1` the page also runs on a virtual clock: `Date`, `performance.now` and the timer functions read
 * real time plus a skipped offset. Whenever nothing real is pending — no worker request is being processed and the
 * page has been quiet for a moment — the clock jumps to the next timer, so a ten-second RPC delay costs the page ten
 * seconds of its own time but almost none of the test's. App timers still fire in order as the clock passes them,
 * and real work counts against the app's timeouts at its real duration. `?virtualTime=held` starts the clock held: it
 * runs at real speed until the test calls `release()`, so a test can observe a loading state before skipping past it.
 */

export type VirtualClockHost = {
	readonly now: () => number
	readonly setTimeout: (callback: () => void, milliseconds: number) => unknown
	readonly clearTimeout: (handle: unknown) => void
	readonly reportError: (error: unknown) => void
}

export type VirtualClockOptions = {
	/** Real quiet time after worker activity before the clock may skip. */
	readonly workSettleMilliseconds: number
	/** Real quiet time after a timer fires before the clock may skip, so its follow-up work can start. */
	readonly timerSettleMilliseconds: number
	/** Starts without skipping until `release()`. */
	readonly held?: boolean
}

export type VirtualClock = {
	readonly now: () => number
	readonly offset: () => number
	readonly setTimeout: (callback: () => void, milliseconds: number) => number
	readonly setInterval: (callback: () => void, milliseconds: number) => number
	readonly clearTimer: (id: number) => void
	/** Runs `callback` after an artificial wait the clock is allowed to skip. */
	readonly delay: (milliseconds: number, callback: () => void) => void
	readonly beginWork: (key: string) => void
	readonly endWork: (key: string) => void
	readonly endWorkWithPrefix: (prefix: string) => void
	/** Moves the clock forward by `milliseconds`, firing due timers on the way, and resolves once the page is quiet. */
	readonly advanceBy: (milliseconds: number) => Promise<void>
	/** Stops skipping, so artificial waits take their real duration, until `release()`. */
	readonly hold: () => void
	readonly release: () => void
}

export function createVirtualClock(host: VirtualClockHost, options: VirtualClockOptions): VirtualClock {
	type Entry = { readonly id: number; due: number; sequence: number; readonly callback: () => void; readonly interval: number | undefined; readonly artificial: boolean }
	const entries = new Map<number, Entry>()
	const work = new Set<string>()
	const advanceWaiters: (() => void)[] = []
	let offset = 0
	let nextId = 1
	let nextSequence = 0
	let lastWork = host.now()
	let lastFire = Number.NEGATIVE_INFINITY
	let advanceTarget: number | undefined
	let held = options.held === true
	let wake: unknown

	const now = () => host.now() + offset
	const earliest = (maximumSequence = Number.POSITIVE_INFINITY) => {
		let found: Entry | undefined
		for (const entry of entries.values()) {
			if (entry.sequence >= maximumSequence) continue
			if (found === undefined || entry.due < found.due || (entry.due === found.due && entry.sequence < found.sequence)) found = entry
		}
		return found
	}
	const hasArtificialEntry = () => {
		for (const entry of entries.values()) if (entry.artificial) return true
		return false
	}
	const wantsSkip = () => !held && (advanceTarget !== undefined || hasArtificialEntry())
	const quietDelay = () => Math.max(0, lastWork + options.workSettleMilliseconds - host.now(), lastFire + options.timerSettleMilliseconds - host.now())

	const runDue = () => {
		const maximumSequence = nextSequence
		for (let entry = earliest(maximumSequence); entry !== undefined && entry.due <= now(); entry = earliest(maximumSequence)) {
			if (entry.interval === undefined) {
				entries.delete(entry.id)
			} else {
				entry.due = now() + entry.interval
				entry.sequence = nextSequence
				nextSequence += 1
			}
			lastFire = host.now()
			try {
				entry.callback()
			} catch (error) {
				host.reportError(error)
			}
		}
	}

	const arm = () => {
		if (wake !== undefined) host.clearTimeout(wake)
		wake = undefined
		const delays: number[] = []
		const next = earliest()
		if (next !== undefined) delays.push(Math.max(0, next.due - now()))
		if (work.size === 0 && wantsSkip()) delays.push(quietDelay())
		if (delays.length === 0) return
		wake = host.setTimeout(tick, Math.min(...delays))
	}

	const tick = () => {
		wake = undefined
		runDue()
		const quiet = work.size === 0 && quietDelay() === 0
		if (quiet && advanceTarget !== undefined && now() >= advanceTarget) {
			advanceTarget = undefined
			for (const resolve of advanceWaiters.splice(0)) resolve()
		}
		if (quiet && wantsSkip()) {
			const next = earliest()
			const target = Math.min(next?.due ?? Number.POSITIVE_INFINITY, advanceTarget ?? Number.POSITIVE_INFINITY)
			if (Number.isFinite(target) && target > now()) {
				offset += target - now()
				runDue()
			}
		}
		arm()
	}

	const schedule = (callback: () => void, milliseconds: number, interval: boolean, artificial: boolean) => {
		const id = nextId
		nextId += 1
		const delay = Math.max(0, Number(milliseconds) || 0)
		entries.set(id, { artificial, callback, due: now() + delay, id, interval: interval ? Math.max(1, delay) : undefined, sequence: nextSequence })
		nextSequence += 1
		if (artificial) lastWork = host.now()
		arm()
		return id
	}

	return {
		advanceBy: milliseconds =>
			new Promise<void>(resolve => {
				advanceTarget = Math.max(advanceTarget ?? Number.NEGATIVE_INFINITY, now() + milliseconds)
				advanceWaiters.push(resolve)
				arm()
			}),
		beginWork: key => {
			work.add(key)
			lastWork = host.now()
			arm()
		},
		clearTimer: id => {
			if (entries.get(id)?.artificial === false) entries.delete(id)
		},
		delay: (milliseconds, callback) => {
			schedule(callback, milliseconds, false, true)
		},
		endWork: key => {
			if (!work.delete(key)) return
			lastWork = host.now()
			arm()
		},
		hold: () => {
			held = true
			arm()
		},
		release: () => {
			held = false
			arm()
		},
		endWorkWithPrefix: prefix => {
			for (const key of [...work]) if (key.startsWith(prefix)) work.delete(key)
			lastWork = host.now()
			arm()
		},
		now,
		offset: () => offset,
		setInterval: (callback, milliseconds) => schedule(callback, milliseconds, true, false),
		setTimeout: (callback, milliseconds) => schedule(callback, milliseconds, false, false),
	}
}

declare global {
	interface Window {
		__delayedRpcMethods?: string[]
		__rpcDelay?: number
		__statoblastRpcMethods?: string[]
		__virtualClock?: VirtualClock
		__zoltarProductionWorkers?: Worker[]
	}
}

export function installProductionBrowserHooks(createClock: typeof createVirtualClock) {
	const search = new URLSearchParams(location.search)
	const rpcMethods: string[] = []
	const delayedRpcMethods: string[] = []
	const workers: Worker[] = []
	window.__statoblastRpcMethods = rpcMethods
	window.__delayedRpcMethods = delayedRpcMethods
	window.__zoltarProductionWorkers = workers
	window.__rpcDelay = Number(search.get('rpcDelay'))

	const nativeSetTimeout = window.setTimeout.bind(window)
	const nativeClearTimeout = window.clearTimeout.bind(window)
	const virtualTime = search.get('virtualTime')
	const clock =
		virtualTime === '1' || virtualTime === 'held'
			? createClock(
					{
						clearTimeout: handle => {
							if (typeof handle === 'number') nativeClearTimeout(handle)
						},
						now: performance.now.bind(performance),
						reportError: window.reportError.bind(window),
						setTimeout: (callback, milliseconds) => nativeSetTimeout(callback, milliseconds),
					},
					{ held: virtualTime === 'held', timerSettleMilliseconds: 10, workSettleMilliseconds: 50 },
				)
			: undefined

	if (clock !== undefined) {
		window.__virtualClock = clock
		const toCallback = (handler: TimerHandler, args: unknown[]) => () => {
			if (typeof handler === 'function') handler(...args)
		}
		const clearTimer = (id?: number) => {
			if (id !== undefined) clock.clearTimer(id)
		}
		// Bun's Node timer declarations merge into these globals, so install the page versions without assigning to them.
		Object.assign(window, {
			clearInterval: clearTimer,
			clearTimeout: clearTimer,
			setInterval: (handler: TimerHandler, timeout?: number, ...args: unknown[]) => clock.setInterval(toCallback(handler, args), timeout ?? 0),
			setTimeout: (handler: TimerHandler, timeout?: number, ...args: unknown[]) => (typeof handler === 'function' ? clock.setTimeout(toCallback(handler, args), timeout ?? 0) : nativeSetTimeout(handler, timeout)),
		})
		const nativePerformanceNow = performance.now.bind(performance)
		performance.now = () => nativePerformanceNow() + clock.offset()
		const NativeDate = Date
		const virtualDateNow = () => NativeDate.now() + clock.offset()
		window.Date = new Proxy(NativeDate, {
			apply: () => new NativeDate(virtualDateNow()).toString(),
			construct: (target, args, newTarget) => Reflect.construct(target, args.length === 0 ? [virtualDateNow()] : args, newTarget),
			get: (target, property, receiver) => (property === 'now' ? virtualDateNow : Reflect.get(target, property, receiver)),
		})
	}

	const NativeWorker = window.Worker
	let workerCount = 0
	window.Worker = class TrackedProductionWorker extends NativeWorker {
		readonly workKeyPrefix: string

		constructor(scriptURL: string | URL, workerOptions?: WorkerOptions) {
			super(scriptURL, workerOptions)
			workers.push(this)
			this.workKeyPrefix = `${workerCount.toString()}:`
			workerCount += 1
			this.addEventListener('message', event => {
				const data: unknown = event.data
				if (clock === undefined || typeof data !== 'object' || data === null || !('type' in data)) return
				if (data.type === 'ready') clock.endWork(`${this.workKeyPrefix}init`)
				if (data.type === 'result' || data.type === 'error') clock.endWork(`${this.workKeyPrefix}${'id' in data && typeof data.id === 'number' ? data.id.toString() : 'init'}`)
			})
		}

		override postMessage(message: unknown, options?: StructuredSerializeOptions | Transferable[]) {
			const send = () => {
				if (clock !== undefined && typeof message === 'object' && message !== null && 'type' in message && (message.type === 'init' || message.type === 'call' || message.type === 'rpc')) {
					clock.beginWork(`${this.workKeyPrefix}${'id' in message && typeof message.id === 'number' ? message.id.toString() : 'init'}`)
				}
				if (Array.isArray(options)) super.postMessage(message, options)
				else super.postMessage(message, options)
			}
			if (typeof message === 'object' && message !== null && 'type' in message && message.type === 'rpc' && 'method' in message && typeof message.method === 'string') {
				rpcMethods.push(message.method)
				if (location.pathname.startsWith('/statoblast/') && message.method === 'eth_getLogs') throw new Error('Statoblast attempted to query event logs')
				const rpcDelay = window.__rpcDelay ?? 0
				if (rpcDelay > 0) {
					delayedRpcMethods.push(message.method)
					if (clock === undefined) nativeSetTimeout(send, rpcDelay)
					else clock.delay(rpcDelay, send)
					return
				}
			}
			send()
		}

		override terminate() {
			clock?.endWorkWithPrefix(this.workKeyPrefix)
			super.terminate()
		}
	}
}
