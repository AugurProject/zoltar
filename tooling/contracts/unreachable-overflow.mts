import { type AnalyzedSource, child, expressionKey, integer, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import { factVariables, isSideEffectFree, unparenthesized, writtenVariables } from './unreachable-facts.mts'

const mirrored = new Map([
	['<', '>'],
	['<=', '>='],
	['>', '<'],
	['>=', '<='],
	['==', '=='],
	['!=', '!='],
])

/** Each guard shape: the comparison of the checked result with an operand, and its outcome for each operator. */
const outcomes: Readonly<Record<string, Readonly<Record<string, boolean>>>> = {
	'+': { '>=': true, '<': false },
	'-': { '<=': true, '>': false },
	'/': { '==': true, '!=': false },
}

const reasons: Readonly<Record<string, string>> = {
	'+': 'checked addition reverts on overflow, so the sum is never below either operand',
	'-': 'checked subtraction reverts on underflow, so the difference never exceeds the value subtracted from',
	'/': 'checked multiplication reverts on overflow, so dividing the product by one factor gives back the other',
}

type Scope = { unchecked: ReadonlySet<SolcNode>; locals: ReadonlyMap<number, SolcNode>; variables: ReadonlyMap<number, SolcNode>; written: ReadonlySet<number> }

/**
 * The checked unsigned arithmetic an operand computes, directly or through a local that keeps its initializer. Reading
 * through a local needs operands that are locals or constants the function never reassigns, so they still hold the
 * values the arithmetic used.
 */
function arithmetic(operand: SolcNode, scope: Scope): SolcNode | undefined {
	let node = unparenthesized(operand)
	const local = node.nodeType === 'Identifier' ? integer(node, 'referencedDeclaration') : undefined
	const initializer = local === undefined ? undefined : scope.locals.get(local)
	if (initializer !== undefined) {
		const read = factVariables(initializer, scope.variables)
		if (read === undefined || [...read].some(variable => scope.written.has(variable))) return undefined
		node = unparenthesized(initializer)
	}
	const operator = node.nodeType === 'BinaryOperation' ? text(node, 'operator') : undefined
	if (operator === undefined || !(operator in outcomes) || scope.unchecked.has(node) || !/^uint\d*$/.test(typeDescription(node, 'typeString') ?? '')) return undefined
	return node
}

/** The operands the result is compared against for the guard to be decided: either addend, the minuend, or the other factor. */
function guardedOperands(node: SolcNode, scope: Scope): string[] {
	const left = child(node, 'leftExpression')
	const right = child(node, 'rightExpression')
	if (left === undefined || right === undefined) return []
	const operator = text(node, 'operator')
	if (operator === '+') return [expressionKey(unparenthesized(left)), expressionKey(unparenthesized(right))]
	if (operator === '-') return [expressionKey(unparenthesized(left))]
	const product = unparenthesized(left)
	if (product.nodeType !== 'BinaryOperation' || text(product, 'operator') !== '*' || scope.unchecked.has(product)) return []
	const factors = [child(product, 'leftExpression'), child(product, 'rightExpression')].flatMap(factor => (factor === undefined ? [] : [expressionKey(unparenthesized(factor))]))
	const divisor = expressionKey(unparenthesized(right))
	const [first, second] = factors
	if (first === undefined || second === undefined) return []
	if (divisor === first) return [second]
	return divisor === second ? [first] : []
}

function checkComparison(comparison: SolcNode, scope: Scope, report: Report): void {
	const operator = text(comparison, 'operator') ?? ''
	const left = child(comparison, 'leftExpression')
	const right = child(comparison, 'rightExpression')
	if (left === undefined || right === undefined || !mirrored.has(operator) || !isSideEffectFree(comparison)) return
	const sides = [
		{ result: left, compared: right, operator },
		{ result: right, compared: left, operator: mirrored.get(operator) ?? '' },
	]
	for (const side of sides) {
		const node = arithmetic(side.result, scope)
		const kind = node === undefined ? undefined : text(node, 'operator')
		const outcome = kind === undefined ? undefined : outcomes[kind]?.[side.operator]
		if (node === undefined || kind === undefined || outcome === undefined) continue
		const compared = expressionKey(unparenthesized(side.compared))
		if (!guardedOperands(node, scope).includes(compared)) continue
		report(comparison, 'tautological-comparison', `comparison is always ${outcome}: ${reasons[kind] ?? ''}`)
		return
	}
}

export type OverflowContext = { sources: readonly AnalyzedSource[]; variables: ReadonlyMap<number, SolcNode>; locals: ReadonlyMap<number, SolcNode>; shouldReport: (file: string) => boolean; report: Report }

/**
 * Reports overflow and underflow guards that Solidity 0.8 checked arithmetic makes redundant, such as
 * `require(a + b >= a)`, `a - b <= a`, and `a * b / a == b`, directly or through a local holding the result. Arithmetic
 * inside `unchecked` wraps instead, so its guards are real.
 */
export function reportCheckedArithmeticGuards({ sources, variables, locals, shouldReport, report }: OverflowContext): void {
	for (const { file, ast } of sources) {
		if (!shouldReport(file)) continue
		const unchecked = new Set<SolcNode>()
		walk(ast, node => {
			if (node.nodeType === 'UncheckedBlock')
				walk(node, inner => {
					unchecked.add(inner)
					return true
				})
			return true
		})
		walk(ast, definition => {
			if (definition.nodeType !== 'FunctionDefinition' && definition.nodeType !== 'ModifierDefinition') return true
			const body = child(definition, 'body')
			if (body === undefined) return false
			const scope = { unchecked, locals, variables, written: writtenVariables(body) }
			walk(body, node => {
				if (node.nodeType === 'BinaryOperation') checkComparison(node, scope, report)
				return true
			})
			return false
		})
	}
}
