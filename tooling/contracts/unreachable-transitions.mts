import { type AnalyzedSource, child, childList, integer, type Report, type SolcNode, text, typeDescription, walk, walkWithParents } from './unreachable-ast.mts'
import { type Analyzer, type ConstantLookup, NORMAL, statementCompletions } from './unreachable-control-flow.mts'
import { integerOrEnum, possibleValues, type StateAnalysis } from './unreachable-state.mts'
import { checkedCondition, touchesState, unparenthesized, writtenVariables } from './unreachable-facts.mts'

/** The values a state variable may hold where a write runs: only some, or any but some. */
type Allowed = { only: Set<bigint> | undefined; except: Set<bigint> }

type Transition = { node: SolcNode; value: bigint; allowed: Allowed }

/** Narrows what the variable may hold given that a condition evaluated to `truth`, through `!`, `&&`, `||`, `==`, and `!=`. */
function narrow(allowed: Allowed, condition: SolcNode, truth: boolean, id: number, constant: (node: SolcNode) => bigint | undefined): void {
	const inner = unparenthesized(condition)
	const operator = inner.nodeType === 'BinaryOperation' || inner.nodeType === 'UnaryOperation' ? text(inner, 'operator') : undefined
	if (inner.nodeType === 'UnaryOperation' && operator === '!') {
		const operand = child(inner, 'subExpression')
		if (operand !== undefined) narrow(allowed, operand, !truth, id, constant)
		return
	}
	const left = child(inner, 'leftExpression')
	const right = child(inner, 'rightExpression')
	if (left === undefined || right === undefined) return
	if ((operator === '&&' && truth) || (operator === '||' && !truth)) {
		narrow(allowed, left, truth, id, constant)
		narrow(allowed, right, truth, id, constant)
		return
	}
	if (operator !== '==' && operator !== '!=') return
	const isVariable = (node: SolcNode) => node.nodeType === 'Identifier' && integer(node, 'referencedDeclaration') === id
	const other = isVariable(left) ? right : left
	const value = isVariable(left) || isVariable(right) ? constant(other) : undefined
	if (value === undefined) return
	if ((operator === '==') === truth) allowed.only = new Set(allowed.only === undefined ? [value] : [...allowed.only].filter(candidate => candidate === value))
	else allowed.except.add(value)
}

/**
 * Whether code may change the variable: a write to it or to any state, a call that may write, assembly, or a modifier's
 * `_`, which runs the whole function body.
 */
function mayChange(node: SolcNode, id: number, variables: ReadonlyMap<number, SolcNode>): boolean {
	let placeholder = false
	walk(node, inner => {
		if (inner.nodeType === 'PlaceholderStatement') placeholder = true
		return !placeholder
	})
	return placeholder || touchesState(node, variables) || writtenVariables(node).has(id)
}

/** Ancestors a write can sit in whose other parts run before it only as checks this analysis reads. */
const transparentAncestors = new Set(['Block', 'UncheckedBlock', 'IfStatement', 'ExpressionStatement'])

/**
 * What the variable may hold when a write runs, from the checks on the way to it: enclosing `if` conditions and earlier
 * `require`s and `if (...) revert`s in enclosing blocks. Collecting stops at a loop, or at a statement that may change
 * the variable, since checks before it no longer describe it.
 */
function guardOf(write: SolcNode, parents: ReadonlyMap<SolcNode, SolcNode>, id: number, constant: (node: SolcNode) => bigint | undefined, context: { analyzer: Analyzer; variables: ReadonlyMap<number, SolcNode> }): Allowed {
	const { analyzer, variables } = context
	const allowed: Allowed = { only: undefined, except: new Set() }
	let current = write
	for (let parent = parents.get(current); parent !== undefined; current = parent, parent = parents.get(current)) {
		// Loops, try clauses, calls, and other expressions may run code that changes the variable before the write.
		if (!transparentAncestors.has(parent.nodeType)) break
		if (parent.nodeType === 'IfStatement') {
			const condition = child(parent, 'condition')
			// A condition that may change the variable makes every check before it stale, its own included.
			if (condition === undefined || current === condition || mayChange(condition, id, variables)) return allowed
			narrow(allowed, condition, child(parent, 'trueBody') === current, id, constant)
		}
		if (parent.nodeType !== 'Block' && parent.nodeType !== 'UncheckedBlock') continue
		const statements = childList(parent, 'statements')
		const before = statements.slice(0, statements.indexOf(current)).reverse()
		for (const statement of before) {
			if (statement.nodeType === 'IfStatement' && child(statement, 'falseBody') === undefined) {
				const condition = child(statement, 'condition')
				const body = child(statement, 'trueBody')
				const exits = body === undefined ? NORMAL : statementCompletions(body, analyzer)
				// `if (status != Open) revert();` lets only `status == Open` past; what its body does never reaches the write.
				if (condition !== undefined && !exits.has('normal') && !mayChange(condition, id, variables)) {
					narrow(allowed, condition, false, id, constant)
					continue
				}
			}
			if (mayChange(statement, id, variables)) return allowed
			const condition = checkedCondition(statement)
			if (condition !== undefined) narrow(allowed, condition, true, id, constant)
		}
	}
	return allowed
}

function admits(allowed: Allowed, value: bigint): boolean {
	return (allowed.only === undefined || allowed.only.has(value)) && !allowed.except.has(value)
}

export type TransitionContext = { sources: readonly AnalyzedSource[]; variables: ReadonlyMap<number, SolcNode>; shouldReport: (file: string) => boolean; report: Report; constantValue: ConstantLookup; analyzer: Analyzer }

/**
 * Follows each plain integer or enum state variable that only ever stores constants as a state machine: from its initial
 * value, a write is a transition the checks guarding it allow only from some values. Writes whose allowed values the
 * variable never reaches never run, and are reported; the values it does reach are returned for the comparison check.
 */
export function findReachableStates({ sources, variables, shouldReport, report, constantValue, analyzer }: TransitionContext, analysis: StateAnalysis): Map<number, bigint[]> {
	const transitions = new Map<number, Transition[]>()
	const files = new Map<SolcNode, string>()
	for (const { file, ast } of sources) {
		const parents = new Map<SolcNode, SolcNode>()
		walkWithParents(ast, (node, parent) => {
			if (parent !== undefined) parents.set(node, parent)
		})
		walk(ast, node => {
			const assigned = node.nodeType === 'Assignment' && text(node, 'operator') === '=' ? child(node, 'leftHandSide') : undefined
			const deleted = node.nodeType === 'UnaryOperation' && text(node, 'operator') === 'delete' ? child(node, 'subExpression') : undefined
			const target = assigned ?? deleted
			const id = target?.nodeType === 'Identifier' ? integer(target, 'referencedDeclaration') : undefined
			const declaration = id === undefined ? undefined : variables.get(id)
			if (id === undefined || declaration?.['stateVariable'] !== true || !analysis.tracked.has(id)) return true
			const rightHandSide = child(node, 'rightHandSide')
			const value = deleted === undefined ? integerOrEnum(rightHandSide, constantValue, analysis.enumValues) : 0n
			if (value === undefined) return true
			const constant = (expression: SolcNode) => integerOrEnum(expression, constantValue, analysis.enumValues)
			transitions.set(id, [...(transitions.get(id) ?? []), { node, value, allowed: guardOf(node, parents, id, constant, { analyzer, variables }) }])
			files.set(node, file)
			return true
		})
	}
	const reachable = new Map<number, bigint[]>()
	for (const [id, writes] of transitions) {
		const declaration = variables.get(id)
		const type = declaration === undefined ? '' : (typeDescription(declaration, 'typeString') ?? '')
		const recorded = analysis.writes.get(id) ?? []
		const initializer = declaration === undefined ? undefined : child(declaration, 'value')
		// Every write must be one of these transitions, so none escapes the analysis.
		if (possibleValues(id, analysis) === undefined || recorded.length !== writes.length + (initializer === undefined ? 0 : 1) || (!/^u?int\d*$/.test(type) && !type.startsWith('enum '))) continue
		const initial = initializer === undefined ? 0n : integerOrEnum(initializer, constantValue, analysis.enumValues)
		if (initial === undefined) continue
		const reached = new Set<bigint>([initial])
		for (let grew = true; grew; ) {
			grew = false
			for (const write of writes) {
				if (reached.has(write.value) || ![...reached].some(value => admits(write.allowed, value))) continue
				reached.add(write.value)
				grew = true
			}
		}
		reachable.set(
			id,
			[...reached].sort((left, right) => (left < right ? -1 : 1)),
		)
		for (const write of writes) {
			if ([...reached].some(value => admits(write.allowed, value)) || !shouldReport(files.get(write.node) ?? '')) continue
			report(write.node, 'unreachable-state', `this write never runs: the checks before it need ${text(declaration ?? write.node, 'name') ?? ''} to hold a value it never reaches`)
		}
	}
	return reachable
}
