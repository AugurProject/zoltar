import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { child, childList, integer, type Report, type SolcNode, text, walk } from './unreachable-ast.mts'
import { type Analyzer, constantInteger } from './unreachable-control-flow.mts'

const mirrored = new Map([
	['<', '>'],
	['<=', '>='],
	['>', '<'],
	['>=', '<='],
	['!=', '!='],
])

function holds(operator: string, left: bigint, right: bigint): boolean {
	switch (operator) {
		case '<':
			return left < right
		case '<=':
			return left <= right
		case '>':
			return left > right
		case '>=':
			return left >= right
		default:
			return left !== right
	}
}

/** The counter a `for` loop declares with a constant start, as `uint256 i = 0` or `uint256 i`. */
function counter(statement: SolcNode, analyzer: Analyzer): { id: number; name: string; start: bigint } | undefined {
	const initialization = child(statement, 'initializationExpression')
	const declarations = initialization?.nodeType === 'VariableDeclarationStatement' ? childList(initialization, 'declarations') : []
	const [declaration] = declarations
	const id = declaration === undefined ? undefined : integer(declaration, 'id')
	if (initialization === undefined || declaration === undefined || id === undefined || declarations.length !== 1) return undefined
	const value = child(initialization, 'initialValue')
	const start = value === undefined ? 0n : constantInteger(value, analyzer.constantValue)
	return start === undefined ? undefined : { id, name: text(declaration, 'name') ?? '', start }
}

/** How much `i++`, `++i`, `i--`, `i += c`, or `i -= c` changes the counter each iteration. */
function step(expression: SolcNode | undefined, id: number, analyzer: Analyzer): bigint | undefined {
	const inner = expression?.nodeType === 'ExpressionStatement' ? child(expression, 'expression') : undefined
	if (inner?.nodeType === 'UnaryOperation') {
		const operand = child(inner, 'subExpression')
		if (operand?.nodeType !== 'Identifier' || integer(operand, 'referencedDeclaration') !== id) return undefined
		const operator = text(inner, 'operator')
		if (operator === '++') return 1n
		return operator === '--' ? -1n : undefined
	}
	const target = inner?.nodeType === 'Assignment' ? child(inner, 'leftHandSide') : undefined
	if (inner === undefined || target?.nodeType !== 'Identifier' || integer(target, 'referencedDeclaration') !== id) return undefined
	const amount = constantInteger(child(inner, 'rightHandSide'), analyzer.constantValue)
	const operator = text(inner, 'operator')
	if (amount === undefined || amount <= 0n) return undefined
	if (operator === '+=') return amount
	return operator === '-=' ? -amount : undefined
}

/** Whether a loop body may change the counter: an assignment, increment, `delete`, or assembly reference to it. */
function writes(body: SolcNode | undefined, id: number): boolean {
	let written = false
	if (body === undefined) return false
	walk(body, node => {
		const assigned = node.nodeType === 'Assignment' ? child(node, 'leftHandSide') : undefined
		const changed = node.nodeType === 'UnaryOperation' && ['++', '--', 'delete'].includes(text(node, 'operator') ?? '') ? child(node, 'subExpression') : undefined
		const target = assigned ?? changed
		if (target?.nodeType === 'Identifier' && integer(target, 'referencedDeclaration') === id) written = true
		const external = node.nodeType === 'InlineAssembly' ? node['externalReferences'] : undefined
		if (Array.isArray(external) && external.some(reference => isPlainRecord(reference) && reference['declaration'] === id)) written = true
		return !written
	})
	return written
}

/**
 * Reports `for` loops whose constant start, constant bound, and fixed step make the body run never or at most once:
 * `for (uint256 i; i < 0; i++)` or `for (uint256 i = 3; i < 4; i++)`. Bodies that change the counter are skipped.
 */
export function reportFixedLoops(node: SolcNode, report: Report, analyzer: Analyzer): void {
	if (node.nodeType !== 'ForStatement') return
	const found = counter(node, analyzer)
	const condition = child(node, 'condition')
	if (found === undefined || condition?.nodeType !== 'BinaryOperation') return
	const left = child(condition, 'leftExpression')
	const right = child(condition, 'rightExpression')
	const operator = text(condition, 'operator') ?? ''
	const counterOnLeft = left?.nodeType === 'Identifier' && integer(left, 'referencedDeclaration') === found.id
	const counterOnRight = right?.nodeType === 'Identifier' && integer(right, 'referencedDeclaration') === found.id
	const bound = constantInteger(counterOnLeft ? right : left, analyzer.constantValue)
	const ordered = counterOnLeft ? operator : mirrored.get(operator)
	const increment = step(child(node, 'loopExpression'), found.id, analyzer)
	const body = child(node, 'body')
	if (counterOnLeft === counterOnRight || bound === undefined || ordered === undefined || !mirrored.has(ordered) || increment === undefined || writes(body, found.id)) return
	if (!holds(ordered, found.start, bound)) {
		if (body !== undefined) report(body, 'fixed-loop', `loop body never runs: ${found.name} starts at ${found.start}, where the condition already fails`)
		return
	}
	if (!holds(ordered, found.start + increment, bound)) report(node, 'fixed-loop', `loop runs at most once (${found.name} = ${found.start}), so it need not be a loop`)
}
