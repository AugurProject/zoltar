import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { type AnalyzedSource, child, childList, integer, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import type { ArgumentRanges } from './unreachable-conditions.mts'
import { type Analyzer, type ConstantLookup, constantBoolean, constantInteger, type IntegerRange, integerRange, statementCompletions } from './unreachable-control-flow.mts'
import type { Declaration } from './unreachable-liveness.mts'

function assemblyReferences(node: SolcNode): number[] {
	const external = node.nodeType === 'InlineAssembly' ? node['externalReferences'] : undefined
	if (!Array.isArray(external)) return []
	return external.flatMap(reference => (isPlainRecord(reference) && typeof reference['declaration'] === 'number' ? [reference['declaration']] : []))
}

/** The variable a plain `x = ...` assignment statement overwrites, when its target is a bare identifier. */
function plainAssignmentTarget(statement: SolcNode): { variable: number; value: SolcNode | undefined } | undefined {
	const expression = statement.nodeType === 'ExpressionStatement' ? child(statement, 'expression') : undefined
	if (expression?.nodeType !== 'Assignment' || text(expression, 'operator') !== '=') return undefined
	const target = child(expression, 'leftHandSide')
	const variable = target?.nodeType === 'Identifier' ? integer(target, 'referencedDeclaration') : undefined
	return variable === undefined ? undefined : { variable, value: child(expression, 'rightHandSide') }
}

/** Declarations a node reads: every identifier except the bare target of a plain assignment, plus assembly references. */
function readsIn(node: SolcNode | undefined): Set<number> {
	const reads = new Set<number>()
	if (node === undefined) return reads
	const pureTargets = new Set<SolcNode>()
	walk(node, inner => {
		if (inner.nodeType === 'Assignment' && text(inner, 'operator') === '=') {
			const target = child(inner, 'leftHandSide')
			if (target?.nodeType === 'Identifier') pureTargets.add(target)
		}
		if (inner.nodeType === 'Identifier' && !pureTargets.has(inner)) {
			const referenced = integer(inner, 'referencedDeclaration')
			if (referenced !== undefined) reads.add(referenced)
		}
		for (const declaration of assemblyReferences(inner)) reads.add(declaration)
		return true
	})
	return reads
}

function lvalueRoots(node: SolcNode | undefined, roots: Set<number>): void {
	if (node === undefined) return
	if (node.nodeType === 'Identifier') {
		const id = integer(node, 'referencedDeclaration')
		if (id !== undefined) roots.add(id)
	} else if (node.nodeType === 'IndexAccess' || node.nodeType === 'IndexRangeAccess') lvalueRoots(child(node, 'baseExpression'), roots)
	else if (node.nodeType === 'MemberAccess') lvalueRoots(child(node, 'expression'), roots)
	else if (node.nodeType === 'TupleExpression') for (const component of childList(node, 'components')) lvalueRoots(component, roots)
}

/** Variables a node may assign, through indexes, members, and tuples, plus anything assembly references. */
function writesIn(node: SolcNode): Set<number> {
	const writes = new Set<number>()
	walk(node, inner => {
		for (const declaration of assemblyReferences(inner)) writes.add(declaration)
		if (inner.nodeType === 'Assignment') lvalueRoots(child(inner, 'leftHandSide'), writes)
		if (inner.nodeType === 'UnaryOperation' && ['++', '--', 'delete'].includes(text(inner, 'operator') ?? '')) lvalueRoots(child(inner, 'subExpression'), writes)
		return true
	})
	return writes
}

function isValueType(declaration: SolcNode): boolean {
	const typeIdentifier = typeDescription(declaration, 'typeIdentifier') ?? ''
	return !/_(?:memory|storage|calldata)/.test(typeIdentifier) && !typeIdentifier.startsWith('t_function')
}

type StoreContext = { tracked: ReadonlySet<number>; namedReturns: ReadonlySet<number>; report: Report; lineOf: (node: SolcNode) => number; analyzer: Analyzer }

const nestedBodyKeys = ['trueBody', 'falseBody', 'body', 'block']

/**
 * Walks one block in order, remembering the latest plain assignment to each tracked local that nothing has read yet.
 * A second assignment, a `return`, or the end of the variable's scope makes the remembered assignment dead. Statements
 * with nested control flow end tracking for the variables they assign, since they may or may not run.
 */
function processBlock(statements: readonly SolcNode[], context: StoreContext, scopeVariables: ReadonlySet<number>): void {
	const pending = new Map<number, SolcNode>()
	const declared = new Set(scopeVariables)
	const dead = (variable: number, why: string) => {
		const store = pending.get(variable)
		if (store !== undefined) context.report(store, 'dead-store', `value assigned to this local is never read: ${why}`)
		pending.delete(variable)
	}
	for (const statement of statements) {
		for (const read of readsIn(statement.nodeType === 'VariableDeclarationStatement' ? child(statement, 'initialValue') : statement)) pending.delete(read)
		if (statement.nodeType === 'VariableDeclarationStatement') {
			const declarations = childList(statement, 'declarations')
			const only = declarations.length === 1 ? integer(declarations[0] ?? statement, 'id') : undefined
			for (const declaration of declarations) {
				const id = integer(declaration, 'id')
				if (id !== undefined) declared.add(id)
			}
			if (only !== undefined && context.tracked.has(only) && child(statement, 'initialValue') !== undefined) pending.set(only, statement)
			continue
		}
		const assignment = plainAssignmentTarget(statement)
		if (assignment !== undefined && context.tracked.has(assignment.variable)) {
			dead(assignment.variable, `line ${context.lineOf(statement)} overwrites it first`)
			pending.set(assignment.variable, statement)
			continue
		}
		if (statement.nodeType === 'Return') {
			// A bare `return` hands back the named return values; `return value` discards them.
			const returnsValue = child(statement, 'expression') !== undefined
			for (const variable of [...pending.keys()]) if (returnsValue || !context.namedReturns.has(variable)) dead(variable, 'the function returns before reading it')
			return
		}
		for (const written of writesIn(statement)) pending.delete(written)
		// A nested `break`, `continue`, or `return` carries pending values out of this block to code that may read them.
		const exits = statementCompletions(statement, context.analyzer)
		if (exits.has('break') || exits.has('continue') || exits.has('return')) pending.clear()
		if (statement.nodeType === 'Block' || statement.nodeType === 'UncheckedBlock') processNested(statement, context)
		for (const key of nestedBodyKeys) {
			const nested = child(statement, key)
			if (nested !== undefined) processNested(nested, context)
		}
		for (const clause of childList(statement, 'clauses')) {
			const block = child(clause, 'block')
			if (block !== undefined) processNested(block, context)
		}
	}
	for (const variable of [...pending.keys()]) if (declared.has(variable) && !context.namedReturns.has(variable)) dead(variable, 'it goes out of scope first')
}

function processNested(statement: SolcNode, context: StoreContext): void {
	if (statement.nodeType === 'Block' || statement.nodeType === 'UncheckedBlock') processBlock(childList(statement, 'statements'), context, new Set())
	else processBlock([statement], context, new Set())
}

/** Reports values assigned to value-typed locals and parameters that no later code reads. */
function reportDeadStores(definition: SolcNode, report: Report, lineOf: (node: SolcNode) => number, analyzer: Analyzer): void {
	const body = child(definition, 'body')
	if (body === undefined) return
	const parameters = childList(child(definition, 'parameters') ?? definition, 'parameters')
	const returns = childList(child(definition, 'returnParameters') ?? definition, 'parameters')
	const tracked = new Set<number>()
	const touchedByAssembly = new Set<number>()
	walk(body, node => {
		for (const declaration of assemblyReferences(node)) touchedByAssembly.add(declaration)
		if (node.nodeType === 'VariableDeclaration' && isValueType(node)) {
			const id = integer(node, 'id')
			if (id !== undefined) tracked.add(id)
		}
		return true
	})
	const namedReturns = new Set<number>()
	for (const parameter of [...parameters, ...returns]) {
		const id = integer(parameter, 'id')
		if (id === undefined || !isValueType(parameter)) continue
		tracked.add(id)
		if (returns.includes(parameter)) namedReturns.add(id)
	}
	for (const id of touchedByAssembly) tracked.delete(id)
	processBlock(childList(body, 'statements'), { tracked, namedReturns, report, lineOf, analyzer }, new Set(parameters.flatMap(parameter => integer(parameter, 'id') ?? [])))
}

/**
 * Reports named parameters a body never mentions, and named return values a function never assigns while also never
 * returning a value explicitly, so callers always receive the default.
 */
function reportUnusedParameters(definition: SolcNode, report: Report, analyzer: Analyzer): void {
	const body = child(definition, 'body')
	if (body === undefined || definition['virtual'] === true || integerListLength(definition, 'baseFunctions') > 0) return
	// Base constructor and modifier arguments sit outside the body but still use parameters.
	const mentioned = readsIn(body)
	for (const invocation of childList(definition, 'modifiers')) for (const id of readsIn(invocation)) mentioned.add(id)
	const written = writesIn(body)
	for (const id of written) mentioned.add(id)
	for (const parameter of childList(child(definition, 'parameters') ?? definition, 'parameters')) {
		const id = integer(parameter, 'id')
		const name = text(parameter, 'name') ?? ''
		if (id !== undefined && name !== '' && !mentioned.has(id)) report(parameter, 'unused-parameter', `parameter ${name} is never used`)
	}
	let returnsValue = false
	walk(body, node => {
		if (node.nodeType === 'Return' && child(node, 'expression') !== undefined) returnsValue = true
		return !returnsValue
	})
	// A function that never returns needs no return value at all.
	const completions = statementCompletions(body, analyzer)
	if (!returnsValue && !completions.has('normal') && !completions.has('return')) return
	for (const parameter of childList(child(definition, 'returnParameters') ?? definition, 'parameters')) {
		const id = integer(parameter, 'id')
		const name = text(parameter, 'name') ?? ''
		// With explicit `return value` statements a return name only documents the output, which this codebase does on purpose.
		// Any mention counts: a callee can fill a reference-type return in place.
		if (id === undefined || name === '' || mentioned.has(id) || returnsValue) continue
		report(parameter, 'unassigned-return', `named return value ${name} is never assigned, so the function always returns its default`)
	}
}

function integerListLength(node: SolcNode, key: string): number {
	const value = node[key]
	return Array.isArray(value) ? value.length : 0
}

/** Whether a statement can reach a modifier's `_` placeholder. */
function reachesPlaceholder(statement: SolcNode | undefined, analyzer: Analyzer): boolean {
	if (statement === undefined) return false
	switch (statement.nodeType) {
		case 'PlaceholderStatement':
			return true
		case 'Block':
		case 'UncheckedBlock':
			for (const inner of childList(statement, 'statements')) {
				if (reachesPlaceholder(inner, analyzer)) return true
				if (!statementCompletions(inner, analyzer).has('normal')) return false
			}
			return false
		case 'IfStatement': {
			const condition = constantBoolean(child(statement, 'condition'), analyzer.constantValue)
			return (condition !== false && reachesPlaceholder(child(statement, 'trueBody'), analyzer)) || (condition !== true && reachesPlaceholder(child(statement, 'falseBody'), analyzer))
		}
		case 'WhileStatement':
		case 'ForStatement':
			return constantBoolean(child(statement, 'condition'), analyzer.constantValue) !== false && reachesPlaceholder(child(statement, 'body'), analyzer)
		case 'DoWhileStatement':
			return reachesPlaceholder(child(statement, 'body'), analyzer)
		case 'TryStatement':
			return childList(statement, 'clauses').some(clause => reachesPlaceholder(child(clause, 'block'), analyzer))
		default:
			return false
	}
}

/** Reports modifiers that can never run the body of a function they modify, naming those functions. */
function reportModifierSkippingBody(modifier: Declaration, declarations: ReadonlyMap<number, Declaration>, report: Report, analyzer: Analyzer): void {
	const body = child(modifier.node, 'body')
	if (body === undefined || reachesPlaceholder(body, analyzer)) return
	const users = [...declarations.values()].filter(declaration => declaration.kind === 'function' && childList(declaration.node, 'modifiers').some(invocation => integer(child(invocation, 'modifierName') ?? invocation, 'referencedDeclaration') === modifier.id))
	const names = users.map(user => user.name).join(', ')
	report(modifier.node, 'modifier-skips-body', `modifier ${modifier.name} never reaches \`_\`, so functions it modifies never run their bodies${names === '' ? '' : `: ${names}`}`)
}

export type DataflowContext = {
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	shouldReport: (file: string) => boolean
	report: Report
	analyzer: Analyzer
	lineOf: (node: SolcNode) => number
}

/** Runs the per-function data-flow checks over live functions and modifiers in reported files. */
export function reportDataflow({ declarations, live, shouldReport, report, analyzer, lineOf }: DataflowContext): void {
	for (const declaration of declarations.values()) {
		if (!live.has(declaration.id) || !shouldReport(declaration.file)) continue
		if (declaration.kind === 'modifier') {
			reportModifierSkippingBody(declaration, declarations, report, analyzer)
			reportDeadStores(declaration.node, report, lineOf, analyzer)
		}
		if (declaration.kind !== 'function') continue
		reportDeadStores(declaration.node, report, lineOf, analyzer)
		reportUnusedParameters(declaration.node, report, analyzer)
	}
}

/** A comparable rendering of a compile-time value, or nothing when the expression is not constant. */
export function constantRendering(expression: SolcNode, constantValue: ConstantLookup): string | undefined {
	const booleanValue = constantBoolean(expression, constantValue)
	if (booleanValue !== undefined) return `bool:${booleanValue}`
	const integerValue = constantInteger(expression, constantValue)
	return integerValue === undefined ? undefined : `int:${integerValue}`
}

/**
 * Internal functions whose every caller is known, with their call sites: the function is never referenced except by
 * direct, unbound calls with one positional argument per parameter, and is not virtual, an override, or overridden.
 * Inside such a function a parameter it never assigns holds only what those calls pass.
 */
export function directCallSites(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>, implementations: ReadonlyMap<number, readonly number[]>): Map<number, SolcNode[]> {
	const callSites = new Map<number, SolcNode[]>()
	const references = new Map<number, number>()
	for (const { ast } of sources) {
		walk(ast, node => {
			if (node.nodeType === 'ImportDirective') return false
			const referenced = node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess' ? integer(node, 'referencedDeclaration') : undefined
			if (referenced !== undefined) references.set(referenced, (references.get(referenced) ?? 0) + 1)
			const callee = node.nodeType === 'FunctionCall' && text(node, 'kind') === 'functionCall' ? child(node, 'expression') : undefined
			const target = callee === undefined ? undefined : integer(callee, 'referencedDeclaration')
			if (target !== undefined && integerListLength(node, 'names') === 0) callSites.set(target, [...(callSites.get(target) ?? []), node])
			return true
		})
	}
	const eligible = new Map<number, SolcNode[]>()
	for (const declaration of declarations.values()) {
		const { node, id } = declaration
		const visibility = text(node, 'visibility')
		const sites = callSites.get(id) ?? []
		// Calls through a virtual base resolve to the base but run an override, so overrides have unseen callers.
		if (declaration.kind !== 'function' || child(node, 'body') === undefined || (visibility !== 'internal' && visibility !== 'private') || node['virtual'] === true || integerListLength(node, 'baseFunctions') > 0) continue
		if ((implementations.get(id)?.length ?? 0) > 1 || sites.length === 0 || references.get(id) !== sites.length) continue
		const parameters = childList(child(node, 'parameters') ?? node, 'parameters')
		// A call through `using ... for` binds the receiver as the first argument, so it passes one argument fewer.
		if (sites.some(site => childList(site, 'arguments').length !== parameters.length)) continue
		eligible.set(id, sites)
	}
	return eligible
}

/** Parameters of directly called functions that the function never assigns, with their positions. */
function unassignedParameters(declarations: ReadonlyMap<number, Declaration>, sites: ReadonlyMap<number, readonly SolcNode[]>): { id: number; owner: number; parameter: SolcNode; index: number; sites: readonly SolcNode[] }[] {
	const found: { id: number; owner: number; parameter: SolcNode; index: number; sites: readonly SolcNode[] }[] = []
	for (const [functionId, calls] of sites) {
		const node = declarations.get(functionId)?.node
		const body = node === undefined ? undefined : child(node, 'body')
		if (node === undefined || body === undefined) continue
		const assigned = writesIn(body)
		for (const [index, parameter] of childList(child(node, 'parameters') ?? node, 'parameters').entries()) {
			const id = integer(parameter, 'id')
			if (id !== undefined && !assigned.has(id)) found.push({ id, owner: functionId, parameter, index, sites: calls })
		}
	}
	return found
}

/** Finds parameters every call site passes the same constant for, so branches on them inside the function can be dead. */
export function findConstantParameters(declarations: ReadonlyMap<number, Declaration>, sites: ReadonlyMap<number, readonly SolcNode[]>, constantValue: ConstantLookup): Map<number, SolcNode> {
	const parameterConstants = new Map<number, SolcNode>()
	const lookup: ConstantLookup = id => parameterConstants.get(id) ?? constantValue(id)
	const candidates = unassignedParameters(declarations, sites)
	for (let pass = 0, changed = true; changed && pass < 5; pass += 1) {
		changed = false
		for (const { id, index, sites: calls } of candidates) {
			if (parameterConstants.has(id)) continue
			const values = calls.map(site => {
				const argument = childList(site, 'arguments')[index]
				return argument === undefined ? undefined : constantRendering(argument, lookup)
			})
			const firstCall = calls[0]
			const first = firstCall === undefined ? undefined : childList(firstCall, 'arguments')[index]
			if (first === undefined || values.some(value => value === undefined || value !== values[0])) continue
			parameterConstants.set(id, first)
			changed = true
		}
	}
	return parameterConstants
}

/**
 * Finds the range every call site keeps a parameter within, from the argument ranges a condition pass recorded at each
 * call. Only ranges narrower than the parameter's type are kept, and only when every call was recorded.
 */
export function findParameterRanges(declarations: ReadonlyMap<number, Declaration>, sites: ReadonlyMap<number, readonly SolcNode[]>, recorded: ReadonlyMap<SolcNode, ArgumentRanges>): Map<number, IntegerRange> {
	const ranges = new Map<number, IntegerRange>()
	for (const { id, parameter, index, sites: calls } of unassignedParameters(declarations, sites)) {
		const type = integerRange(typeDescription(parameter, 'typeString'))
		if (type === undefined) continue
		let hull: IntegerRange | undefined
		for (const call of calls) {
			const range = recorded.get(call)?.[index]
			if (range === undefined) {
				hull = undefined
				break
			}
			hull = hull === undefined ? range : { minimum: range.minimum < hull.minimum ? range.minimum : hull.minimum, maximum: range.maximum > hull.maximum ? range.maximum : hull.maximum }
		}
		if (hull !== undefined && (hull.minimum > type.minimum || hull.maximum < type.maximum)) ranges.set(id, hull)
	}
	return ranges
}

/**
 * Reports parameters of internal functions that every one of at least two callers passes the same constant for, so the
 * parameter could be a constant instead. With a single caller, inlining is a matter of taste, so it is not reported.
 */
export function reportConstantParameters({ declarations, live, shouldReport, report }: Omit<DataflowContext, 'analyzer' | 'lineOf'>, sites: ReadonlyMap<number, readonly SolcNode[]>, parameterConstants: ReadonlyMap<number, SolcNode>, constantValue: ConstantLookup): void {
	for (const { id, owner, parameter, sites: calls } of unassignedParameters(declarations, sites)) {
		const declaration = declarations.get(owner)
		const value = parameterConstants.get(id)
		const shown = value === undefined ? undefined : constantRendering(value, constantValue)?.replace(/^(?:bool|int):/, '')
		if (declaration === undefined || shown === undefined || calls.length < 2 || !live.has(owner) || !shouldReport(declaration.file)) continue
		report(parameter, 'constant-parameter', `every caller of ${declaration.name} passes ${shown} for ${text(parameter, 'name') ?? ''} (${calls.length} calls), so the parameter could be a constant`)
	}
}
