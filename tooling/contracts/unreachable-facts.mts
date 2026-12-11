import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { builtinName, child, childList, expressionKey, integer, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import type { IntegerRange } from './unreachable-control-flow.mts'

/**
 * A condition known to hold or fail at a point: `holds` is the truth of the expression with leading `!` removed. A range
 * fact also bounds one integer local, as `x < 10` does.
 */
export type Fact = {
	key: string
	holds: boolean
	line: number
	variables: ReadonlySet<number>
	range?: { variable: number; name: string; bounds: IntegerRange }
	fromCallers?: true
	/** The condition reads state, so any write to state or call that may make one ends it. */
	state?: true
	/** Where the fact comes from, when not a condition on its line, such as a modifier or a checked subtraction. */
	via?: string
}

export const origin = (fact: Fact) => fact.via ?? `line ${fact.line}`

/** Strips parentheses and `!`, returning the remaining expression's key and whether the original asserts it true. */
export function polarity(expression: SolcNode): { key: string; positive: boolean } {
	let current = expression
	let positive = true
	for (;;) {
		const components = current.nodeType === 'TupleExpression' && current['isInlineArray'] !== true ? childList(current, 'components') : []
		const negated = current.nodeType === 'UnaryOperation' && text(current, 'operator') === '!' ? child(current, 'subExpression') : undefined
		const inner = components.length === 1 ? components[0] : negated
		if (inner === undefined) return { key: expressionKey(current), positive }
		if (negated !== undefined) positive = !positive
		current = inner
	}
}

/** The local variables an expression reads, when it reads only value-typed locals, constants, and literals without side effects. */
export function factVariables(expression: SolcNode, variables: ReadonlyMap<number, SolcNode>): Set<number> | undefined {
	const read = new Set<number>()
	let factual = true
	walk(expression, node => {
		if (!factual) return false
		switch (node.nodeType) {
			case 'Literal':
			case 'BinaryOperation':
			case 'TupleExpression':
			case 'ElementaryTypeNameExpression':
			case 'ElementaryTypeName':
				return true
			case 'UnaryOperation':
				factual = ['!', '-', '~'].includes(text(node, 'operator') ?? '')
				return factual
			case 'FunctionCall':
				factual = text(node, 'kind') === 'typeConversion'
				return factual
			case 'Identifier': {
				const id = integer(node, 'referencedDeclaration')
				const declaration = id === undefined ? undefined : variables.get(id)
				if (id === undefined || declaration === undefined) factual = false
				else if (declaration['constant'] !== true) {
					factual = declaration['stateVariable'] !== true && text(declaration, 'storageLocation') === 'default'
					read.add(id)
				}
				return false
			}
			default:
				factual = false
				return false
		}
	})
	return factual ? read : undefined
}

/** A call that cannot change state: to a `pure` or `view` function, or a builtin such as `keccak256` or `require`. */
function isReadOnlyCall(call: SolcNode): boolean {
	if (text(call, 'kind') !== 'functionCall') return true
	const callee = child(call, 'expression')
	return callee !== undefined && /_(?:pure|view)\$/.test(typeDescription(callee, 'typeIdentifier') ?? '')
}

/**
 * Changes nothing a later condition could read, and reads nothing that changes on its own: no assignment, creation, or
 * call that may write state, and no `gasleft()`.
 */
export function isSideEffectFree(expression: SolcNode): boolean {
	let free = true
	walk(expression, node => {
		if (node.nodeType === 'Assignment' || node.nodeType === 'NewExpression' || node.nodeType === 'FunctionCallOptions' || node.nodeType === 'InlineAssembly') free = false
		if (node.nodeType === 'UnaryOperation' && ['++', '--', 'delete'].includes(text(node, 'operator') ?? '')) free = false
		if (node.nodeType === 'FunctionCall' && (!isReadOnlyCall(node) || builtinName(child(node, 'expression')) === 'gasleft')) free = false
		return free
	})
	return free
}

/** Every declaration an expression refers to. */
export function referencedIn(expression: SolcNode): Set<number> {
	const referenced = new Set<number>()
	walk(expression, node => {
		const id = node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess' ? integer(node, 'referencedDeclaration') : undefined
		if (id !== undefined) referenced.add(id)
		return true
	})
	return referenced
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

/** Variables a statement or expression may assign, including through assembly. */
export function writtenVariables(node: SolcNode): Set<number> {
	const written = new Set<number>()
	walk(node, inner => {
		if (inner.nodeType === 'Assignment') lvalueRoots(child(inner, 'leftHandSide'), written)
		if (inner.nodeType === 'UnaryOperation' && ['++', '--', 'delete'].includes(text(inner, 'operator') ?? '')) lvalueRoots(child(inner, 'subExpression'), written)
		const external = inner.nodeType === 'InlineAssembly' ? inner['externalReferences'] : undefined
		if (Array.isArray(external)) {
			for (const reference of external) {
				const declaration = isPlainRecord(reference) ? reference['declaration'] : undefined
				if (typeof declaration === 'number') written.add(declaration)
			}
		}
		return true
	})
	return written
}

/**
 * Whether a statement or expression may change state: a call that is not `pure` or `view`, a creation, assembly, or a
 * write whose target is a state variable or a storage reference.
 */
export function touchesState(node: SolcNode, variables: ReadonlyMap<number, SolcNode>, except?: SolcNode): boolean {
	let touches = false
	walk(node, inner => {
		// The excepted call itself is not counted, only the arguments evaluated before it.
		if (inner === except) {
			touches = childList(inner, 'arguments').some(argument => touchesState(argument, variables))
			return false
		}
		if (inner.nodeType === 'NewExpression' || inner.nodeType === 'FunctionCallOptions' || inner.nodeType === 'InlineAssembly' || (inner.nodeType === 'FunctionCall' && !isReadOnlyCall(inner))) touches = true
		const roots = new Set<number>()
		if (inner.nodeType === 'Assignment') lvalueRoots(child(inner, 'leftHandSide'), roots)
		if (inner.nodeType === 'UnaryOperation' && ['++', '--', 'delete'].includes(text(inner, 'operator') ?? '')) lvalueRoots(child(inner, 'subExpression'), roots)
		for (const root of roots) {
			const declaration = variables.get(root)
			if (declaration === undefined || declaration['stateVariable'] === true || text(declaration, 'storageLocation') === 'storage') touches = true
		}
		return !touches
	})
	return touches
}

/**
 * Whether an expression reads through a memory reference. Memory changes through aliases and through `pure` calls
 * given the reference, which state facts do not track.
 */
export function readsMemory(expression: SolcNode, variables: ReadonlyMap<number, SolcNode>): boolean {
	return [...referencedIn(expression)].some(id => {
		const declaration = variables.get(id)
		return declaration !== undefined && text(declaration, 'storageLocation') === 'memory'
	})
}

export function invalidate(facts: readonly Fact[], node: SolcNode | undefined, variables: ReadonlyMap<number, SolcNode>): Fact[] {
	if (node === undefined) return [...facts]
	const written = writtenVariables(node)
	const stateChanges = facts.some(fact => fact.state) && touchesState(node, variables)
	return facts.filter(fact => !(fact.state && stateChanges) && ![...fact.variables].some(variable => written.has(variable)))
}

export function unparenthesized(expression: SolcNode): SolcNode {
	const components = expression.nodeType === 'TupleExpression' && expression['isInlineArray'] !== true ? childList(expression, 'components') : []
	const [only] = components
	return components.length === 1 && only !== undefined ? unparenthesized(only) : expression
}

/** The condition a `require(...)` or `assert(...)` statement checks. */
export function checkedCondition(statement: SolcNode): SolcNode | undefined {
	const expression = statement.nodeType === 'ExpressionStatement' ? child(statement, 'expression') : undefined
	const builtin = expression?.nodeType === 'FunctionCall' ? builtinName(child(expression, 'expression')) : undefined
	return builtin === 'require' || builtin === 'assert' ? childList(expression ?? statement, 'arguments')[0] : undefined
}
