import { integer, type Report, text, walk } from './unreachable-ast.mts'
import type { Declaration } from './unreachable-liveness.mts'

export type EntryPointContext = {
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	shouldReport: (file: string) => boolean
	report: Report
	isDelegate: (contract: Declaration) => boolean
	/** Selectors live Solidity refers to, through a declaration or a hashed canonical signature. */
	selectors: ReadonlySet<string>
	/** Whether production TypeScript names it, as a UI, bot, or script calling it must. */
	isCalledByName: (name: string) => boolean
	/** Whether any TypeScript, tests included, names it. */
	isNamedAnywhere: (name: string) => boolean
	/** Test harnesses and mocks, whose functions exist for tests to call. */
	isTestFile: (file: string) => boolean
}

/**
 * Reports external and public functions of live concrete contracts that nothing calls: no Solidity refers to them or
 * their selector, and no production TypeScript names them. In test harnesses and mocks, which exist for tests to call,
 * only functions no TypeScript at all names are reported. Functions that implement or override another, or that are
 * virtual, may be called through that declaration instead, and delegatecall targets are routed by the delegate checks.
 */
export function reportUncalledEntryPoints({ declarations, live, shouldReport, report, isDelegate, selectors, isCalledByName, isNamedAnywhere, isTestFile }: EntryPointContext): void {
	const referenced = new Set<number>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'contract' && declaration.container !== undefined) continue
		walk(declaration.node, node => {
			// A function's own definition does not refer to it.
			const id = node.nodeType === 'FunctionDefinition' ? undefined : integer(node, 'referencedDeclaration')
			if (id !== undefined) referenced.add(id)
			return true
		})
	}
	for (const declaration of declarations.values()) {
		const { node } = declaration
		const container = declaration.container === undefined ? undefined : declarations.get(declaration.container)
		const visibility = text(node, 'visibility')
		const baseFunctions = node['baseFunctions']
		if (declaration.kind !== 'function' || text(node, 'kind') !== 'function' || (visibility !== 'external' && visibility !== 'public') || node['virtual'] === true) continue
		if (container === undefined || !live.has(container.id) || container.node['contractKind'] !== 'contract' || container.node['abstract'] === true || isDelegate(container)) continue
		if ((Array.isArray(baseFunctions) && baseFunctions.length > 0) || !shouldReport(declaration.file) || referenced.has(declaration.id) || selectors.has(text(node, 'functionSelector') ?? '') || isCalledByName(declaration.name)) continue
		const namedByTests = isNamedAnywhere(declaration.name)
		if (namedByTests && isTestFile(declaration.file)) continue
		const onlyTests = namedByTests ? ' (only tests call it)' : ''
		report(node, 'uncalled-entry-point', `${visibility} function ${declaration.name} is never called: no Solidity refers to it and no production TypeScript names it${onlyTests}`)
	}
}
