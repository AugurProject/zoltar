import { child, childList, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import { type Analyzer, type ConstantLookup, constantBoolean, constantInteger, literalNode, statementCompletions } from './unreachable-control-flow.mts'
import type { Declaration } from './unreachable-liveness.mts'

/**
 * The functions a call to each function can run. Bodiless function declarations never run, so an abstract function dispatches to
 * its implementations. An interface function does too, but only when the interface and every implementation are code
 * this repository owns and deploys; otherwise the call may reach a contract outside it, such as any ERC-20 token.
 */
export function dispatchTargets(declarations: ReadonlyMap<number, Declaration>, implementations: ReadonlyMap<number, readonly number[]>, isOwnedProduction: (file: string) => boolean): Map<number, number[]> {
	const targets = new Map<number, number[]>()
	for (const [id, candidates] of implementations) {
		const declaration = declarations.get(id)
		const container = declaration?.container === undefined ? undefined : declarations.get(declaration.container)
		// A public state variable overriding a function is an implementation without a body.
		const bodied = candidates.filter(candidate => {
			const node = declarations.get(candidate)?.node
			return node !== undefined && (node.nodeType !== 'FunctionDefinition' || child(node, 'body') !== undefined)
		})
		const inInterface = container?.node['contractKind'] === 'interface'
		const closed = !inInterface || (isOwnedProduction(container.file) && bodied.every(candidate => isOwnedProduction(declarations.get(candidate)?.file ?? '')))
		targets.set(id, bodied.length > 0 && closed ? bodied : [...candidates])
	}
	return targets
}

/** The bool or integer every `return` of a function hands back, when every path returns the same constant. */
function constantReturn(definition: SolcNode, analyzer: Analyzer): boolean | bigint | undefined {
	const body = child(definition, 'body')
	const returns = childList(child(definition, 'returnParameters') ?? definition, 'parameters')
	const [only] = returns
	// A modifier may return before running the body, which returns the default instead.
	if (body === undefined || only === undefined || returns.length !== 1 || childList(definition, 'modifiers').some(modifier => text(modifier, 'kind') !== 'baseConstructorSpecifier')) return undefined
	const isBool = typeDescription(only, 'typeString') === 'bool'
	const values: (boolean | bigint)[] = []
	let foldable = true
	walk(body, node => {
		// Assembly can return any data.
		if (node.nodeType === 'InlineAssembly') foldable = false
		if (node.nodeType !== 'Return') return foldable
		const expression = child(node, 'expression')
		const value = isBool ? constantBoolean(expression, analyzer.constantValue) : constantInteger(expression, analyzer.constantValue)
		if (value === undefined) foldable = false
		else values.push(value)
		return false
	})
	const [first] = values
	if (!foldable || first === undefined || statementCompletions(body, analyzer).has('normal')) return undefined
	return values.every(value => value === first) ? first : undefined
}

/**
 * Finds what calls to each function always return: the constant every function the call can dispatch to returns on
 * every path. Repeats while a newly found constant makes another function's returns constant.
 */
export function findConstantReturns(declarations: ReadonlyMap<number, Declaration>, targets: ReadonlyMap<number, readonly number[]>, base: ConstantLookup, analyzerFor: (lookup: ConstantLookup) => Analyzer): Map<number, SolcNode> {
	let summaries = new Map<number, boolean | bigint>()
	const nodes = new Map<number, SolcNode>()
	const lookup: ConstantLookup = id => base(id) ?? nodes.get(id)
	for (let round = 0; round < 4; round += 1) {
		const analyzer = analyzerFor(lookup)
		const own = new Map<number, boolean | bigint>()
		for (const declaration of declarations.values()) {
			if (declaration.kind !== 'function') continue
			const value = constantReturn(declaration.node, analyzer)
			if (value !== undefined) own.set(declaration.id, value)
		}
		const next = new Map<number, boolean | bigint>()
		for (const [id, candidates] of targets) {
			const values = candidates.map(candidate => own.get(candidate))
			const [first] = values
			if (first !== undefined && values.every(value => value === first)) next.set(id, first)
		}
		const same = next.size === summaries.size && [...next].every(([id, value]) => summaries.get(id) === value)
		summaries = next
		nodes.clear()
		for (const [id, value] of summaries) nodes.set(id, literalNode(value))
		if (same) break
	}
	return nodes
}

export type SummaryContext = { declarations: ReadonlyMap<number, Declaration>; live: ReadonlySet<number>; shouldReport: (file: string) => boolean; report: Report }

/**
 * Reports internal and private functions that always return the same constant, so every check on their result is
 * decided. Public functions are left alone, since an ABI may require a fixed answer, such as `decimals()`.
 */
export function reportConstantReturns({ declarations, live, shouldReport, report }: SummaryContext, summaries: ReadonlyMap<number, SolcNode>): void {
	for (const declaration of declarations.values()) {
		const summary = summaries.get(declaration.id)
		const visibility = text(declaration.node, 'visibility')
		if (summary === undefined || declaration.kind !== 'function' || !live.has(declaration.id) || !shouldReport(declaration.file) || (visibility !== 'internal' && visibility !== 'private')) continue
		if (declaration.node['virtual'] === true) continue
		report(declaration.node, 'constant-return', `function ${declaration.name} always returns ${text(summary, 'value') ?? ''}, so every check on its result is decided`)
	}
}
