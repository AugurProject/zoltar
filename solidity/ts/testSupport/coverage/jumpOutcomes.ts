import type { CoverageProfile } from './bytecodeMatching'
import type { BranchCoverage } from './reporter'
import type { ParsedSourceMapSegment } from './sourceMapParser'

/** A numeric trace-step field such as `pc` or `depth`, given as a number or as a decimal or `0x` string. */
export const parseTraceNumber = (value: unknown): number | undefined => {
	if (typeof value === 'number') return value
	if (typeof value !== 'string') return undefined
	const parsed = value.startsWith('0x') ? Number.parseInt(value, 16) : Number.parseInt(value, 10)
	return Number.isNaN(parsed) ? undefined : parsed
}

export const parseOpValue = (value: unknown): string | undefined => (typeof value === 'string' ? value.toUpperCase() : undefined)

type JumpOutcomes = { readonly segment: ParsedSourceMapSegment; readonly jumped: number; readonly fell: number }

/** Conditional-jump outcomes counted per profile and source segment while one trace is processed. */
export type JumpTally = Map<CoverageProfile, Map<string, JumpOutcomes>>

/**
 * Whether a `JUMPI` fell through to the next instruction rather than jumping, judged by the next step in the same frame.
 * Any other step, or a `JUMPI` whose frame ends there, gives `undefined`.
 */
export const jumpFellThrough = (step: Readonly<Record<string, unknown>>, next: Readonly<Record<string, unknown>> | undefined): boolean | undefined => {
	const pc = parseTraceNumber(step['pc'])
	if (parseOpValue(step['op']) !== 'JUMPI' || next === undefined || pc === undefined || parseTraceNumber(next['depth']) !== parseTraceNumber(step['depth'])) return undefined
	const nextPc = parseTraceNumber(next['pc'])
	return nextPc === undefined ? undefined : nextPc === pc + 1
}

export const tallyJump = (tally: JumpTally, profile: CoverageProfile, key: string, segment: ParsedSourceMapSegment, fellThrough: boolean): void => {
	const jumps = tally.get(profile) ?? new Map<string, JumpOutcomes>()
	tally.set(profile, jumps)
	const outcomes = jumps.get(key) ?? { segment, jumped: 0, fell: 0 }
	jumps.set(key, fellThrough ? { ...outcomes, fell: outcomes.fell + 1 } : { ...outcomes, jumped: outcomes.jumped + 1 })
}

/**
 * Adds a trace's jump outcomes to the branch coverage under the source range each jump maps to, so the unreachable-code
 * scanner can compare those ranges with the conditions in the source. Segments `locate` cannot place, such as those in
 * test harnesses excluded from coverage, are skipped.
 */
export const recordJumpTally = async (tally: JumpTally, branches: BranchCoverage, locate: (profile: CoverageProfile, segment: ParsedSourceMapSegment) => Promise<{ readonly file: string; readonly line: number } | undefined>): Promise<void> => {
	for (const [profile, jumps] of tally) {
		for (const { segment, jumped, fell } of jumps.values()) {
			const location = await locate(profile, segment)
			if (location === undefined) continue
			const fileBranches = branches.get(location.file) ?? new Map()
			branches.set(location.file, fileBranches)
			const key = `${segment.sourceOffset}:${segment.sourceLength}`
			const existing = fileBranches.get(key)
			fileBranches.set(key, { line: location.line, offset: segment.sourceOffset, length: segment.sourceLength, jumped: (existing?.jumped ?? 0) + jumped, fell: (existing?.fell ?? 0) + fell })
		}
	}
}
