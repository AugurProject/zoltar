import path from 'node:path'
import { SECURITY_HEADERS } from '../src/http.ts'

const CONTENT_TYPES = new Map([
	['.css', 'text/css'],
	['.js', 'text/javascript'],
])

const root = path.resolve(import.meta.dir, '../public')

/**
 * Delay between demo stream blocks. Manual QA keeps the realistic default; the Chromium suite shortens it, because
 * its live-refresh checks otherwise spend most of their time waiting for the next block.
 */
const parseStreamIntervalMilliseconds = (raw: string | undefined) => {
	if (raw === undefined || raw === '') return 2_500
	if (!/^[0-9]+$/.test(raw) || Number(raw) < 100) throw new Error(`AUGURSCAN_DEMO_STREAM_INTERVAL_MS must be a whole number of at least 100, received ${raw}`)
	return Number(raw)
}
const streamIntervalMilliseconds = parseStreamIntervalMilliseconds(process.env['AUGURSCAN_DEMO_STREAM_INTERVAL_MS'])
const server = Bun.serve({
	port: Number(process.env['PORT'] ?? '3001'),
	hostname: '127.0.0.1',
	async fetch(request, server) {
		const url = new URL(request.url)
		if (url.pathname === '/health/live') return Response.json({ status: 'ok' })
		if (url.pathname === '/api/v1/stream') {
			server.timeout(request, 0)
			const emitReorg = url.searchParams.get('reorg') === '1'
			const emitBurst = url.searchParams.get('burst') === '1'
			let timer: ReturnType<typeof setTimeout> | undefined
			let sequence = 0
			const stream = new ReadableStream({
				start(controller) {
					const send = () => {
						sequence++
						controller.enqueue(
							new TextEncoder().encode(emitReorg && sequence === 1 ? `id: ${sequence}\nevent: reorg\ndata: ${JSON.stringify({ chainId: 1, depth: 1, reason: 'chain-reorg', sequence })}\n\n` : `id: ${sequence}\nevent: block\ndata: ${JSON.stringify({ chainId: 1, blockNumber: 23_184_712 + sequence, sequence })}\n\n`),
						)
						timer = setTimeout(send, emitBurst && sequence < 10 ? 150 : streamIntervalMilliseconds)
					}
					timer = setTimeout(send, emitBurst ? 150 : streamIntervalMilliseconds)
				},
				cancel() {
					if (timer !== undefined) clearTimeout(timer)
				},
			})
			return new Response(stream, {
				headers: {
					'cache-control': 'no-cache',
					connection: 'keep-alive',
					'content-type': 'text/event-stream',
				},
			})
		}
		const requested = url.pathname === '/' ? 'index.html' : url.pathname.slice(1)
		const name = requested.includes('.') ? requested : 'index.html'
		const file = Bun.file(name === 'app.js' ? path.join(root, '../qa/build/app.js') : path.join(root, name))
		if (!(await file.exists())) return new Response('Not found', { status: 404 })
		const type = CONTENT_TYPES.get(path.extname(name)) ?? 'text/html'
		return new Response(file, {
			headers: {
				'content-security-policy': SECURITY_HEADERS['content-security-policy'],
				'content-type': `${type}; charset=utf-8`,
			},
		})
	},
})

console.log(`augurScan demo fixture listening on http://localhost:${server.port}/?demo=1`)
