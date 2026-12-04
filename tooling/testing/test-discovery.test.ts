import { describe, expect, test } from 'bun:test'
import { mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { getTimingContextPaths, getWeightedTestFiles, KNOWN_FILE_WEIGHTS, parseShardOption } from './run-balanced-test-shard.mts'
import { createSolidityBytecodeTestShards, discoverSolidityBytecodeTestFiles, parseCoverageShardNumber, readCompletedSolidityCoverage } from './run-solidity-bytecode-coverage.mts'
import { TEST_BUILD_TARGET_IDS } from '../ui/tests.mts'
import { createBalancedTestShards, discoverTestFiles, discoverTestFilesForDomain, EXPLICIT_TEST_TIER_FILES, getDefaultTestParallelism, hasExplicitTestPath, isExplicitTestPath, isTestSourceFile, MAXIMUM_TEST_PARALLELISM, toBunTestPath } from './test-discovery.mts'
import {
	createTestFingerprints,
	createTestTimingObservation,
	haveExactManifestUnion,
	createTestTimingReport,
	filterTestTimingHistory,
	getHistoricalTestWeights,
	MAXIMUM_TIMING_SAMPLES,
	mergeTestTimingHistory,
	parseJunitTestCaseSeconds,
	validateJunitDocument,
	readTestTimingHistory,
	renderTestTimingMarkdown,
	TEST_TIMING_HISTORY_VERSION,
	type TestTimingHistory,
} from './test-timings.mts'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'

describe('canonical test discovery', () => {
	test('validate owns comprehensive local checks and browser smoke', async () => {
		const packageManifest: unknown = JSON.parse(await readFile('package.json', 'utf8'))
		if (!isPlainRecord(packageManifest) || !isPlainRecord(packageManifest['scripts'])) throw new Error('package.json must define scripts')
		const scripts = packageManifest['scripts']
		expect(scripts['test:all']).toBe('bun run validate')
		const validate = scripts['validate']
		if (typeof validate !== 'string') throw new Error('package.json must define validate')
		expect(validate.split(' && ')).toEqual(['bun run projects:test --group complete-validation', 'bun run projects:check --group complete-validation', 'bun run test:browser:smoke'])
		const preflight = scripts['test:preflight']
		if (typeof preflight !== 'string') throw new Error('package.json must define test:preflight')
		const preflightFiles = preflight
			.split(' ')
			.filter(isTestSourceFile)
			.map(file => file.replace(/^\.\//, ''))
		expect(preflightFiles.length).toBeGreaterThan(0)
		expect(await discoverTestFiles()).toEqual(expect.arrayContaining(preflightFiles))
		const preparedApplicationTests = await getWeightedTestFiles(undefined, 'application', true)
		expect(preparedApplicationTests.filter(file => preflightFiles.includes(file.filePath))).toEqual([])
	})

	test('local and CI discovery include source, shared, and stateful tests exactly once', async () => {
		const canonicalFiles = await discoverTestFiles()
		const weightedFiles = await getWeightedTestFiles()
		const weightedPaths = weightedFiles.map(file => file.filePath).sort((left, right) => left.localeCompare(right))

		expect(weightedPaths).toEqual(canonicalFiles)
		expect(canonicalFiles).toContain('tooling/testing/testnetwork.test.ts')
		expect(canonicalFiles).toContain('shared/core/ts/evm/ethereum.test.ts')
		expect(canonicalFiles).toContain('solidity/ts/tests/statoblast/securityPoolCommitmentStateful.test.ts')
		expect(canonicalFiles).not.toContain('tooling/ui/browserSmoke.test.ts')
		expect(canonicalFiles).not.toContain('tooling/ui/productionBuild.test.ts')
		expect(canonicalFiles).not.toContain('tooling/ui/layoutAudit.test.ts')
		expect(canonicalFiles.some(file => file.includes('/js/'))).toBe(false)
		expect(new Set(canonicalFiles).size).toBe(canonicalFiles.length)
		for (const weightedPath of KNOWN_FILE_WEIGHTS.keys()) expect(canonicalFiles).toContain(weightedPath)
	})

	test('the explicit browser smoke tier sequentially owns every test excluded from root discovery', async () => {
		const packageManifest: unknown = JSON.parse(await readFile('package.json', 'utf8'))
		if (!isPlainRecord(packageManifest) || !isPlainRecord(packageManifest['scripts'])) throw new Error('package.json must define scripts')
		const smokeCommand = packageManifest['scripts']['test:browser:smoke']
		if (typeof smokeCommand !== 'string') throw new Error('package.json must define test:browser:smoke')

		const smokeTestCommands = smokeCommand.split(' && ').filter(command => command.startsWith('bun ./tooling/testing/bun-test.mts '))
		expect(smokeTestCommands).toEqual([
			'bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup-ui.ts tooling/ui/browserSmoke.test.ts',
			'bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup-ui.ts tooling/ui/layoutAudit.test.ts',
			'bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup-ui.ts tooling/ui/productionBuild.test.ts',
		])
		expect(smokeTestCommands.map(command => command.split(' ').at(-1)).sort()).toEqual([...EXPLICIT_TEST_TIER_FILES].sort())
	})

	test('canonical root tests do not launch the shared Chromium binary', async () => {
		const canonicalFiles = await discoverTestFiles()
		const chromiumLaunchers: string[] = []
		const chromiumResolver = ['const chromiumPath', ' = getChromiumPath()'].join('')
		const chromiumSpawn = ['Bun.spawn([', 'chromiumPath'].join('')
		for (const filePath of canonicalFiles) {
			const source = await readFile(filePath, 'utf8')
			if (source.includes(chromiumResolver) && source.includes(chromiumSpawn)) chromiumLaunchers.push(filePath)
		}
		expect(chromiumLaunchers).toEqual([])
	})

	test('Bun default discovery ignores every generated UI test tree', async () => {
		const bunfig = await readFile('bunfig.toml', 'utf8')
		for (const packageId of TEST_BUILD_TARGET_IDS) {
			expect(bunfig).toContain(`ui/${packageId}/js/tests/**`)
		}
	})

	test('application and Solidity domains partition canonical root discovery', async () => {
		const canonicalFiles = await discoverTestFiles()
		const applicationFiles = await discoverTestFilesForDomain('application')
		const solidityFiles = await discoverTestFilesForDomain('solidity')

		expect(applicationFiles.every(filePath => !filePath.startsWith('solidity/ts/'))).toBe(true)
		expect(solidityFiles.every(filePath => filePath.startsWith('solidity/ts/'))).toBe(true)
		expect([...applicationFiles, ...solidityFiles].sort((left, right) => left.localeCompare(right))).toEqual(canonicalFiles)
	})

	test('eight Solidity shards own every test exactly once, including all fork migration slices', async () => {
		const weightedFiles = await getWeightedTestFiles(undefined, 'solidity')
		const shards = createBalancedTestShards(weightedFiles, 8)
		const files = shards.flatMap(shard => shard.files)
		expect([...files].sort()).toEqual([...(await discoverTestFilesForDomain('solidity'))].sort())
		expect(new Set(files).size).toBe(files.length)
		expect(shards.every(shard => shard.files.length > 0)).toBe(true)
		for (const slice of ['Entry', 'MultiPool', 'Recovery', 'Vault', 'Claims']) {
			expect(files).toContain(`solidity/ts/tests/statoblast/forkMigration${slice}.test.ts`)
		}
		for (const suite of ['Delivery', 'Redemption', 'ReportingFork']) expect(files).toContain(`solidity/ts/tests/statoblast/securityPool${suite}.test.ts`)
		expect(files).not.toContain('solidity/ts/tests/statoblast/forkMigrationShares.test.ts')
		expect(files).not.toContain('solidity/ts/tests/statoblast/forkMigration.test.ts')
	})

	test('domain timing fingerprints cover the workspace lockfile and preload', () => {
		expect(getTimingContextPaths('application')).toEqual(['bun-test-setup.ts', 'bunfig.toml', 'bun.lock', 'tooling/testing/run-bun-test-process.mts', 'tooling/testing/test-timings.mts', 'bun-test-setup-ui.ts'])
		expect(getTimingContextPaths('solidity')).toEqual(['bun-test-setup.ts', 'bunfig.toml', 'bun.lock', 'tooling/testing/run-bun-test-process.mts', 'tooling/testing/test-timings.mts', '.github/workflows/test-domains.yml', 'solidity/ts/testSupport/simulator/AnvilWindowEthereum.ts'])
	})

	test('bytecode coverage dynamically shards the complete Solidity source set', async () => {
		const expectedFiles = await discoverSolidityBytecodeTestFiles()
		const shards = await createSolidityBytecodeTestShards(process.cwd(), 2)
		const shardedFiles = shards.flat().sort((left, right) => left.localeCompare(right))

		expect(shardedFiles).toEqual(expectedFiles)
		expect(shardedFiles).toContain('solidity/ts/tests/openOracleDispute.test.ts')
		expect(shardedFiles).toContain('solidity/ts/tests/statoblast/securityPoolCommitmentStateful.test.ts')
		expect(new Set(shardedFiles).size).toBe(shardedFiles.length)
		expect(shards.every(shard => shard.length > 0)).toBe(true)
	})

	test('bytecode coverage shard selection rejects incomplete or malformed selectors', () => {
		expect(parseCoverageShardNumber([], 2)).toBeUndefined()
		expect(parseCoverageShardNumber(['--shard', '2'], 2)).toBe(2)
		expect(parseCoverageShardNumber(['--shard=1'], 2)).toBe(1)
		expect(() => parseCoverageShardNumber(['--shard'], 2)).toThrow('--shard requires a shard number')
		expect(() => parseCoverageShardNumber(['--shard', '--bail'], 2)).toThrow('--shard requires a shard number')
		expect(() => parseCoverageShardNumber(['--shard='], 2)).toThrow('Invalid Solidity bytecode coverage shard')
		expect(() => parseCoverageShardNumber(['--shard', '2junk'], 2)).toThrow('Invalid Solidity bytecode coverage shard')
		expect(() => parseCoverageShardNumber(['--shard', '0'], 2)).toThrow('Invalid Solidity bytecode coverage shard')
		expect(() => parseCoverageShardNumber(['--shard', '3'], 2)).toThrow('Unknown Solidity bytecode coverage shard')
		expect(() => parseCoverageShardNumber(['--shard=1', '--shard=2'], 2)).toThrow('--shard may be given only once')
	})

	test('bytecode coverage finalizes a real worker after its last traced operation', async () => {
		const directory = await mkdtemp(join(tmpdir(), 'zoltar-final-coverage-'))
		try {
			const worker = Bun.spawn([process.execPath, 'test', '--preload', './tooling/testing/finalize-solidity-coverage.mts', './solidity/ts/tests/coverage-attribution.test.ts'], {
				env: { ...Bun.env, SOLIDITY_BYTECODE_COVERAGE: '1', SOLIDITY_BYTECODE_COVERAGE_DIRECTORY: directory },
				stdout: 'ignore',
				stderr: 'pipe',
			})
			const output = await new Response(worker.stderr).text()
			if ((await worker.exited) !== 0) throw new Error(output)
			const summary = await readCompletedSolidityCoverage(directory)
			const source = 'solidity/contracts/statoblast/Multicall3.sol'
			const line = (await readFile(source, 'utf8')).split('\n').findIndex(text => text.trim() === 'chainid = block.chainid;') + 1
			expect(line).toBeGreaterThan(0)
			const hits = summary.files[join(process.cwd(), source)]?.lineHits[String(line)]
			expect(hits).toBeGreaterThan(0)
			expect(await readFile(join(directory, 'lcov.info'), 'utf8')).toMatch(new RegExp(`^SF:${source.replaceAll('.', '\\.')}\\n(?:(?!end_of_record).+\\n)*DA:${line},${hits}$`, 'm'))
			// Conditional jumps are recorded by direction, and each record's branch totals match its BRDA entries.
			expect(Object.values(summary.files).some(file => Object.values(file.branchHits).some(branch => branch.jumped + branch.fell > 0))).toBe(true)
			for (const record of (await readFile(join(directory, 'lcov.info'), 'utf8')).split('end_of_record').filter(text => text.includes('BRDA:'))) {
				const taken = [...record.matchAll(/^BRDA:\d+,\d+,\d+,(\d+)$/gm)].map(match => Number(match[1]))
				expect(record).toContain(`BRF:${taken.length}`)
				expect(record).toContain(`BRH:${taken.filter(count => count > 0).length}`)
			}
			await rm(join(directory, 'complete'))
			await expect(readCompletedSolidityCoverage(directory)).rejects.toThrow()
		} finally {
			await rm(directory, { recursive: true, force: true })
		}
	})

	test('fuzz extensions remain discoverable without depending on a particular production model', async () => {
		const directory = await mkdtemp(join(tmpdir(), 'zoltar-fuzz-discovery-'))
		try {
			await writeFile(join(directory, 'model.fuzz.ts'), '')
			await writeFile(join(directory, 'boundary.test.ts'), '')
			expect(await discoverTestFiles(directory, ['.'])).toEqual(['boundary.test.ts', 'model.fuzz.ts'])
		} finally {
			await rm(directory, { recursive: true, force: true })
		}
	})

	test('Bun receives explicit source paths so nonstandard fuzz filenames execute', () => {
		expect(toBunTestPath('solidity/ts/fuzz/model.fuzz.ts')).toBe('./solidity/ts/fuzz/model.fuzz.ts')
		expect(toBunTestPath('./solidity/ts/tests/auction.test.ts')).toBe('./solidity/ts/tests/auction.test.ts')
	})

	test('the local runner clamps concurrency to the CI-proven maximum', () => {
		expect(MAXIMUM_TEST_PARALLELISM).toBe(2)
		expect(getDefaultTestParallelism(128)).toBe(2)
		expect(getDefaultTestParallelism(1)).toBe(1)
	})

	test('explicit source files and directories suppress canonical full-suite injection', () => {
		expect(isExplicitTestPath('solidity/ts/tests/statoblast')).toBe(true)
		expect(isExplicitTestPath('./solidity/ts/fuzz/model.fuzz.ts')).toBe(true)
		expect(isExplicitTestPath('--test-name-pattern')).toBe(false)
		expect(isExplicitTestPath('not-a-repository-path')).toBe(false)
	})

	test('Bun option values are never mistaken for explicit test paths', () => {
		for (const option of ['--test-name-pattern', '--preload', '--reporter', '--coverage-reporter', '--coverage-dir', '--max-concurrency', '--retry', '--seed', '--timeout', '--shard']) {
			expect(hasExplicitTestPath([option, '.'])).toBe(false)
			expect(hasExplicitTestPath([`${option}=.`])).toBe(false)
		}
		expect(hasExplicitTestPath(['--concurrent', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--parallel', '2', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--bail', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--bail', '2', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--path-ignore-patterns', 'ui'])).toBe(false)
		expect(hasExplicitTestPath(['-t', 'scripts'])).toBe(false)
		expect(hasExplicitTestPath(['--grep', 'scripts'])).toBe(false)
		expect(hasExplicitTestPath(['--timings', 'package.json'])).toBe(false)
		expect(hasExplicitTestPath(['--parallel', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--parallel=2', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--changed', 'scripts/test-discovery.test.ts'])).toBe(true)
		expect(hasExplicitTestPath(['--changed=main'])).toBe(false)
		expect(hasExplicitTestPath(['scripts/test-discovery.test.ts'])).toBe(true)
	})

	test('balanced shards reject arguments that can alter their manifest evidence', () => {
		for (const args of [
			['--shard=1/2', '--reporter=junit'],
			['--shard', '1/2', '--test-name-pattern', 'only one'],
			['--shard=1/2', '--reporter-outfile=elsewhere.xml'],
			['--shard=1/2', '--changed=main'],
			['--shard=1/2', '--path-ignore-patterns=ui'],
			['--shard=1/2', '--grep=focused'],
			['--shard=1/2', 'scripts/test-discovery.test.ts'],
		]) {
			expect(() => parseShardOption(args)).toThrow('manifest')
		}
	})

	test('JUnit timings are grouped by source file regardless of attribute order', () => {
		const seconds = parseJunitTestCaseSeconds(`
			<testcase time="2.5" file="./slow.test.ts" name="first" />
			<testcase file="slow.test.ts" name="second" time="1.25" />
			<testcase file="fast&amp;safe.test.ts" time="0.5" />
		`)
		expect(Object.fromEntries(seconds)).toEqual({ 'fast&safe.test.ts': 0.5, 'slow.test.ts': 3.75 })
	})

	test('JUnit attributes may contain greater-than characters', () => {
		const junit = '<testsuite><testcase name="compares 2 > 1" file="comparison.test.ts" time="0.25" /></testsuite>'
		expect(() => validateJunitDocument(junit)).not.toThrow()
		expect(parseJunitTestCaseSeconds(junit)).toEqual(new Map([['comparison.test.ts', 0.25]]))
	})

	test('exact timing manifests are independent of locale sort order', () => {
		expect(haveExactManifestUnion(['loadingText.test.tsx', 'loadState.test.ts'], ['loadState.test.ts', 'loadingText.test.tsx'])).toBe(true)
		expect(haveExactManifestUnion(['loadState.test.ts', 'loadState.test.ts'], ['loadState.test.ts', 'loadingText.test.tsx'])).toBe(false)
	})

	test('JUnit timing evidence rejects incomplete or partially malformed testcases', () => {
		expect(() => parseJunitTestCaseSeconds('<testcase file="a.test.ts" time="1"/><testcase file="a.test.ts">')).toThrow('incomplete')
		expect(() => parseJunitTestCaseSeconds('<testcase file="a.test.ts" time="1"/><testcase file="b.test.ts" time="bad"/>')).toThrow('time')
	})

	test('JUnit timing evidence requires a complete, correctly nested suite document', () => {
		expect(() => validateJunitDocument('<testsuite><testcase file="a.test.ts" time="1"/></testsuite>')).not.toThrow()
		expect(() => validateJunitDocument('<testsuite><testcase file="a.test.ts" time="1"/>')).toThrow('suite root')
		expect(() => validateJunitDocument('<testsuites><testsuite></testsuites></testsuite>')).toThrow('mismatched')
		expect(() => validateJunitDocument('<testsuite></testsuite> trailing')).toThrow('suite root')
		expect(() => validateJunitDocument('<testsuite></testsuite><testsuite></testsuite>')).toThrow('exactly one')
		expect(() => validateJunitDocument('<testsuite></testsuite><testsuites></testsuites>')).toThrow('exactly one')
	})

	test('observed wall time includes unreported per-file overhead', () => {
		const observation = createTestTimingObservation('<testcase file="slow.test.ts" time="6"/><testcase file="fast.test.ts" time="2"/>', 10, ['slow.test.ts', 'fast.test.ts'])
		const history = mergeTestTimingHistory(undefined, [observation], ['slow.test.ts', 'fast.test.ts'])
		expect(history.samplesByFile).toEqual({ 'fast.test.ts': [3], 'slow.test.ts': [7] })
	})

	test('uses measured file suite time and records skipped-only files', () => {
		const junit = '<testsuites time="9"><testsuite file="slow.test.ts" time="8"><testcase file="slow.test.ts" time="1"/></testsuite><testsuite file="skip.test.ts" time="0.5"><testcase file="skip.test.ts" time="0"><skipped/></testcase></testsuite></testsuites>'
		const observation = createTestTimingObservation(junit, 10, ['slow.test.ts', 'skip.test.ts'])
		expect(observation.skippedOnlyTestFiles).toEqual(['skip.test.ts'])
		expect(observation.executedTestFiles).toEqual(['slow.test.ts'])
		expect(observation.runnerOverheadSeconds).toBe(1)
		expect(mergeTestTimingHistory(undefined, [observation], observation.testFiles).samplesByFile).toEqual({ 'slow.test.ts': [8], 'skip.test.ts': [0.5] })
	})

	test('timing history stays bounded and gives new tests a conservative weight', () => {
		let history: TestTimingHistory = { version: TEST_TIMING_HISTORY_VERSION, samplesByFile: { 'fast.test.ts': [1], 'slow.test.ts': [9] } }
		for (let index = 0; index < MAXIMUM_TIMING_SAMPLES + 2; index += 1) {
			const observation = createTestTimingObservation('<testcase file="fast.test.ts" time="2"/><testcase file="slow.test.ts" time="8"/>', 10, ['fast.test.ts', 'slow.test.ts'])
			history = mergeTestTimingHistory(history, [observation], ['fast.test.ts', 'slow.test.ts'])
		}
		expect(history.samplesByFile['fast.test.ts']).toHaveLength(MAXIMUM_TIMING_SAMPLES)
		expect(getHistoricalTestWeights(history, ['fast.test.ts', 'new.test.ts', 'slow.test.ts'])).toEqual([
			{ filePath: 'fast.test.ts', weight: 2 },
			{ filePath: 'new.test.ts', weight: 8 },
			{ filePath: 'slow.test.ts', weight: 8 },
		])
	})

	test('timing history discards samples after a test environment fingerprint changes', () => {
		const history: TestTimingHistory = {
			version: TEST_TIMING_HISTORY_VERSION,
			fingerprintsByFile: { 'changed.test.ts': 'old' },
			samplesByFile: { 'changed.test.ts': [50, 52, 51] },
		}
		const observation = createTestTimingObservation('<testcase file="changed.test.ts" time="4"/>', 4, ['changed.test.ts'])
		observation.fingerprintsByFile = { 'changed.test.ts': 'new' }

		expect(mergeTestTimingHistory(history, [observation], ['changed.test.ts'])).toEqual({
			version: TEST_TIMING_HISTORY_VERSION,
			fingerprintsByFile: { 'changed.test.ts': 'new' },
			samplesByFile: { 'changed.test.ts': [4] },
		})
	})

	test('stale fingerprints cannot influence shard weights or regression reports', () => {
		const history: TestTimingHistory = {
			version: TEST_TIMING_HISTORY_VERSION,
			fingerprintsByFile: { 'changed.test.ts': 'old' },
			samplesByFile: { 'changed.test.ts': [100, 101, 102] },
		}
		const currentHistory = filterTestTimingHistory(history, { 'changed.test.ts': 'new' })
		expect(currentHistory.samplesByFile).toEqual({})
		expect(getHistoricalTestWeights(currentHistory, ['changed.test.ts'])).toEqual([{ filePath: 'changed.test.ts', weight: 1 }])

		const observation = createTestTimingObservation('<testcase file="changed.test.ts" time="120"/>', 120, ['changed.test.ts'])
		observation.fingerprintsByFile = { 'changed.test.ts': 'new' }
		expect(createTestTimingReport(history, [observation]).regressions).toEqual([])
	})

	test('fully stale timing history falls back to curated file weights', async () => {
		const directory = await mkdtemp(join(tmpdir(), 'zoltar-stale-test-weights-'))
		try {
			const historyPath = join(directory, 'history.json')
			const knownFile = [...KNOWN_FILE_WEIGHTS.keys()][0]
			if (knownFile === undefined) throw new Error('Expected at least one curated test weight')
			await writeFile(historyPath, JSON.stringify({ version: TEST_TIMING_HISTORY_VERSION, fingerprintsByFile: { [knownFile]: 'stale' }, samplesByFile: { [knownFile]: [999] } }))
			const defaultWeights = await getWeightedTestFiles(undefined, 'all')
			const staleWeights = await getWeightedTestFiles(historyPath, 'all')
			expect(staleWeights).toEqual(defaultWeights)
		} finally {
			await rm(directory, { recursive: true })
		}
	})

	test('timing fingerprints include package lockfiles and preload context', async () => {
		const directory = await mkdtemp(join(tmpdir(), 'zoltar-test-fingerprint-'))
		try {
			const testPath = join(directory, 'example.test.ts')
			const lockPath = join(directory, 'bun.lock')
			const preloadPath = join(directory, 'preload.ts')
			await writeFile(testPath, 'test source\n')
			await writeFile(lockPath, 'lock one\n')
			await writeFile(preloadPath, 'preload one\n')
			const initial = await createTestFingerprints([testPath], [lockPath, preloadPath])
			await writeFile(lockPath, 'lock two\n')
			const lockChanged = await createTestFingerprints([testPath], [lockPath, preloadPath])
			await writeFile(preloadPath, 'preload two\n')
			const preloadChanged = await createTestFingerprints([testPath], [lockPath, preloadPath])
			expect(lockChanged[testPath]).not.toBe(initial[testPath])
			expect(preloadChanged[testPath]).not.toBe(lockChanged[testPath])
		} finally {
			await rm(directory, { recursive: true })
		}
	})

	test('a missing timing history is treated as an empty cache', async () => {
		const directory = await mkdtemp(join(tmpdir(), 'zoltar-test-timings-'))
		try {
			expect(await readTestTimingHistory(join(directory, 'missing.json'))).toBeUndefined()
		} finally {
			await rm(directory, { recursive: true })
		}
	})

	test('timing reports flag only established regressions that exceed absolute and relative budgets', () => {
		const history: TestTimingHistory = {
			version: TEST_TIMING_HISTORY_VERSION,
			samplesByFile: {
				'established-slow.test.ts': [20, 21, 19],
				'relative-only.test.ts': [2, 2, 2],
				'sparse.test.ts': [1, 1],
			},
		}
		const observation = createTestTimingObservation('<testcase file="established-slow.test.ts" time="35"/><testcase file="relative-only.test.ts" time="5"/><testcase file="sparse.test.ts" time="30"/>', 70, ['established-slow.test.ts', 'relative-only.test.ts', 'sparse.test.ts'])
		const report = createTestTimingReport(history, [observation])

		expect(report.regressions.map(regression => regression.filePath)).toEqual(['established-slow.test.ts'])
		expect(report.slowestFiles.map(file => file.filePath)).toEqual(['established-slow.test.ts', 'sparse.test.ts', 'relative-only.test.ts'])
		expect(renderTestTimingMarkdown(report)).toContain('Timing regression budget: failed')
	})

	test('timing reports pass without historical regressions', () => {
		const observation = createTestTimingObservation('<testcase file="new.test.ts" time="4"/>', 4, ['new.test.ts'])
		const report = createTestTimingReport(undefined, [observation])

		expect(report.regressions).toEqual([])
		expect(renderTestTimingMarkdown(report)).toContain('Timing regression budget: passed')
	})

	test('timing reports distinguish runner variation from a new regression', () => {
		const history: TestTimingHistory = {
			version: TEST_TIMING_HISTORY_VERSION,
			samplesByFile: {
				'fork-simulation.test.ts': [28, 29, 29.3, 35.6, 29.4],
				'fuzz.test.ts': [27.5, 36.3, 27.3, 27.4, 27.3],
				'new-regression.test.ts': [27.5, 36.3, 27.3, 27.4, 27.3],
			},
		}
		const observation = createTestTimingObservation('<testcase file="fork-simulation.test.ts" time="44.2"/><testcase file="fuzz.test.ts" time="42.3"/><testcase file="new-regression.test.ts" time="52"/>', 138.5, ['fork-simulation.test.ts', 'fuzz.test.ts', 'new-regression.test.ts'])
		const report = createTestTimingReport(history, [observation])

		expect(report.regressions.map(regression => regression.filePath)).toEqual(['new-regression.test.ts'])
		expect(report.timingWarnings.map(warning => warning.filePath)).toEqual(['fork-simulation.test.ts', 'fuzz.test.ts'])
		expect(renderTestTimingMarkdown(report)).toContain('Above median budget, within historical timing tolerance')
	})

	test('timing reports expose shard imbalance and historically unstable files', () => {
		const history: TestTimingHistory = { version: TEST_TIMING_HISTORY_VERSION, samplesByFile: { 'unstable.test.ts': [10, 12, 35] } }
		const observations = [createTestTimingObservation('<testcase file="first.test.ts" time="10"/>', 10, ['first.test.ts']), createTestTimingObservation('<testcase file="second.test.ts" time="30"/>', 30, ['second.test.ts'])]
		const report = createTestTimingReport(history, observations)

		expect(report.shardBalance).toEqual({ fastestSeconds: 10, slowestSeconds: 30, imbalanceRatio: 3 })
		expect(report.unstableFiles.map(file => file.filePath)).toEqual(['unstable.test.ts'])
		expect(renderTestTimingMarkdown(report)).toContain('Shard balance: 10.0s fastest, 30.0s slowest (3.00x)')
		expect(renderTestTimingMarkdown(report)).toContain('Unstable test durations')
	})

	test('timing reports handle a zero-second historical baseline', () => {
		const history: TestTimingHistory = { version: TEST_TIMING_HISTORY_VERSION, samplesByFile: { 'formerly-empty.test.ts': [0, 0, 0] } }
		const observation = createTestTimingObservation('<testcase file="formerly-empty.test.ts" time="11"/>', 11, ['formerly-empty.test.ts'])
		const report = createTestTimingReport(history, [observation])

		expect(report.regressions).toHaveLength(1)
		expect(report.regressions[0]?.increaseRatio).toBe(Number.POSITIVE_INFINITY)
	})
})
