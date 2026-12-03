import { normalizePath } from '../testing/lcov.mts'
import { type AnalyzedSource, child, childList, integer, type Report, type SolcNode, text, walk } from './unreachable-ast.mts'
import type { Declaration } from './unreachable-liveness.mts'

/** Name lookups over the repository's hand-written TypeScript, which deploys contracts and consumes their events. */
export type OffChainEvidence = {
	/** Whether any TypeScript, tests included, names the contract, as deployment code and test fixtures must. */
	isDeployedByName: (contract: string) => boolean
	/** Whether production TypeScript (not tests) names the event, as a decoder or indexer must. */
	isConsumedByName: (event: string) => boolean
}

/** Executed line counts by file, as an LCOV report records them. */
export type LineCoverage = ReadonlyMap<string, ReadonlyMap<number, number>>

/**
 * Builds a lookup for whether any of the given sources names something. Underscores count as boundaries, so generated
 * names such as `statoblast_SecurityPool_SecurityPool` match `SecurityPool`.
 */
export function createNameSearch(sources: readonly string[]): (name: string) => boolean {
	const cache = new Map<string, boolean>()
	return name => {
		const cached = cache.get(name)
		if (cached !== undefined) return cached
		const pattern = new RegExp(`(?<![A-Za-z0-9$])${name.replaceAll('$', '\\$')}(?![A-Za-z0-9$])`)
		const found = sources.some(source => pattern.test(source))
		cache.set(name, found)
		return found
	}
}

/**
 * Executed line counts per repository-relative file, from the `SF:` and `DA:` records of an LCOV report. Paths are
 * normalized like the repository's other coverage tooling. The canonical `parseLcov` also demands function totals,
 * which the Solidity bytecode coverage report does not write, so only line records are read here.
 */
export function lineCoverageFromLcov(report: string, repositoryRoot: string): Map<string, ReadonlyMap<number, number>> {
	const coverage = new Map<string, Map<number, number>>()
	let current: Map<number, number> | undefined
	for (const line of report.split(/\r?\n/)) {
		if (line.startsWith('SF:')) {
			current = new Map()
			coverage.set(normalizePath(line.slice(3), repositoryRoot), current)
		} else if (line.startsWith('DA:') && current !== undefined) {
			const [lineNumber, hits] = line.slice(3).split(',')
			current.set(Number.parseInt(lineNumber ?? '', 10), Number.parseInt(hits ?? '', 10))
		} else if (line === 'end_of_record') current = undefined
	}
	return coverage
}

/** Contracts that Solidity creates itself: `new C(...)`, or `type(C).creationCode` / `runtimeCode` for CREATE2 deployers. */
function deployedBySolidity(sources: readonly AnalyzedSource[]): Set<number> {
	const deployed = new Set<number>()
	for (const { ast } of sources) {
		walk(ast, node => {
			const created = node.nodeType === 'NewExpression' ? child(node, 'typeName') : undefined
			const path = created === undefined ? undefined : (child(created, 'pathNode') ?? created)
			const createdId = path === undefined ? undefined : integer(path, 'referencedDeclaration')
			if (createdId !== undefined) deployed.add(createdId)
			const member = node.nodeType === 'MemberAccess' ? text(node, 'memberName') : undefined
			const typeQuery = member === 'creationCode' || member === 'runtimeCode' ? child(node, 'expression') : undefined
			const queried = typeQuery === undefined ? undefined : childList(typeQuery, 'arguments')[0]
			const queriedId = queried === undefined ? undefined : integer(queried, 'referencedDeclaration')
			if (queriedId !== undefined) deployed.add(queriedId)
			return true
		})
	}
	return deployed
}

export type EvidenceContext = {
	sources: readonly AnalyzedSource[]
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	shouldReport: (file: string) => boolean
	report: Report
	lineOf: (node: SolcNode) => number
}

/**
 * Reports concrete contracts nothing deploys (no Solidity `new` or creation-code use, and no TypeScript names them) and
 * emitted events no production TypeScript reads.
 */
export function reportOffChainEvidence({ sources, declarations, live, shouldReport, report }: EvidenceContext, evidence: OffChainEvidence): void {
	const deployed = deployedBySolidity(sources)
	for (const declaration of declarations.values()) {
		if (!shouldReport(declaration.file)) continue
		const concrete = declaration.kind === 'contract' && text(declaration.node, 'contractKind') === 'contract' && declaration.node['abstract'] !== true
		if (concrete && !deployed.has(declaration.id) && !evidence.isDeployedByName(declaration.name)) report(declaration.node, 'undeployed-contract', `contract ${declaration.name} is never deployed: no Solidity creates it and no TypeScript names it`)
		const liveEvent = declaration.kind === 'event' && live.has(declaration.id) && (declaration.container === undefined || live.has(declaration.container))
		if (liveEvent && !evidence.isConsumedByName(declaration.name)) report(declaration.node, 'unconsumed-event', `event ${declaration.name} is emitted, but no production TypeScript reads it`)
	}
}

const statementTypes = new Set(['ExpressionStatement', 'VariableDeclarationStatement', 'Return', 'RevertStatement', 'EmitStatement', 'IfStatement', 'WhileStatement', 'ForStatement', 'DoWhileStatement', 'TryStatement', 'InlineAssembly', 'Break', 'Continue', 'PlaceholderStatement'])

/**
 * Reports, per live function or modifier, the statements an LCOV report records as never executed: code that can run
 * but that no test runs. Files the report does not cover are skipped.
 */
export function reportNeverExecuted({ declarations, live, shouldReport, report, lineOf }: EvidenceContext, coverage: LineCoverage): void {
	for (const declaration of declarations.values()) {
		const lines = coverage.get(declaration.file)
		const body = child(declaration.node, 'body')
		if (lines === undefined || body === undefined || !live.has(declaration.id) || !shouldReport(declaration.file) || (declaration.kind !== 'function' && declaration.kind !== 'modifier')) continue
		const missed = new Set<number>()
		walk(body, node => {
			if (!statementTypes.has(node.nodeType)) return true
			const line = lineOf(node)
			if (lines.get(line) === 0) missed.add(line)
			return node.nodeType !== 'InlineAssembly'
		})
		if (missed.size === 0) continue
		const sorted = [...missed].sort((left, right) => left - right)
		report(declaration.node, 'never-executed', `${sorted.length} line${sorted.length === 1 ? '' : 's'} in ${declaration.name} never run under the test suite (line ${sorted.join(', ')})`)
	}
}
