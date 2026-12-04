import { builtinName, child, childList, integer, isSeparateFrameCall, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'

/**
 * How control can leave a statement. `normal` continues with the next statement, `return` goes back to the caller,
 * and `halt` ends the whole call successfully, as assembly `return` and `stop` do.
 */
export type Completion = 'normal' | 'return' | 'halt' | 'revert' | 'break' | 'continue'
export type Completions = ReadonlySet<Completion>

export const NORMAL: Completions = new Set(['normal'])
const REVERT: Completions = new Set(['revert'])
const RETURN: Completions = new Set(['return'])

/**
 * The value expression of a declaration known to be constant: a `constant` variable's initializer, or the argument every
 * caller passes for a parameter. solc rejects cycles between constants.
 */
export type ConstantLookup = (declaration: number) => SolcNode | undefined

export type IntegerRange = { minimum: bigint; maximum: bigint }

/**
 * A synthetic value standing for a declaration's zero default, which a constant lookup returns for state nothing ever
 * assigns. Reads through it, such as a mapping entry or a struct field, are the default too.
 */
export function defaultValueNode(typeString: string | undefined): SolcNode {
	if (typeString === 'bool') return { nodeType: 'Literal', src: '0:0:-1', kind: 'bool', value: 'false', defaultValue: true }
	return { nodeType: 'Literal', src: '0:0:-1', kind: 'number', value: '0', defaultValue: true, typeDescriptions: { typeString: 'int_const 0', typeIdentifier: 't_rational_0_by_1' } }
}

/** A synthetic literal for a value a constant lookup knows, such as what a function always returns. */
export function literalNode(value: boolean | bigint): SolcNode {
	if (typeof value === 'boolean') return { nodeType: 'Literal', src: '0:0:-1', kind: 'bool', value: String(value), typeDescriptions: { typeString: 'bool', typeIdentifier: 't_bool' } }
	return { nodeType: 'Literal', src: '0:0:-1', kind: 'number', value: String(value), typeDescriptions: { typeString: `int_const ${value}`, typeIdentifier: 't_rational' } }
}

/**
 * Where the outside values a folded expression reads come from, such as the constructor argument every deployment passes:
 * the `origin` notes of the constants it reads, directly or through other constants.
 */
function constantOrigins(expression: SolcNode | undefined, constantValue: ConstantLookup, depth = 0): string[] {
	const notes = new Set<string>()
	if (expression === undefined || depth > 4) return []
	walk(expression, node => {
		const id = lookedUp(node)
		const value = id === undefined ? undefined : constantValue(id)
		const origin = value === undefined ? undefined : text(value, 'origin')
		if (origin !== undefined) notes.add(origin)
		else if (value !== undefined) for (const note of constantOrigins(value, constantValue, depth + 1)) notes.add(note)
		return true
	})
	return [...notes]
}

/**
 * The declaration a value expression reads through the lookup: a variable an identifier or member names, or the function
 * a call invokes, whose constant is what it always returns. Function references that are not called are not values, and
 * `super` calls dispatch past the declaration solc resolved.
 */
function lookedUp(expression: SolcNode): number | undefined {
	if (expression.nodeType === 'Identifier' || expression.nodeType === 'MemberAccess') {
		return (typeDescription(expression, 'typeIdentifier') ?? '').startsWith('t_function') ? undefined : integer(expression, 'referencedDeclaration')
	}
	if (expression.nodeType !== 'FunctionCall' || text(expression, 'kind') !== 'functionCall') return undefined
	const callee = child(expression, 'expression')
	const receiver = callee?.nodeType === 'MemberAccess' ? child(callee, 'expression') : undefined
	if (callee === undefined || (receiver?.nodeType === 'Identifier' && text(receiver, 'name') === 'super')) return undefined
	return callee.nodeType === 'Identifier' || callee.nodeType === 'MemberAccess' ? integer(callee, 'referencedDeclaration') : undefined
}

/**
 * Whether an index, struct-field, or array-length read starts from a variable whose value is its default, so the read
 * returns the default as well. Other members, such as an address's `balance`, do not derive from the variable's value.
 */
function readsDefault(expression: SolcNode, constantValue: ConstantLookup): boolean {
	let current: SolcNode | undefined = expression
	let climbed = false
	while (current?.nodeType === 'IndexAccess' || current?.nodeType === 'MemberAccess') {
		if (current.nodeType === 'MemberAccess') {
			const base = child(current, 'expression')
			const baseType = base === undefined ? '' : (typeDescription(base, 'typeIdentifier') ?? '')
			const member = text(current, 'memberName')
			if (!baseType.startsWith('t_struct') && !(member === 'length' && /^t_(?:array|bytes)/.test(baseType))) return false
			current = base
		} else current = child(current, 'baseExpression')
		climbed = true
	}
	const root = current?.nodeType === 'Identifier' ? integer(current, 'referencedDeclaration') : undefined
	return climbed && root !== undefined && constantValue(root)?.['defaultValue'] === true
}

/** The value range of an integer type name such as `uint8` or `int256`. */
export function integerRange(type: string | undefined): IntegerRange | undefined {
	if (type === undefined) return undefined
	const match = /^(u?)int(\d*)$/.exec(type)
	if (match === null) return undefined
	const bits = BigInt(match[2] === undefined || match[2] === '' ? 256 : Number.parseInt(match[2], 10))
	if (match[1] === 'u') return { minimum: 0n, maximum: 2n ** bits - 1n }
	return { minimum: -(2n ** (bits - 1n)), maximum: 2n ** (bits - 1n) - 1n }
}

function foldArithmetic(operator: string | undefined, left: bigint, right: bigint): bigint | undefined {
	switch (operator) {
		case '+':
			return left + right
		case '-':
			return left - right
		case '*':
			return left * right
		case '/':
			return right === 0n ? undefined : left / right
		case '%':
			return right === 0n ? undefined : left % right
		case '**':
			return right < 0n || right > 256n ? undefined : left ** right
		case '<<':
			return right < 0n || right > 256n ? undefined : left << right
		case '>>':
			return right < 0n ? undefined : left >> right
		default:
			return undefined
	}
}

/**
 * Folds compile-time integers: rational constants solc printed in full, `type(T).min/max`, constants and constant
 * parameters, and arithmetic over them. A result outside the expression's integer type is not folded.
 */
export function constantInteger(expression: SolcNode | undefined, constantValue: ConstantLookup): bigint | undefined {
	if (expression === undefined) return undefined
	const rational = /^int_const (-?\d+)$/.exec(typeDescription(expression, 'typeString') ?? '')?.[1]
	if (rational !== undefined) return BigInt(rational)
	let value: bigint | undefined
	if (expression.nodeType === 'MemberAccess' && ['min', 'max'].includes(text(expression, 'memberName') ?? '')) {
		const typeQuery = child(expression, 'expression')
		const typeArgument = typeQuery === undefined ? undefined : childList(typeQuery, 'arguments')[0]
		const typeName = typeArgument === undefined ? undefined : child(typeArgument, 'typeName')
		const range = integerRange(typeName === undefined ? undefined : text(typeName, 'name'))
		if (range !== undefined) return text(expression, 'memberName') === 'min' ? range.minimum : range.maximum
	}
	if (expression.nodeType === 'Identifier' || expression.nodeType === 'MemberAccess' || (expression.nodeType === 'FunctionCall' && text(expression, 'kind') === 'functionCall')) {
		const declaration = lookedUp(expression)
		value = declaration === undefined ? undefined : constantInteger(constantValue(declaration), constantValue)
	} else if (expression.nodeType === 'TupleExpression' && expression['isInlineArray'] !== true && childList(expression, 'components').length === 1) {
		value = constantInteger(childList(expression, 'components')[0], constantValue)
	} else if (expression.nodeType === 'UnaryOperation' && text(expression, 'operator') === '-') {
		const operand = constantInteger(child(expression, 'subExpression'), constantValue)
		value = operand === undefined ? undefined : -operand
	} else if (expression.nodeType === 'BinaryOperation') {
		const left = constantInteger(child(expression, 'leftExpression'), constantValue)
		const right = constantInteger(child(expression, 'rightExpression'), constantValue)
		value = left === undefined || right === undefined ? undefined : foldArithmetic(text(expression, 'operator'), left, right)
	} else if (expression.nodeType === 'FunctionCall' && text(expression, 'kind') === 'typeConversion') {
		value = constantInteger(childList(expression, 'arguments')[0], constantValue)
	}
	if (value === undefined && readsDefault(expression, constantValue)) value = 0n
	const range = integerRange(typeDescription(expression, 'typeString'))
	if (value === undefined || (range !== undefined && (value < range.minimum || value > range.maximum))) return undefined
	return value
}

function compareIntegers(operator: string | undefined, left: bigint, right: bigint): boolean | undefined {
	switch (operator) {
		case '<':
			return left < right
		case '<=':
			return left <= right
		case '>':
			return left > right
		case '>=':
			return left >= right
		case '==':
			return left === right
		case '!=':
			return left !== right
		default:
			return undefined
	}
}

export type Analyzer = {
	/** How a call to this declaration ends when it never returns, whichever override runs; `undefined` if it can return. */
	exitsOfCall: (declaration: number) => Completions | undefined
	constantValue: ConstantLookup
	report: Report | undefined
	lineOf: (node: SolcNode) => number
}

/** Folds `true`, `false`, constants, parentheses, negations, `&&`/`||`, and comparisons of constant integers. */
export function constantBoolean(expression: SolcNode | undefined, constantValue: ConstantLookup): boolean | undefined {
	if (expression === undefined) return undefined
	if (expression.nodeType === 'Literal' && text(expression, 'kind') === 'bool') return text(expression, 'value') === 'true'
	if (expression.nodeType === 'TupleExpression' && expression['isInlineArray'] !== true) {
		const components = expression['components']
		if (Array.isArray(components) && components.length === 1) return constantBoolean(childList(expression, 'components')[0], constantValue)
	}
	if (expression.nodeType === 'UnaryOperation' && text(expression, 'operator') === '!') {
		const value = constantBoolean(child(expression, 'subExpression'), constantValue)
		return value === undefined ? undefined : !value
	}
	if (expression.nodeType === 'Identifier' || expression.nodeType === 'MemberAccess' || expression.nodeType === 'FunctionCall') {
		const declaration = lookedUp(expression)
		const value = declaration === undefined ? undefined : constantBoolean(constantValue(declaration), constantValue)
		if (value !== undefined) return value
	}
	if ((expression.nodeType === 'IndexAccess' || expression.nodeType === 'MemberAccess') && typeDescription(expression, 'typeString') === 'bool' && readsDefault(expression, constantValue)) return false
	if (expression.nodeType !== 'BinaryOperation') return undefined
	const operator = text(expression, 'operator')
	const leftNode = child(expression, 'leftExpression')
	const rightNode = child(expression, 'rightExpression')
	if (operator === '&&' || operator === '||') {
		const left = constantBoolean(leftNode, constantValue)
		const right = constantBoolean(rightNode, constantValue)
		if (left === (operator === '||')) return left
		return left === undefined || right === undefined ? undefined : right
	}
	const left = constantInteger(leftNode, constantValue)
	const right = constantInteger(rightNode, constantValue)
	return left === undefined || right === undefined ? undefined : compareIntegers(operator, left, right)
}

export function sameCompletions(left: Completions | undefined, right: Completions | undefined): boolean {
	if (left === undefined || right === undefined) return left === right
	return left.size === right.size && [...left].every(completion => right.has(completion))
}

function union(...sets: Completions[]): Set<Completion> {
	const result = new Set<Completion>()
	for (const set of sets) for (const completion of set) result.add(completion)
	return result
}

function without(set: Completions, ...removed: Completion[]): Set<Completion> {
	const result = new Set(set)
	for (const completion of removed) result.delete(completion)
	return result
}

function expressionCompletions(expression: SolcNode | undefined, analyzer: Analyzer): Completions {
	if (expression?.nodeType !== 'FunctionCall' || text(expression, 'kind') !== 'functionCall') return NORMAL
	const callee = child(expression, 'expression')
	const builtin = builtinName(callee)
	if (builtin === 'revert') return REVERT
	if ((builtin === 'require' || builtin === 'assert') && constantBoolean(childList(expression, 'arguments')[0], analyzer.constantValue) === false) return REVERT
	const declaration = callee === undefined ? undefined : integer(callee, 'referencedDeclaration')
	if (declaration === undefined || callee === undefined) return NORMAL
	const exits = analyzer.exitsOfCall(declaration)
	if (exits === undefined || !isSeparateFrameCall(callee)) return exits ?? NORMAL
	// Assembly `return` or `stop` ends only the callee's frame, so the caller continues; a revert still propagates.
	return exits.has('halt') ? union(without(exits, 'halt'), NORMAL) : exits
}

const yulTerminators = new Map<string, Completion>([
	['revert', 'revert'],
	['invalid', 'revert'],
	['return', 'halt'],
	['stop', 'halt'],
	['selfdestruct', 'halt'],
])

function yulCallName(node: SolcNode): string | undefined {
	const name = node.nodeType === 'YulFunctionCall' ? child(node, 'functionName') : undefined
	return name === undefined ? undefined : text(name, 'name')
}

function yulStatementTerminator(statement: SolcNode): Completion | undefined {
	const call = statement.nodeType === 'YulExpressionStatement' ? child(statement, 'expression') : undefined
	return call === undefined ? undefined : yulTerminators.get(yulCallName(call) ?? '')
}

/** Ways a nested Yul statement can leave the assembly block; nested control flow may also fall through. */
function nestedYulExits(statement: SolcNode): Set<Completion> {
	const exits = new Set<Completion>()
	walk(statement, node => {
		const exit = yulTerminators.get(yulCallName(node) ?? '')
		if (exit !== undefined) exits.add(exit)
		return true
	})
	return exits
}

/** A top-level `revert(...)` or `return(...)` ends the block; one nested under `if`, `switch`, or `for` might not run. */
function assemblyCompletions(statement: SolcNode): Completions {
	const block = child(statement, 'AST')
	if (block === undefined) return NORMAL
	const result = new Set<Completion>()
	for (const operation of childList(block, 'statements')) {
		const exit = yulStatementTerminator(operation)
		if (exit !== undefined) {
			result.add(exit)
			return result
		}
		for (const nestedExit of nestedYulExits(operation)) result.add(nestedExit)
	}
	result.add('normal')
	return result
}

const yulJumps = new Set(['YulLeave', 'YulBreak', 'YulContinue'])

/**
 * Reports Yul statements after a terminating call, `leave`, `break`, or `continue` in the same block, and Yul functions
 * nothing outside their own body calls. Function definitions are hoisted, so one placed after a terminator is not dead.
 */
export function reportAssemblyDeadCode(assembly: SolcNode, report: Report): void {
	const root = child(assembly, 'AST')
	if (root === undefined) return
	const definitions: SolcNode[] = []
	walk(root, node => {
		if (node.nodeType === 'YulFunctionDefinition') definitions.push(node)
		if (node.nodeType !== 'YulBlock') return true
		const statements = childList(node, 'statements')
		const ending = statements.findIndex(statement => yulStatementTerminator(statement) !== undefined || yulJumps.has(statement.nodeType))
		const next = ending < 0 ? undefined : statements.slice(ending + 1).find(statement => statement.nodeType !== 'YulFunctionDefinition')
		if (next !== undefined) report(next, 'after-terminator', 'assembly statement after a statement that never continues to the next one')
		return true
	})
	for (const definition of definitions) {
		const name = text(definition, 'name')
		let calledElsewhere = false
		walk(root, node => {
			if (node === definition) return false
			if (yulCallName(node) === name) calledElsewhere = true
			return !calledElsewhere
		})
		if (!calledElsewhere) report(definition, 'unused-assembly-function', `assembly function ${name ?? ''} is never called`)
	}
}

function reportUnreachableBranch(analyzer: Analyzer, node: SolcNode | undefined, what: string, condition: SolcNode | undefined): void {
	if (node === undefined || analyzer.report === undefined) return
	const origins = constantOrigins(condition, analyzer.constantValue)
	analyzer.report(node, 'constant-condition', `${what} can never execute because its condition is a constant${origins.length === 0 ? '' : `: ${origins.join('; ')}`}`)
}

function loopCompletions(body: Completions, runsForever: boolean): Set<Completion> {
	const result = without(body, 'normal', 'break', 'continue')
	if (body.has('break') || !runsForever) result.add('normal')
	return result
}

function blockCompletions(statements: readonly SolcNode[], analyzer: Analyzer): Set<Completion> {
	const result = new Set<Completion>()
	for (const [index, statement] of statements.entries()) {
		const completions = statementCompletions(statement, analyzer)
		for (const completion of without(completions, 'normal')) result.add(completion)
		if (completions.has('normal')) continue
		const next = statements[index + 1]
		if (next !== undefined) {
			const skipped = statements.length - index - 1
			analyzer.report?.(next, 'after-terminator', `${skipped} statement${skipped === 1 ? '' : 's'} after a statement that never completes normally (line ${analyzer.lineOf(statement)})`)
		}
		return result
	}
	result.add('normal')
	return result
}

function optionalCompletions(statement: SolcNode | undefined, analyzer: Analyzer): Completions {
	return statement === undefined ? NORMAL : statementCompletions(statement, analyzer)
}

export function statementCompletions(statement: SolcNode, analyzer: Analyzer): Completions {
	switch (statement.nodeType) {
		case 'Block':
		case 'UncheckedBlock':
			return blockCompletions(childList(statement, 'statements'), analyzer)
		case 'Return':
			return RETURN
		case 'RevertStatement':
			return REVERT
		case 'Break':
			return new Set(['break'])
		case 'Continue':
			return new Set(['continue'])
		case 'ExpressionStatement':
			return expressionCompletions(child(statement, 'expression'), analyzer)
		case 'InlineAssembly':
			return assemblyCompletions(statement)
		case 'IfStatement': {
			const condition = constantBoolean(child(statement, 'condition'), analyzer.constantValue)
			const trueBody = child(statement, 'trueBody')
			const falseBody = child(statement, 'falseBody')
			if (condition === true) {
				reportUnreachableBranch(analyzer, falseBody, 'else branch', child(statement, 'condition'))
				return optionalCompletions(trueBody, analyzer)
			}
			if (condition === false) {
				reportUnreachableBranch(analyzer, trueBody, 'if branch', child(statement, 'condition'))
				return optionalCompletions(falseBody, analyzer)
			}
			return union(optionalCompletions(trueBody, analyzer), optionalCompletions(falseBody, analyzer))
		}
		case 'WhileStatement':
		case 'ForStatement': {
			const conditionNode = child(statement, 'condition')
			// A `for` loop without a condition runs until something leaves it.
			const condition = statement.nodeType === 'ForStatement' && conditionNode === undefined ? true : constantBoolean(conditionNode, analyzer.constantValue)
			if (condition === false) {
				reportUnreachableBranch(analyzer, child(statement, 'body'), 'loop body', conditionNode)
				return NORMAL
			}
			return loopCompletions(optionalCompletions(child(statement, 'body'), analyzer), condition === true)
		}
		case 'DoWhileStatement': {
			const body = optionalCompletions(child(statement, 'body'), analyzer)
			const reachesCondition = body.has('normal') || body.has('continue')
			return loopCompletions(body, !reachesCondition || constantBoolean(child(statement, 'condition'), analyzer.constantValue) === true)
		}
		case 'TryStatement':
			return union(...childList(statement, 'clauses').map(clause => optionalCompletions(child(clause, 'block'), analyzer)))
		default:
			return NORMAL
	}
}

/** Reports constant-guarded operands of conditional expressions and short-circuit operators. */
export function reportConstantOperands(node: SolcNode, analyzer: Analyzer): void {
	if (node.nodeType === 'Conditional') {
		const condition = constantBoolean(child(node, 'condition'), analyzer.constantValue)
		if (condition !== undefined) reportUnreachableBranch(analyzer, child(node, condition ? 'falseExpression' : 'trueExpression'), 'conditional branch', child(node, 'condition'))
	} else if (node.nodeType === 'BinaryOperation') {
		const operator = text(node, 'operator')
		const left = constantBoolean(child(node, 'leftExpression'), analyzer.constantValue)
		if ((operator === '&&' && left === false) || (operator === '||' && left === true)) reportUnreachableBranch(analyzer, child(node, 'rightExpression'), `right operand of ${operator}`, child(node, 'leftExpression'))
	}
}
