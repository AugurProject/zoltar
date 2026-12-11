import { tmpdir } from 'node:os'
import { fileURLToPath } from 'node:url'
import { mkdir, mkdtemp, readFile, rm, writeFile } from 'node:fs/promises'
import { join, relative } from 'node:path'
import { runBunTestProcess } from './run-bun-test-process.mts'
import { createBalancedTestShards, discoverTestFiles, toBunTestPath } from './test-discovery.mts'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { type BranchOutcomes, emitBranchRecords } from '../../solidity/ts/testSupport/coverage/reporter'

const coverageDirectory = join(process.cwd(), 'solidity', 'coverage')
const summaryPath = join(coverageDirectory, 'coverage-summary.json')
const lcovPath = join(coverageDirectory, 'lcov.info')

interface SolidityCoverageFileSummary {
	readonly file: string
	readonly totalLines: number
	readonly coveredLines: number
	readonly lineHits: Record<string, number>
	readonly branchHits: Record<string, BranchOutcomes>
}

interface SolidityCoverageSummary {
	readonly totalLines: number
	readonly totalCoveredLines: number
	readonly files: Record<string, SolidityCoverageFileSummary>
}

const parseCoverageFileSummary = (value: unknown): SolidityCoverageFileSummary | undefined => {
	if (!isPlainRecord(value)) return undefined
	const file = value['file']
	const totalLines = value['totalLines']
	const coveredLines = value['coveredLines']
	const lineHitsValue = value['lineHits']
	if (typeof file !== 'string') return undefined
	if (typeof totalLines !== 'number') return undefined
	if (typeof coveredLines !== 'number') return undefined
	if (!isPlainRecord(lineHitsValue)) return undefined
	const lineHits: Record<string, number> = {}
	for (const [line, hitCount] of Object.entries(lineHitsValue)) {
		if (typeof hitCount !== 'number') return undefined
		lineHits[line] = hitCount
	}
	const branchHitsValue = value['branchHits'] ?? {}
	if (!isPlainRecord(branchHitsValue)) return undefined
	const branchHits: Record<string, BranchOutcomes> = {}
	for (const [key, outcomes] of Object.entries(branchHitsValue)) {
		const parsed = parseBranchOutcomes(outcomes)
		if (parsed === undefined) return undefined
		branchHits[key] = parsed
	}
	return { file, totalLines, coveredLines, lineHits, branchHits }
}

const parseBranchOutcomes = (value: unknown): BranchOutcomes | undefined => {
	if (!isPlainRecord(value)) return undefined
	const { line, offset, length, jumped, fell } = value
	if (typeof line !== 'number' || typeof offset !== 'number' || typeof length !== 'number' || typeof jumped !== 'number' || typeof fell !== 'number') return undefined
	return { line, offset, length, jumped, fell }
}

const parseCoverageSummary = (value: unknown): SolidityCoverageSummary | undefined => {
	if (!isPlainRecord(value)) return undefined
	const totalLines = value['totalLines']
	const totalCoveredLines = value['totalCoveredLines']
	const filesValue = value['files']
	if (typeof totalLines !== 'number') return undefined
	if (typeof totalCoveredLines !== 'number') return undefined
	if (!isPlainRecord(filesValue)) return undefined
	const files: Record<string, SolidityCoverageFileSummary> = {}
	for (const [absoluteFile, fileSummaryValue] of Object.entries(filesValue)) {
		const fileSummary = parseCoverageFileSummary(fileSummaryValue)
		if (fileSummary === undefined) return undefined
		files[absoluteFile] = fileSummary
	}
	return { totalLines, totalCoveredLines, files }
}

const readCoverageSummary = async (reportPath: string): Promise<SolidityCoverageSummary | undefined> => {
	let rawSummary: string
	try {
		rawSummary = await readFile(reportPath, 'utf8')
	} catch (error) {
		if (!(error instanceof Error) || !('code' in error) || error.code !== 'ENOENT') throw error
		return undefined
	}
	return parseCoverageSummary(JSON.parse(rawSummary))
}

export async function readCompletedSolidityCoverage(directory: string) {
	await readFile(join(directory, 'complete'), 'utf8')
	const summary = await readCoverageSummary(join(directory, 'coverage-summary.json'))
	if (summary === undefined) throw new Error(`Missing or invalid completed Solidity coverage summary in ${directory}`)
	await readFile(join(directory, 'lcov.info'), 'utf8')
	return summary
}

const recomputeCoverageSummaryTotals = (files: Record<string, SolidityCoverageFileSummary>): SolidityCoverageSummary => {
	let totalLines = 0
	let totalCoveredLines = 0
	const summaries: Record<string, SolidityCoverageFileSummary> = {}
	for (const [absoluteFile, fileSummary] of Object.entries(files)) {
		const totalLinesInFile = Object.keys(fileSummary.lineHits).length
		const coveredLines = Object.values(fileSummary.lineHits).filter(hitCount => hitCount > 0).length
		summaries[absoluteFile] = {
			file: fileSummary.file,
			totalLines: totalLinesInFile,
			coveredLines,
			lineHits: fileSummary.lineHits,
			branchHits: fileSummary.branchHits,
		}
		totalLines += totalLinesInFile
		totalCoveredLines += coveredLines
	}
	return { totalLines, totalCoveredLines, files: summaries }
}

const mergeCoverageSummaries = (first: SolidityCoverageSummary | undefined, second: SolidityCoverageSummary): SolidityCoverageSummary => {
	if (first === undefined) return second
	const files: Record<string, SolidityCoverageFileSummary> = {}
	for (const summary of [first, second]) {
		for (const [absoluteFile, fileSummary] of Object.entries(summary.files)) {
			const existing = files[absoluteFile]
			const lineHits = { ...(existing?.lineHits ?? {}) }
			for (const [line, hitCount] of Object.entries(fileSummary.lineHits)) lineHits[line] = (lineHits[line] ?? 0) + hitCount
			const branchHits = { ...(existing?.branchHits ?? {}) }
			for (const [key, outcomes] of Object.entries(fileSummary.branchHits)) {
				const previous = branchHits[key]
				branchHits[key] = previous === undefined ? outcomes : { ...outcomes, jumped: previous.jumped + outcomes.jumped, fell: previous.fell + outcomes.fell }
			}
			files[absoluteFile] = {
				file: fileSummary.file,
				totalLines: 0,
				coveredLines: 0,
				lineHits,
				branchHits,
			}
		}
	}
	return recomputeCoverageSummaryTotals(files)
}

const emitLcov = (summary: SolidityCoverageSummary): string => {
	const lines: string[] = []
	const fileSummaries = Object.values(summary.files).sort((first, second) => first.file.localeCompare(second.file))
	for (const fileSummary of fileSummaries) {
		lines.push(`SF:${relative(process.cwd(), fileSummary.file)}`)
		const lineEntries = Object.entries(fileSummary.lineHits).sort((first, second) => Number.parseInt(first[0], 10) - Number.parseInt(second[0], 10))
		for (const [line, hitCount] of lineEntries) lines.push(`DA:${line},${hitCount}`)
		lines.push(`LF:${fileSummary.totalLines}`)
		lines.push(`LH:${fileSummary.coveredLines}`)
		lines.push(...emitBranchRecords(Object.values(fileSummary.branchHits)))
		lines.push('end_of_record')
	}
	return `${lines.join('\n')}\n`
}

const writeCoverageSummary = async (summary: SolidityCoverageSummary): Promise<void> => {
	await mkdir(coverageDirectory, { recursive: true })
	await writeFile(summaryPath, `${JSON.stringify(summary, null, 2)}\n`)
	await writeFile(lcovPath, emitLcov(summary))
}

const bytecodeCoverageWeights = new Map<string, number>([
	['solidity/ts/tests/statoblast/forkMigrationEntry.test.ts', 4],
	['solidity/ts/tests/statoblast/forkMigrationMultiPool.test.ts', 2],
	['solidity/ts/tests/statoblast/forkMigrationRecovery.test.ts', 2],
	['solidity/ts/tests/statoblast/forkMigrationVault.test.ts', 7],
	['solidity/ts/tests/statoblast/forkMigrationClaims.test.ts', 2],
	['solidity/ts/tests/escalationGame/attritionMath.test.ts', 1],
	['solidity/ts/tests/escalationGame/continuationTies.test.ts', 2],
	['solidity/ts/tests/escalationGame/entryPointGuards.test.ts', 2],
	['solidity/ts/tests/escalationGame/forkCarryClaims.test.ts', 2],
	['solidity/ts/tests/escalationGame/carriedClaimPayouts.test.ts', 3],
	['solidity/ts/tests/escalationGame/lifecycleGuards.test.ts', 2],
	['solidity/ts/tests/escalationGame/localAccounting.test.ts', 2],
	['solidity/ts/tests/escalationGame/recursiveCarry.test.ts', 3],
	['solidity/ts/tests/escalationGame/winnerRewards.test.ts', 1],
	['solidity/ts/tests/statoblast/escalationMigration.test.ts', 18],
	['solidity/ts/tests/statoblastInvariant.test.ts', 12],
	['solidity/ts/tests/priceOracleSecurity.test.ts', 10],
	['solidity/ts/tests/openOracleDispute.test.ts', 5],
])

export async function discoverSolidityBytecodeTestFiles(repositoryRoot = process.cwd()) {
	const files = await discoverTestFiles(repositoryRoot, ['solidity/ts'])
	return files.filter(file => file.startsWith('solidity/ts/tests/'))
}

export async function createSolidityBytecodeTestShards(repositoryRoot = process.cwd(), shardCount = 2) {
	const files = await discoverSolidityBytecodeTestFiles(repositoryRoot)
	const weightedFiles = files.map(filePath => ({ filePath, weight: bytecodeCoverageWeights.get(filePath) ?? 1 })).sort((left, right) => right.weight - left.weight || left.filePath.localeCompare(right.filePath))
	return createBalancedTestShards(weightedFiles, shardCount).map(shard => shard.files)
}

/**
 * Returns the 1-based shard requested with `--shard N` or `--shard=N`, or undefined to run every shard.
 * An incomplete or malformed selector is rejected rather than silently widening or narrowing coverage.
 */
export function parseCoverageShardNumber(args: readonly string[], shardCount: number) {
	let shardValue: string | undefined
	for (const [index, arg] of args.entries()) {
		let value: string | undefined
		if (arg === '--shard') {
			value = args[index + 1]
			if (value === undefined || value.startsWith('-')) throw new Error('--shard requires a shard number')
		} else if (arg.startsWith('--shard=')) {
			value = arg.slice('--shard='.length)
		} else {
			continue
		}
		if (shardValue !== undefined) throw new Error('--shard may be given only once')
		shardValue = value
	}
	if (shardValue === undefined) return undefined
	if (!/^[1-9][0-9]*$/.test(shardValue)) throw new Error(`Invalid Solidity bytecode coverage shard: ${shardValue}`)
	const shardNumber = Number(shardValue)
	if (shardNumber > shardCount) throw new Error(`Unknown Solidity bytecode coverage shard: ${shardValue} (expected 1-${shardCount.toString()})`)
	return shardNumber
}

if (import.meta.main) {
	const testShards = await createSolidityBytecodeTestShards()
	const shardNumber = parseCoverageShardNumber(process.argv.slice(2), testShards.length)
	let selectedShards = testShards
	if (shardNumber !== undefined) {
		const selectedShard = testShards[shardNumber - 1]
		if (selectedShard === undefined) throw new Error(`Unknown Solidity bytecode coverage shard: ${shardNumber.toString()}`)
		selectedShards = [selectedShard]
	}

	let mergedSummary: SolidityCoverageSummary | undefined

	for (const testShard of selectedShards) {
		const shardIndex = testShards.indexOf(testShard) + 1
		console.log(`Running Solidity bytecode coverage shard ${shardIndex}/${testShards.length}`)
		const directory = await mkdtemp(join(tmpdir(), 'zoltar-solidity-coverage-'))
		try {
			const exitCode = await runBunTestProcess({
				// Trace collection makes large gas-regression fixtures exceed the ordinary five-minute test budget.
				cmd: [process.execPath, 'test', '--preload', fileURLToPath(new URL('./finalize-solidity-coverage.mts', import.meta.url)), '--timeout', '1200000', ...testShard.map(toBunTestPath)],
				env: {
					...Bun.env,
					SOLIDITY_BYTECODE_COVERAGE: '1',
					SOLIDITY_BYTECODE_COVERAGE_DIRECTORY: directory,
				},
			})
			if (exitCode !== 0) throw new Error(`Coverage shard ${shardIndex} exited with status ${exitCode}`)
			mergedSummary = mergeCoverageSummaries(mergedSummary, await readCompletedSolidityCoverage(directory))
		} finally {
			await rm(directory, { recursive: true, force: true })
		}
	}
	if (mergedSummary !== undefined) await writeCoverageSummary(mergedSummary)
}
