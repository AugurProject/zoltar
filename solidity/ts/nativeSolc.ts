import { spawnSync } from 'node:child_process'

/**
 * Optional native `solc` for the main compiler pass.
 *
 * The WASM build in the `solc` package takes minutes for the viaIR pass, and the native binary of the same release
 * produces identical standard-JSON output several times faster. `ZOLTAR_SOLC_NATIVE_PATH` opts in (CI sets it after
 * a checksum-verified download). The binary must report the same release and commit as the pinned WASM compiler, and
 * the WASM version string stays the recorded compiler identity, so cache keys, artifacts and explorer verification do
 * not depend on which build compiled them.
 */

export const NATIVE_SOLC_PATH_VARIABLE = 'ZOLTAR_SOLC_NATIVE_PATH'

type SolcCompiler = {
	compile(input: string): string
	version(): string
}

type RunResult = { readonly status: number | null; readonly stdout: string; readonly stderr: string; readonly error?: Error | undefined }
export type RunCommand = (binaryPath: string, args: readonly string[], input: string | undefined) => RunResult

// Standard-JSON output for the full protocol is tens of megabytes.
const MAXIMUM_OUTPUT_BYTES = 1024 * 1024 * 1024

const runCommand: RunCommand = (binaryPath, args, input) => {
	const result = spawnSync(binaryPath, args, { encoding: 'utf8', input, maxBuffer: MAXIMUM_OUTPUT_BYTES })
	return { error: result.error, status: result.status, stderr: result.stderr, stdout: result.stdout }
}

/** `0.8.39+commit.ce47f2c8.Emscripten.clang` and `0.8.39+commit.ce47f2c8.Linux.g++` share `0.8.39+commit.ce47f2c8`. */
function solcRelease(version: string) {
	const match = /^(\d+\.\d+\.\d+\+commit\.[0-9a-f]+)/.exec(version)
	if (match?.[1] === undefined) throw new Error(`Unrecognized solc version ${version}`)
	return match[1]
}

function describeFailure(binaryPath: string, args: readonly string[], result: RunResult) {
	const reason = result.error?.message ?? `exit status ${String(result.status)}`
	return `${binaryPath} ${args.join(' ')} failed (${reason})${result.stderr.trim() === '' ? '' : `: ${result.stderr.trim()}`}`
}

function createNativeSolcCompiler(binaryPath: string, wasmCompiler: SolcCompiler, run: RunCommand = runCommand): SolcCompiler {
	const versionResult = run(binaryPath, ['--version'], undefined)
	if (versionResult.error !== undefined || versionResult.status !== 0) throw new Error(describeFailure(binaryPath, ['--version'], versionResult))
	const reported = /Version:\s*(\S+)/.exec(versionResult.stdout)?.[1]
	if (reported === undefined) throw new Error(`${binaryPath} --version did not report a version: ${versionResult.stdout}`)
	const expected = wasmCompiler.version()
	if (solcRelease(reported) !== solcRelease(expected)) throw new Error(`${NATIVE_SOLC_PATH_VARIABLE} points to solc ${reported}, but the pinned compiler is ${expected}. Install the matching native release or unset ${NATIVE_SOLC_PATH_VARIABLE}.`)
	return {
		compile: input => {
			const result = run(binaryPath, ['--standard-json'], input)
			if (result.error !== undefined || result.status !== 0) throw new Error(describeFailure(binaryPath, ['--standard-json'], result))
			return result.stdout
		},
		version: () => expected,
	}
}

export function selectMainCompiler(wasmCompiler: SolcCompiler, environment: Readonly<Record<string, string | undefined>> = process.env, run: RunCommand = runCommand): SolcCompiler {
	const binaryPath = environment[NATIVE_SOLC_PATH_VARIABLE]
	if (binaryPath === undefined || binaryPath === '') return wasmCompiler
	return createNativeSolcCompiler(binaryPath, wasmCompiler, run)
}
