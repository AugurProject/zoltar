import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { builtinName, child, childList, expressionKey, integer, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import { type Analyzer, type ConstantLookup, constantInteger, type IntegerRange, integerRange, statementCompletions } from './unreachable-control-flow.mts'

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
export function reportTautologicalComparison(node: SolcNode, report: Report, constantValue: ConstantLookup): void {
	const operator = node.nodeType === 'BinaryOperation' ? text(node, 'operator') : undefined
	if (operator === undefined || !mirroredOperators.has(operator)) return
	const left = child(node, 'leftExpression')
	const right = child(node, 'rightExpression')
	const leftConstant = constantInteger(left, constantValue)
	const rightConstant = constantInteger(right, constantValue)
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

/**
 * A condition known to hold or fail at a point: `holds` is the truth of the expression with leading `!` removed. A range
 * fact also bounds one integer local, as `x < 10` does.
 */
type Fact = { key: string; holds: boolean; line: number; variables: ReadonlySet<number>; range?: { variable: number; name: string; bounds: IntegerRange }; fromCallers?: true }

/** The values each argument of a call can hold where it is made, or nothing when unknown or not an integer. */
export type ArgumentRanges = readonly (IntegerRange | undefined)[]

export type ConditionContext = {
	analyzer: Analyzer
	report: Report
	/** Every variable declaration by id, to tell value-typed locals from state and storage references. */
	variables: ReadonlyMap<number, SolcNode>
	/** Ranges every caller keeps a parameter within, which hold throughout the function. */
	parameterRanges?: ReadonlyMap<number, IntegerRange>
	/** Receives each call with the ranges its arguments hold at the call. */
	recordCall?: (call: SolcNode, ranges: ArgumentRanges) => void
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

const negatedOperators = new Map([
	['<', '>='],
	['<=', '>'],
	['>', '<='],
	['>=', '<'],
	['==', '!='],
	['!=', '=='],
])

type Comparison = { variable: number; name: string; type: IntegerRange; operator: string; constant: bigint }

/** `local <op> constant` (either order, through `!` and parentheses), normalized to the form the condition asserts. */
function integerComparison(condition: SolcNode, context: ConditionContext): Comparison | undefined {
	let current = condition
	let positive = true
	for (;;) {
		const components = current.nodeType === 'TupleExpression' && current['isInlineArray'] !== true ? childList(current, 'components') : []
		const negated = current.nodeType === 'UnaryOperation' && text(current, 'operator') === '!' ? child(current, 'subExpression') : undefined
		const inner = components.length === 1 ? components[0] : negated
		if (inner === undefined) break
		if (negated !== undefined) positive = !positive
		current = inner
	}
	const operator = current.nodeType === 'BinaryOperation' ? text(current, 'operator') : undefined
	if (operator === undefined || !mirroredOperators.has(operator)) return undefined
	const left = child(current, 'leftExpression')
	const right = child(current, 'rightExpression')
	const rightConstant = constantInteger(right, context.analyzer.constantValue)
	const leftConstant = constantInteger(left, context.analyzer.constantValue)
	const local = rightConstant === undefined ? right : left
	const constant = rightConstant ?? leftConstant
	const ordered = rightConstant === undefined ? mirroredOperators.get(operator) : operator
	if (local?.nodeType !== 'Identifier' || constant === undefined || ordered === undefined || (leftConstant !== undefined && rightConstant !== undefined)) return undefined
	const variable = integer(local, 'referencedDeclaration')
	const declaration = variable === undefined ? undefined : context.variables.get(variable)
	const type = integerRange(typeDescription(local, 'typeString'))
	if (variable === undefined || declaration === undefined || type === undefined || declaration['stateVariable'] === true || declaration['constant'] === true) return undefined
	const asserted = positive ? ordered : negatedOperators.get(ordered)
	return asserted === undefined ? undefined : { variable, name: text(local, 'name') ?? '', type, operator: asserted, constant }
}

/** The values a comparison allows, or nothing for `!=`, which does not narrow to one interval. */
function allowedRange({ type, operator, constant }: Comparison): IntegerRange | undefined {
	switch (operator) {
		case '<':
			return { minimum: type.minimum, maximum: constant - 1n }
		case '<=':
			return { minimum: type.minimum, maximum: constant }
		case '>':
			return { minimum: constant + 1n, maximum: type.maximum }
		case '>=':
			return { minimum: constant, maximum: type.maximum }
		case '==':
			return { minimum: constant, maximum: constant }
		default:
			return undefined
	}
}

function rangeFactFor(condition: SolcNode | undefined, holds: boolean, context: ConditionContext): Fact | undefined {
	const comparison = condition === undefined ? undefined : integerComparison(condition, context)
	if (condition === undefined || comparison === undefined) return undefined
	const operator = holds ? comparison.operator : negatedOperators.get(comparison.operator)
	const bounds = operator === undefined ? undefined : allowedRange({ ...comparison, operator })
	if (bounds === undefined) return undefined
	const line = context.analyzer.lineOf(condition)
	return { key: `range:${comparison.variable}:${line}:${holds}`, holds: true, line, variables: new Set([comparison.variable]), range: { variable: comparison.variable, name: comparison.name, bounds } }
}

function checkRange(condition: SolcNode, known: readonly Fact[], context: ConditionContext): void {
	const comparison = integerComparison(condition, context)
	if (comparison === undefined) return
	const limits = known.filter(fact => fact.range?.variable === comparison.variable)
	if (limits.length === 0) return
	let bounds = comparison.type
	for (const fact of limits) {
		const limit = fact.range?.bounds ?? bounds
		bounds = { minimum: limit.minimum > bounds.minimum ? limit.minimum : bounds.minimum, maximum: limit.maximum < bounds.maximum ? limit.maximum : bounds.maximum }
	}
	const outcome = comparisonOutcome(bounds, comparison.operator, comparison.constant)
	if (outcome === undefined) return
	const lines = [...new Set(limits.filter(fact => fact.fromCallers === undefined).map(fact => fact.line))]
	const origins = [...(lines.length === 0 ? [] : [`line ${lines.join(', ')}`]), ...(limits.some(fact => fact.fromCallers) ? ['every caller'] : [])]
	context.report(condition, 'redundant-condition', `condition is always ${outcome} here: ${origins.join(' and ')} limit${origins.length === 1 ? 's' : ''} ${comparison.name} to [${bounds.minimum}, ${bounds.maximum}]`)
}

function checkCondition(condition: SolcNode | undefined, known: readonly Fact[], context: ConditionContext): void {
	if (condition === undefined) return
	const { key, positive } = polarity(condition)
	const fact = known.find(candidate => candidate.key === key)
	if (fact === undefined) {
		checkRange(condition, known, context)
		return
	}
	const message = fact.holds === positive ? `condition is always true here: line ${fact.line} already established it` : `condition is always false here: it contradicts line ${fact.line}`
	context.report(condition, 'redundant-condition', message)
}

/** The facts a condition establishes when it holds (or fails): itself, and the range it implies for an integer local. */
function factsFor(condition: SolcNode | undefined, holds: boolean, context: ConditionContext): Fact[] {
	return [...present(factFor(condition, holds, context, false)), ...present(rangeFactFor(condition, holds, context))]
}

function completesNormally(statement: SolcNode | undefined, context: ConditionContext): boolean {
	return statement === undefined || statementCompletions(statement, context.analyzer).has('normal')
}

function present(fact: Fact | undefined): Fact[] {
	return fact === undefined ? [] : [fact]
}

/** The values an argument holds at a call: a constant, or an integer local narrowed by known range facts. */
function argumentRange(argument: SolcNode, facts: readonly Fact[], context: ConditionContext): IntegerRange | undefined {
	const constant = constantInteger(argument, context.analyzer.constantValue)
	if (constant !== undefined) return { minimum: constant, maximum: constant }
	let bounds = integerRange(typeDescription(argument, 'typeString'))
	const id = argument.nodeType === 'Identifier' ? integer(argument, 'referencedDeclaration') : undefined
	if (bounds === undefined || id === undefined) return bounds
	for (const fact of facts) {
		const limit = fact.range?.variable === id ? fact.range.bounds : undefined
		if (limit !== undefined) bounds = { minimum: limit.minimum > bounds.minimum ? limit.minimum : bounds.minimum, maximum: limit.maximum < bounds.maximum ? limit.maximum : bounds.maximum }
	}
	return bounds
}

/** Passes the calls an expression or simple statement makes, with their argument ranges, to the recorder. Nested blocks are processed on their own. */
function recordCalls(node: SolcNode | undefined, facts: readonly Fact[], context: ConditionContext): void {
	const record = context.recordCall
	if (node === undefined || record === undefined) return
	walk(node, inner => {
		if (inner.nodeType === 'Block' || inner.nodeType === 'UncheckedBlock') return false
		if (inner.nodeType === 'FunctionCall' && text(inner, 'kind') === 'functionCall')
			record(
				inner,
				childList(inner, 'arguments').map(argument => argumentRange(argument, facts, context)),
			)
		return true
	})
}

function processIf(statement: SolcNode, facts: readonly Fact[], chain: readonly Fact[], context: ConditionContext): Fact[] {
	const condition = child(statement, 'condition')
	recordCalls(condition, facts, context)
	const trueBody = child(statement, 'trueBody')
	const falseBody = child(statement, 'falseBody')
	checkCondition(condition, [...facts, ...chain], context)
	const base = invalidate(facts, condition)
	const trueOut = trueBody === undefined ? base : processStatement(trueBody, [...base, ...factsFor(condition, true, context)], [], context)
	const falseFacts = [...base, ...factsFor(condition, false, context)]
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
	recordCalls(child(statement, 'initializationExpression'), facts, context)
	const stable = invalidate(facts, statement)
	const condition = child(statement, 'condition')
	recordCalls(condition, stable, context)
	recordCalls(child(statement, 'loopExpression'), stable, context)
	if (statement.nodeType !== 'DoWhileStatement') checkCondition(condition, stable, context)
	const entry = statement.nodeType === 'DoWhileStatement' ? stable : [...stable, ...factsFor(condition, true, context)]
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
			recordCalls(child(statement, 'externalCall'), facts, context)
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
			recordCalls(statement, facts, context)
			checkCondition(condition, facts, context)
			return [...invalidate(facts, statement), ...factsFor(condition, true, context)]
		}
		default:
			recordCalls(statement, facts, context)
			return invalidate(facts, statement)
	}
}

/**
 * Reports `if`, loop, `require`, and `assert` conditions already decided by an earlier check on the same path, such as
 * `require(a > 0); if (a > 0)` or a repeated condition in an else-if chain. Facts come from conditions over value-typed
 * locals and constants and end at any assignment to those locals; comparisons of an integer local with a constant also
 * bound its range, so `require(x < 10); if (x > 20)` is reported. Else-if chains also compare conditions that read storage.
 */
export function reportRedundantConditions(definition: SolcNode, context: ConditionContext): void {
	const body = child(definition, 'body')
	if (body === undefined) return
	const seeded: Fact[] = []
	for (const parameter of childList(child(definition, 'parameters') ?? definition, 'parameters')) {
		const id = integer(parameter, 'id')
		const bounds = id === undefined ? undefined : context.parameterRanges?.get(id)
		if (id !== undefined && bounds !== undefined) seeded.push({ key: `callers:${id}`, holds: true, line: 0, variables: new Set([id]), range: { variable: id, name: text(parameter, 'name') ?? '', bounds }, fromCallers: true })
	}
	processStatement(body, seeded, [], context)
}

/** Reports `if`/`else` branches and conditional-expression operands that do the same thing, so the condition decides nothing. */
export function reportIdenticalBranches(node: SolcNode, report: Report): void {
	const statement = node.nodeType === 'IfStatement'
	if (!statement && node.nodeType !== 'Conditional') return
	const first = child(node, statement ? 'trueBody' : 'trueExpression')
	const second = child(node, statement ? 'falseBody' : 'falseExpression')
	const what = statement ? 'if and else branches' : 'both operands of this conditional expression'
	if (first !== undefined && second !== undefined && expressionKey(first) === expressionKey(second)) report(node, 'identical-branches', `${what} are identical, so the condition decides nothing`)
}
