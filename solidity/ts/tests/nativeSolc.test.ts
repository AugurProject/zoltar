import { describe, expect, test } from 'bun:test'
import { NATIVE_SOLC_PATH_VARIABLE, selectMainCompiler, type RunCommand } from '../nativeSolc.js'

const WASM_VERSION = '0.8.35+commit.47b9dedd.Emscripten.clang'
const NATIVE_ENVIRONMENT = { [NATIVE_SOLC_PATH_VARIABLE]: '/opt/solc' }
const wasmCompiler = {
	compile: () => 'wasm output',
	version: () => WASM_VERSION,
}

function fakeRun(versionOutput: string, compileResult: { status: number | null; stdout: string; stderr: string; error?: Error }) {
	const calls: { args: readonly string[]; input: string | undefined }[] = []
	const run: RunCommand = (_binaryPath, args, input) => {
		calls.push({ args, input })
		if (args[0] === '--version') return { status: 0, stderr: '', stdout: `solc, the solidity compiler commandline interface\nVersion: ${versionOutput}\n` }
		return compileResult
	}
	return { calls, run }
}

describe('native solc selection', () => {
	test('uses the WASM compiler when no native binary is configured', () => {
		const { calls, run } = fakeRun('0.8.35+commit.47b9dedd.Linux.g++', { status: 0, stderr: '', stdout: '{}' })
		expect(selectMainCompiler(wasmCompiler, {}, run)).toBe(wasmCompiler)
		expect(selectMainCompiler(wasmCompiler, { [NATIVE_SOLC_PATH_VARIABLE]: '' }, run)).toBe(wasmCompiler)
		expect(calls).toEqual([])
	})

	test('compiles standard JSON with a native binary of the same release and keeps the WASM version identity', () => {
		const { calls, run } = fakeRun('0.8.35+commit.47b9dedd.Linux.g++', { status: 0, stderr: '', stdout: '{"contracts":{}}' })
		const compiler = selectMainCompiler(wasmCompiler, NATIVE_ENVIRONMENT, run)
		expect(compiler.compile('{"language":"Solidity"}')).toBe('{"contracts":{}}')
		expect(compiler.version()).toBe(WASM_VERSION)
		expect(calls).toEqual([
			{ args: ['--version'], input: undefined },
			{ args: ['--standard-json'], input: '{"language":"Solidity"}' },
		])
	})

	test('rejects a native binary from a different release or commit', () => {
		for (const reported of ['0.8.34+commit.47b9dedd.Linux.g++', '0.8.35+commit.00000000.Linux.g++']) {
			const { run } = fakeRun(reported, { status: 0, stderr: '', stdout: '{}' })
			expect(() => selectMainCompiler(wasmCompiler, NATIVE_ENVIRONMENT, run)).toThrow(`points to solc ${reported}, but the pinned compiler is ${WASM_VERSION}`)
		}
	})

	test('reports a failed native compilation instead of returning partial output', () => {
		const { run } = fakeRun('0.8.35+commit.47b9dedd.Linux.g++', { status: 1, stderr: 'Segmentation fault', stdout: '' })
		const compiler = selectMainCompiler(wasmCompiler, NATIVE_ENVIRONMENT, run)
		expect(() => compiler.compile('{}')).toThrow('/opt/solc --standard-json failed (exit status 1): Segmentation fault')
	})

	test('reports a binary that cannot be started', () => {
		const run: RunCommand = () => ({ error: new Error('spawnSync /missing/solc ENOENT'), status: null, stderr: '', stdout: '' })
		expect(() => selectMainCompiler(wasmCompiler, { [NATIVE_SOLC_PATH_VARIABLE]: '/missing/solc' }, run)).toThrow('/missing/solc --version failed (spawnSync /missing/solc ENOENT)')
	})
})

test('a native binary that reports an unrecognized version is rejected', () => {
	const { run } = fakeRun('nightly', { status: 0, stderr: '', stdout: '{}' })
	expect(() => selectMainCompiler(wasmCompiler, NATIVE_ENVIRONMENT, run)).toThrow('Unrecognized solc version nightly')
})
