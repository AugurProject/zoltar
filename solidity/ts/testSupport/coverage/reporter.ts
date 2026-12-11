import * as path from 'node:path'
import { promises as fs } from 'node:fs'
import type { SolidityBytecodeCoverageConfig } from './coverageConfig'

/** How often each conditional jump went each way, by absolute source file and `offset:length` of the source range it maps to. */
export type BranchCoverage = Map<string, Map<string, BranchOutcomes>>
export type BranchOutcomes = { readonly line: number; readonly offset: number; readonly length: number; readonly jumped: number; readonly fell: number }

interface SolidityCoverageFileSummary {
	readonly file: string
	readonly totalLines: number
	readonly coveredLines: number
	readonly lineHits: Record<string, number>
	readonly branchHits?: Record<string, BranchOutcomes>
}

/**
 * LCOV branch records for a file's conditional jumps. Each jump is one block whose number is the byte offset of its
 * source range; its two branches are twice the range length, plus 0 for the jump taken and 1 for falling through.
 */
export const emitBranchRecords = (branches: Iterable<BranchOutcomes>): string[] => {
	const sorted = [...branches].sort((first, second) => first.offset - second.offset || first.length - second.length)
	const lines = sorted.flatMap(branch => [`BRDA:${branch.line},${branch.offset},${branch.length * 2},${branch.jumped}`, `BRDA:${branch.line},${branch.offset},${branch.length * 2 + 1},${branch.fell}`])
	if (sorted.length === 0) return lines
	const covered = sorted.reduce((total, branch) => total + (branch.jumped > 0 ? 1 : 0) + (branch.fell > 0 ? 1 : 0), 0)
	return [...lines, `BRF:${sorted.length * 2}`, `BRH:${covered}`]
}

interface SolidityCoverageSummary {
	readonly totalLines: number
	readonly totalCoveredLines: number
	readonly files: Record<string, SolidityCoverageFileSummary>
}

const computeTotals = (coverage: Map<string, Map<number, number>>, branches: BranchCoverage): SolidityCoverageSummary => {
	const fileSummaries: Record<string, SolidityCoverageFileSummary> = {}
	let totalLines = 0
	let totalCoveredLines = 0

	for (const [absoluteFile, fileCoverage] of coverage.entries()) {
		let coveredLines = 0
		const lineHits: Record<string, number> = {}
		for (const [line, hitCount] of fileCoverage.entries()) {
			lineHits[`${line}`] = hitCount
			if (hitCount > 0) coveredLines++
		}
		const totalLinesInFile = fileCoverage.size
		const fileBranches = branches.get(absoluteFile)
		fileSummaries[absoluteFile] = {
			file: absoluteFile,
			totalLines: totalLinesInFile,
			coveredLines,
			lineHits,
			...(fileBranches === undefined ? {} : { branchHits: Object.fromEntries(fileBranches) }),
		}
		totalLines += totalLinesInFile
		totalCoveredLines += coveredLines
	}

	return {
		totalLines,
		totalCoveredLines,
		files: fileSummaries,
	}
}

const emitLcov = (coverage: Map<string, Map<number, number>>, config: SolidityBytecodeCoverageConfig, branches: BranchCoverage): string => {
	const lines: string[] = []

	for (const [absoluteFile, fileCoverage] of coverage) {
		lines.push(`SF:${path.relative(config.rootPath, absoluteFile)}`)

		const lineEntries = [...fileCoverage.entries()].sort((first, second) => first[0] - second[0])
		for (const [line, hitCount] of lineEntries) lines.push(`DA:${line},${hitCount}`)

		const totalLines = fileCoverage.size
		const coveredLines = [...fileCoverage.values()].filter(count => count > 0).length
		lines.push(`LF:${totalLines}`)
		lines.push(`LH:${coveredLines}`)
		lines.push(...emitBranchRecords(branches.get(absoluteFile)?.values() ?? []))
		lines.push('end_of_record')
	}

	return `${lines.join('\n')}\n`
}

export const writeCoverageArtifacts = async (coverage: Map<string, Map<number, number>>, config: SolidityBytecodeCoverageConfig, branches: BranchCoverage = new Map()): Promise<void> => {
	await fs.mkdir(config.coverageDirectory, { recursive: true })

	const lcovOutput = emitLcov(coverage, config, branches)
	await fs.writeFile(config.lcovPath, lcovOutput)

	const summary = computeTotals(coverage, branches)
	await fs.writeFile(config.summaryPath, `${JSON.stringify(summary, null, 2)}\n`)
}
