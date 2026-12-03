import { expect, test } from 'bun:test'
import { chmod, mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'

const browserTestPath = new URL('../browser/browser-test.ts', import.meta.url).pathname
const browserSmokePath = new URL('../../../tooling/ui/browserSmoke.mts', import.meta.url).pathname
// The parent must outlive a nested browser test's startup, journey and cleanup deadlines.
const regressionTimeoutMilliseconds = 120_000

async function removeFixture(directory: string, pidPath: string) {
	try {
		if (await Bun.file(pidPath).exists()) {
			try {
				process.kill(Number(await Bun.file(pidPath).text()), 'SIGKILL')
			} catch (error) {
				if (!(error instanceof Error && 'code' in error && error.code === 'ESRCH')) throw error
			}
		}
	} finally {
		await rm(directory, { recursive: true, force: true })
	}
}

// Exercise Bun's actual per-test deadline around a delayed browser process, not just timeout arithmetic.
async function delayedBrowserTest(timeout: number | undefined, failJourney = false, enabled = true) {
	const directory = await mkdtemp(join(tmpdir(), 'augurscan-browser-budget-'))
	const pidPath = join(directory, 'pid')
	const server = Bun.serve({
		hostname: '127.0.0.1',
		port: 0,
		fetch(request, server) {
			if (new URL(request.url).pathname === '/json/list') return Response.json([{ type: 'page', webSocketDebuggerUrl: `ws://127.0.0.1:${server.port}/page` }])
			if (server.upgrade(request)) return undefined
			return new Response('', { status: 404 })
		},
		websocket: {
			message(socket, message) {
				const command: unknown = JSON.parse(String(message))
				if (typeof command !== 'object' || command === null || !('id' in command) || !('method' in command)) throw new Error('Invalid fixture command')
				socket.send(JSON.stringify({ id: command.id, result: command.method === 'Runtime.evaluate' ? { result: { value: 4 } } : {} }))
			},
		},
	})
	try {
		const executable = join(directory, 'chromium')
		await Bun.write(executable, `#!${process.execPath}\nawait Bun.write(${JSON.stringify(pidPath)}, String(process.pid))\nawait Bun.sleep(500)\nconsole.error('DevTools listening on ws://127.0.0.1:${server.port}/devtools/browser/fixture')\nsetInterval(() => {}, 1000)\n`)
		await chmod(executable, 0o755)
		const fixture = join(directory, 'budget.test.ts')
		await Bun.write(
			fixture,
			`import { browserTest } from ${JSON.stringify(browserTestPath)}
import { withBrowserPage } from ${JSON.stringify(browserSmokePath)}
browserTest('delayed browser journey', async () => {
 await withBrowserPage('about:blank', {width: 390, height: 844}, async session => {
  if (await session.evaluate('2 + 2') !== 4) throw new Error('Fixture evaluation failed')
  console.log('journey reached')
  ${failJourney ? "throw new Error('journey assertion failed')" : ''}
 })
}${timeout === undefined ? '' : `, ${timeout}`})
`,
		)
		const child = Bun.spawn([process.execPath, 'test', '--timeout=50', fixture], {
			env: { ...process.env, CHROMIUM_PATH: executable, AUGURSCAN_BROWSER_URL: enabled ? 'http://fixture.invalid' : undefined },
			stdout: 'pipe',
			stderr: 'pipe',
		})
		const [exitCode, stdout, stderr] = await Promise.all([child.exited, new Response(child.stdout).text(), new Response(child.stderr).text()])
		if (await Bun.file(pidPath).exists()) {
			const pid = Number(await Bun.file(pidPath).text())
			expect(() => process.kill(pid, 0)).toThrow()
		}
		return { exitCode, output: stdout + stderr }
	} finally {
		server.stop(true)
		await removeFixture(directory, pidPath)
	}
}

for (const timeout of [25, undefined]) {
	test.skipIf(process.platform === 'win32')(
		`browser startup has its own allowance with ${timeout ?? 'default'} journey budget`,
		async () => {
			const result = await delayedBrowserTest(timeout)
			expect(result.output).toContain('journey reached')
			expect(result.exitCode).toBe(0)
		},
		regressionTimeoutMilliseconds,
	)
}

test.skipIf(process.platform === 'win32')(
	'a journey failure remains a failure after slow browser startup',
	async () => {
		const result = await delayedBrowserTest(25, true)
		expect(result.exitCode).not.toBe(0)
		expect(result.output).toContain('journey assertion failed')
	},
	regressionTimeoutMilliseconds,
)

test.skipIf(process.platform === 'win32')(
	'browser journeys still skip when no fixture URL is configured',
	async () => {
		const result = await delayedBrowserTest(25, false, false)
		expect(result.exitCode).toBe(0)
		expect(result.output).not.toContain('journey reached')
		expect(result.output).toContain('1 skip')
	},
	regressionTimeoutMilliseconds,
)
