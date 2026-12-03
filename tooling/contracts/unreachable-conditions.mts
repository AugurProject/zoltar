import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { builtinName, child, childList, expressionKey, integer, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import { type Analyzer, statementCompletions } from './unreachable-control-flow.mts'

type IntegerRange = { minimum: bigint; maximum: bigint }

function integerRange(type: string | undefined): IntegerRange | undefined {
	if (type === undefined) return undefined
	const match = /^(u?)int(\d*)$/.exec(type)
	if (match === null) return undefined
	const bits = BigInt(match[2] === undefined || match[2] === '' ? 256 : Number.parseInt(match[2], 10))
	if (match[1] === 'u') return { minimum: 0n, maximum: 2n ** bits - 1n }
	return { minimum: -(2n ** (bits - 1n)), maximum: 2n ** (bits - 1n) - 1n }
}

/** The value of a compile-time integer: a rational constant solc printed in full, or `type(T).min` / `type(T).max`. */
function constantInteger(expression: SolcNode | undefined): bigint | undefined {
	if (expression === undefined) return undefined
	const constant = /^int_const (-?\d+)$/.exec(typeDescription(expression, 'typeString') ?? '')?.[1]
	if (constant !== undefined) return BigInt(constant)
	const bound = expression.nodeType === 'MemberAccess' ? text(expression, 'memberName') : undefined
	if (bound !== 'min' && bound !== 'max') return undefined
	const typeQuery = child(expression, 'expression')
	const typeArgument = typeQuery === undefined ? undefined : childList(typeQuery, 'arguments')[0]
	const typeName = typeArgument === undefined ? undefined : child(typeArgument, 'typeName')
	const range = integerRange(typeName === undefined ? undefined : text(typeName, 'name'))
	if (range === undefined) return undefined
	return bound === 'min' ? range.minimum : range.maximum
}

const mirroredOperators = new Map([
	['<', '>'],
	['<=', '>='],
	['>', '<'],
	['>=', '<='],
	['==', '=='],
	['!=', '!='],
])

function decided(alwaysTrue: boolean, alwaysFalse: boolean): boolean | undefined {
	if (alwaysTrue) return true
	if (alwaysFalse) return false
	return undefined
}

/** Whether `value <operator> constant` holds for every value in the range, for none, or depends on the value. */
function comparisonOutcome(range: IntegerRange, operator: string, constant: bigint): boolean | undefined {
	const { minimum, maximum } = range
	const outOfRange = constant < minimum || constant > maximum
	switch (operator) {
		case '<':
			return decided(maximum < constant, minimum >= constant)
		case '<=':
			return decided(maximum <= constant, minimum > constant)
		case '>':
			return decided(minimum > constant, maximum <= constant)
		case '>=':
			return decided(minimum >= constant, maximum < constant)
		case '==':
			return decided(false, outOfRange)
		case '!=':
			return decided(outOfRange, false)
		default:
			return undefined
	}
}

/** Reports comparisons whose result the operand's integer type already fixes, such as `unsignedValue >= 0`. */
export function reportTautologicalComparison(node: SolcNode, report: Report): void {
	const operator = node.nodeType === 'BinaryOperation' ? text(node, 'operator') : undefined
	if (operator === undefined || !mirroredOperators.has(operator)) return
	const left = child(node, 'leftExpression')
	const right = child(node, 'rightExpression')
	const leftConstant = constantInteger(left)
	const rightConstant = constantInteger(right)
	if ((leftConstant === undefined) === (rightConstant === undefined)) return
	const variable = leftConstant === undefined ? left : right
	const constant = leftConstant ?? rightConstant
	const type = variable === undefined ? undefined : typeDescription(variable, 'typeString')
	const range = integerRange(type)
	const effectiveOperator = leftConstant === undefined ? operator : mirroredOperators.get(operator)
	if (range === undefined || constant === undefined || effectiveOperator === undefined) return
	const outcome = comparisonOutcome(range, effectiveOperator, constant)
	if (outcome !== undefined) report(node, 'tautological-comparison', `comparison is always ${outcome} because a ${type ?? 'integer'} value is always within [${range.minimum}, ${range.maximum}]`)
}

/** A condition known to hold or fail at a point: `holds` is the truth of the expression with leading `!` removed. */
type Fact = { key: string; holds: boolean; line: number; variables: ReadonlySet<number> }

export type ConditionContext = {
	analyzer: Analyzer
	report: Report
	/** Every variable declaration by id, to tell value-typed locals from state and storage references. */
	variables: ReadonlyMap<number, SolcNode>
}

/** Strips parentheses and `!`, returning the remaining expression's key and whether the original asserts it true. */
function polarity(expression: SolcNode): { key: string; positive: boolean } {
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
function factVariables(expression: SolcNode, variables: ReadonlyMap<number, SolcNode>): Set<number> | undefined {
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

/** Reads storage or calls nothing that could change between two consecutive conditions of an else-if chain. */
function isSideEffectFree(expression: SolcNode): boolean {
	let free = true
	walk(expression, node => {
		if (node.nodeType === 'Assignment' || node.nodeType === 'NewExpression' || node.nodeType === 'FunctionCallOptions') free = false
		if (node.nodeType === 'UnaryOperation' && ['++', '--', 'delete'].includes(text(node, 'operator') ?? '')) free = false
		if (node.nodeType === 'FunctionCall' && text(node, 'kind') === 'functionCall') free = false
		return free
	})
	return free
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
function writtenVariables(node: SolcNode): Set<number> {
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

function invalidate(facts: readonly Fact[], node: SolcNode | undefined): Fact[] {
	if (node === undefined) return [...facts]
	const written = writtenVariables(node)
	return facts.filter(fact => ![...fact.variables].some(variable => written.has(variable)))
}

function intersect(left: readonly Fact[], right: readonly Fact[]): Fact[] {
	return left.filter(fact => right.some(other => other.key === fact.key && other.holds === fact.holds))
}

function factFor(condition: SolcNode | undefined, holds: boolean, context: ConditionContext, allowState: boolean): Fact | undefined {
	if (condition === undefined) return undefined
	const variables = factVariables(condition, context.variables)
	if (variables === undefined && !(allowState && isSideEffectFree(condition))) return undefined
	const { key, positive } = polarity(condition)
	return { key, holds: holds === positive, line: context.analyzer.lineOf(condition), variables: variables ?? new Set() }
}

function checkCondition(condition: SolcNode | undefined, known: readonly Fact[], context: ConditionContext): void {
	if (condition === undefined) return
	const { key, positive } = polarity(condition)
	const fact = known.find(candidate => candidate.key === key)
	if (fact === undefined) return
	const message = fact.holds === positive ? `condition is always true here: line ${fact.line} already established it` : `condition is always false here: it contradicts line ${fact.line}`
	context.report(condition, 'redundant-condition', message)
}

function completesNormally(statement: SolcNode | undefined, context: ConditionContext): boolean {
	return statement === undefined || statementCompletions(statement, context.analyzer).has('normal')
}

function present(fact: Fact | undefined): Fact[] {
	return fact === undefined ? [] : [fact]
}

function processIf(statement: SolcNode, facts: readonly Fact[], chain: readonly Fact[], context: ConditionContext): Fact[] {
	const condition = child(statement, 'condition')
	const trueBody = child(statement, 'trueBody')
	const falseBody = child(statement, 'falseBody')
	checkCondition(condition, [...facts, ...chain], context)
	const base = invalidate(facts, condition)
	const trueOut = trueBody === undefined ? base : processStatement(trueBody, [...base, ...present(factFor(condition, true, context, false))], [], context)
	const falseFacts = [...base, ...present(factFor(condition, false, context, false))]
	// Only conditions run between the links of an else-if chain, so a repeated condition there is redundant even if it reads
	// storage, unless a condition in between has side effects that may change what the earlier ones read.
	const chainSurvives = falseBody?.nodeType === 'IfStatement' && condition !== undefined && isSideEffectFree(condition)
	const elseChain = chainSurvives ? [...invalidate(chain, condition), ...present(factFor(condition, false, context, true))] : []
	const falseOut = falseBody === undefined ? falseFacts : processStatement(falseBody, falseFacts, elseChain, context)
	const trueContinues = completesNormally(trueBody, context)
	const falseContinues = completesNormally(falseBody, context)
	if (!trueContinues) return falseContinues ? falseOut : []
	return falseContinues ? intersect(trueOut, falseOut) : trueOut
}

function processLoop(statement: SolcNode, facts: readonly Fact[], context: ConditionContext): Fact[] {
	// Facts about variables the loop assigns do not survive from one iteration to the next.
	const stable = invalidate(facts, statement)
	const condition = child(statement, 'condition')
	if (statement.nodeType !== 'DoWhileStatement') checkCondition(condition, stable, context)
	const entry = statement.nodeType === 'DoWhileStatement' ? stable : [...stable, ...present(factFor(condition, true, context, false))]
	const body = child(statement, 'body')
	if (body !== undefined) processStatement(body, entry, [], context)
	return stable
}

function processStatement(statement: SolcNode, facts: readonly Fact[], chain: readonly Fact[], context: ConditionContext): Fact[] {
	switch (statement.nodeType) {
		case 'Block':
		case 'UncheckedBlock':
			return childList(statement, 'statements').reduce<Fact[]>((current, inner) => processStatement(inner, current, [], context), [...facts])
		case 'IfStatement':
			return processIf(statement, facts, chain, context)
		case 'WhileStatement':
		case 'ForStatement':
		case 'DoWhileStatement':
			return processLoop(statement, facts, context)
		case 'TryStatement': {
			const afterCall = invalidate(facts, child(statement, 'externalCall'))
			for (const clause of childList(statement, 'clauses')) {
				const block = child(clause, 'block')
				if (block !== undefined) processStatement(block, afterCall, [], context)
			}
			return invalidate(facts, statement)
		}
		case 'ExpressionStatement': {
			const expression = child(statement, 'expression')
			const builtin = expression?.nodeType === 'FunctionCall' ? builtinName(child(expression, 'expression')) : undefined
			const condition = builtin === 'require' || builtin === 'assert' ? childList(expression ?? statement, 'arguments')[0] : undefined
			checkCondition(condition, facts, context)
			return [...invalidate(facts, statement), ...present(factFor(condition, true, context, false))]
		}
		default:
			return invalidate(facts, statement)
	}
}

/**
 * Reports `if`, loop, `require`, and `assert` conditions already decided by an earlier check on the same path, such as
 * `require(a > 0); if (a > 0)` or a repeated condition in an else-if chain. Facts come from conditions over value-typed
 * locals and constants and end at any assignment to those locals; else-if chains also compare conditions that read storage.
 */
export function reportRedundantConditions(body: SolcNode, context: ConditionContext): void {
	processStatement(body, [], [], context)
}
