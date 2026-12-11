import { promises as fs } from 'node:fs'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import type { UnreachableFinding } from './unreachable-ast.mts'

/**
 * Accepted findings, matched by file, kind, and message so that edits elsewhere in a file do not invalidate them. Numbers
 * in messages, such as the line an earlier statement is on or a call count, are ignored for the same reason.
 */
export type Baseline = readonly BaselineEntry[]
type BaselineEntry = { file: string; kind: string; message: string }

const entryKey = (entry: BaselineEntry) => `${entry.file}\u0000${entry.kind}\u0000${entry.message.replaceAll(/\d+/g, '#')}`

export async function readBaseline(file: string): Promise<Baseline> {
	const parsed: unknown = JSON.parse(await fs.readFile(file, 'utf8'))
	if (!Array.isArray(parsed)) throw new Error(`${file} must hold a JSON array of findings`)
	return parsed.map((entry, index) => {
		if (!isPlainRecord(entry) || typeof entry['file'] !== 'string' || typeof entry['kind'] !== 'string' || typeof entry['message'] !== 'string') throw new Error(`${file} entry ${index} needs string file, kind, and message fields`)
		return { file: entry['file'], kind: entry['kind'], message: entry['message'] }
	})
}

export async function writeBaseline(file: string, findings: readonly UnreachableFinding[]): Promise<void> {
	const entries = findings.map(({ file: path, kind, message }) => ({ file: path, kind, message }))
	await fs.writeFile(file, `${JSON.stringify(entries, undefined, '\t')}\n`)
}

/**
 * Splits findings into those the baseline does not accept and baseline entries that no longer occur. Each entry
 * accepts one finding, so a second identical finding is new.
 */
export function applyBaseline(findings: readonly UnreachableFinding[], baseline: Baseline): { fresh: UnreachableFinding[]; stale: BaselineEntry[] } {
	const remaining = new Map<string, BaselineEntry[]>()
	for (const entry of baseline) remaining.set(entryKey(entry), [...(remaining.get(entryKey(entry)) ?? []), entry])
	const fresh: UnreachableFinding[] = []
	for (const finding of findings) {
		const matches = remaining.get(entryKey(finding))
		if (matches === undefined || matches.length === 0) fresh.push(finding)
		else matches.pop()
	}
	return { fresh, stale: [...remaining.values()].flat() }
}

/** GitHub Actions workflow commands that annotate each finding on its line in a pull request. */
export function githubAnnotations(findings: readonly UnreachableFinding[]): string[] {
	const data = (value: string) => value.replaceAll('%', '%25').replaceAll('\r', '%0D').replaceAll('\n', '%0A')
	const property = (value: string) => data(value).replaceAll(':', '%3A').replaceAll(',', '%2C')
	return findings.map(finding => `::error file=${property(finding.file)},line=${finding.line},col=${finding.column},title=${property(`unreachable Solidity: ${finding.kind}`)}::${data(finding.message)}`)
}

/** A SARIF 2.1.0 log, the format code-scanning services read. */
export function sarifReport(findings: readonly UnreachableFinding[]): string {
	const kinds = [...new Set(findings.map(finding => finding.kind))].sort()
	const log = {
		version: '2.1.0',
		$schema: 'https://json.schemastore.org/sarif-2.1.0.json',
		runs: [
			{
				tool: { driver: { name: 'find-unreachable-solidity', informationUri: 'https://github.com/AugurProject/zoltar', rules: kinds.map(kind => ({ id: kind, shortDescription: { text: kind.replaceAll('-', ' ') } })) } },
				results: findings.map(finding => ({
					ruleId: finding.kind,
					level: 'warning',
					message: { text: finding.message },
					locations: [{ physicalLocation: { artifactLocation: { uri: finding.file }, region: { startLine: finding.line, startColumn: finding.column } } }],
				})),
			},
		],
	}
	return `${JSON.stringify(log, undefined, '\t')}\n`
}
