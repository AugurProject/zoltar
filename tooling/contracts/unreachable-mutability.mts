import { type Report, text, typeDescription } from './unreachable-ast.mts'
import type { Declaration } from './unreachable-liveness.mts'
import type { StateAnalysis, WriteSite } from './unreachable-state.mts'

export type MutabilityContext = {
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	shouldReport: (file: string) => boolean
	report: Report
	isDelegate: (contract: Declaration) => boolean
	/** Test harnesses and mocks, where saving a storage slot does not matter. */
	isTestFile: (file: string) => boolean
}

/**
 * Contracts whose storage a delegatecall target shares: the targets and their bases. An immutable lives in code, so a
 * delegate reading it would read its own copy instead of the caller's.
 */
function sharedStorage(declarations: ReadonlyMap<number, Declaration>, isDelegate: (contract: Declaration) => boolean): Set<number> {
	const shared = new Set<number>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'contract' || !isDelegate(declaration)) continue
		const bases = declaration.node['linearizedBaseContracts']
		for (const base of Array.isArray(bases) ? bases : []) if (typeof base === 'number') shared.add(base)
	}
	return shared
}

/**
 * Reports value-typed state variables whose only writes are their declared value or the declaring contract's
 * constructor, so they could be `immutable`, or `constant` when the declared value is a constant nothing else replaces.
 * Variables a delegatecall target shares, or that assembly references, need a storage slot and are skipped.
 */
export function reportMutability({ declarations, live, shouldReport, report, isDelegate, isTestFile }: MutabilityContext, analysis: StateAnalysis): void {
	const shared = sharedStorage(declarations, isDelegate)
	const constructorOf = new Map<WriteSite, number | undefined>()
	for (const candidate of declarations.values()) if (candidate.kind === 'function' && text(candidate.node, 'kind') === 'constructor') constructorOf.set(candidate.node, candidate.container)
	for (const declaration of declarations.values()) {
		const { node, container } = declaration
		const sites = analysis.writeSites.get(declaration.id) ?? []
		const type = typeDescription(node, 'typeIdentifier') ?? ''
		const valueType = !/_(?:memory|storage|calldata)/.test(type) && !type.startsWith('t_mapping') && !type.startsWith('t_function')
		if (declaration.kind !== 'variable' || container === undefined || !live.has(declaration.id) || !shouldReport(declaration.file) || isTestFile(declaration.file) || node['constant'] === true || text(node, 'mutability') !== 'mutable') continue
		if (!valueType || sites.length === 0 || shared.has(container) || declarations.get(container)?.node['contractKind'] !== 'contract') continue
		// Only the declaring contract's own constructor may assign an immutable.
		if (!sites.every(site => site === 'initializer' || (constructorOf.has(site) && constructorOf.get(site) === container))) continue
		const written = analysis.writes.get(declaration.id) ?? []
		const constant = sites.length === 1 && sites[0] === 'initializer' && written.every(value => value.kind !== 'varies')
		report(node, 'could-be-immutable', constant ? `state variable ${declaration.name} only ever holds its constant initializer, so it could be constant` : `state variable ${declaration.name} is only assigned during construction, so it could be immutable`)
	}
}
