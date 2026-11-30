interface KnownSourceMapCoverageGapContext {
	readonly maxPreviousLines: number
	readonly linePattern: RegExp
}

export interface KnownSourceMapCoverageGapLineRule {
	readonly currentSourceMatches: number
	readonly linePattern: RegExp
	readonly precededBy?: KnownSourceMapCoverageGapContext
}

interface KnownSourceMapCoverageGapFileRule {
	readonly sourcePath: string
	readonly lineRules: readonly KnownSourceMapCoverageGapLineRule[]
}

// Source-map ranges with adjacent executed PCs but no traceable PC for the line itself.
const knownSourceMapCoverageGaps = [
	{
		sourcePath: 'solidity/contracts/statoblast/EscalationGameSettlement.sol',
		lineRules: [
			{
				currentSourceMatches: 1,
				linePattern: /^require\s*\(\s*[A-Za-z_][A-Za-z0-9_]*\s*!=\s*BinaryOutcomes\.BinaryOutcome\.None,\s*'No outcome'\s*\);$/,
				precededBy: {
					maxPreviousLines: 8,
					linePattern: /^(?:uint256\s+[A-Za-z_][A-Za-z0-9_]*Index,?|function\s+[A-Za-z_][A-Za-z0-9_]*\([^)]*uint256\s+[A-Za-z_][A-Za-z0-9_]*Index,)/,
				},
			},
		],
	},
] satisfies readonly KnownSourceMapCoverageGapFileRule[]

/**
 * Lines in imported compatibility contracts that the repository must not modify and that no input can execute.
 * First-party dead code is deleted instead; only these contracts may be listed here, each with its proof.
 */
export const provenUnreachableImportedLines = [
	{
		sourcePath: 'solidity/contracts/statoblast/openOracle/OpenOracle.sol',
		// A self-dispute that swaps token2 has newAmount2 * oldAmount1 > oldAmount2 * newAmount1. Every accepted
		// escalation keeps newAmount1 >= oldAmount1 (the multiplier is at least 1x, the halt clamp exceeds the old
		// amount, and the halted path adds one), so newAmount2 > oldAmount2 and newAmount2 + protocolFee never
		// falls below oldAmount2. The refund branch for that case cannot run.
		lineRules: [{ currentSourceMatches: 1, linePattern: /^tokenHolder\[disputer\]\[token2\]\s*\+=\s*oldAmount2\s*-\s*token2Needed;$/ }],
	},
] satisfies readonly KnownSourceMapCoverageGapFileRule[]

export const coverageLineExclusions: readonly KnownSourceMapCoverageGapFileRule[] = [...knownSourceMapCoverageGaps, ...provenUnreachableImportedLines]
