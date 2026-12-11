import { type AnalyzedSource, builtinName, child, childList, integer, type Report, type SolcNode, text, walk, walkWithParents } from './unreachable-ast.mts'
import { type Analyzer, statementCompletions } from './unreachable-control-flow.mts'
import { type Declaration, signatureSelector } from './unreachable-liveness.mts'

function unwrap(node: SolcNode | undefined): SolcNode | undefined {
	let current = node
	while (current?.nodeType === 'TupleExpression' && current['isInlineArray'] !== true && childList(current, 'components').length === 1) current = childList(current, 'components')[0]
	return current
}

function isEnvironmentMember(node: SolcNode | undefined, object: string, member: string): boolean {
	return node?.nodeType === 'MemberAccess' && text(node, 'memberName') === member && builtinName(child(node, 'expression')) === object
}

/**
 * The expressions a condition requires `msg.sender` to equal when it `holds`: `msg.sender == a`, `a == msg.sender`, and
 * `||` of such checks (or `!=` and `&&` when it fails). Anything else does not restrict the caller.
 */
function allowedSenders(condition: SolcNode | undefined, holds: boolean): SolcNode[] | undefined {
	const node = unwrap(condition)
	if (node === undefined) return undefined
	if (node.nodeType === 'UnaryOperation' && text(node, 'operator') === '!') return allowedSenders(child(node, 'subExpression'), !holds)
	if (node.nodeType !== 'BinaryOperation') return undefined
	const operator = text(node, 'operator')
	const left = unwrap(child(node, 'leftExpression'))
	const right = unwrap(child(node, 'rightExpression'))
	if ((operator === '==' && holds) || (operator === '!=' && !holds)) {
		if (isEnvironmentMember(left, 'msg', 'sender')) return right === undefined ? undefined : [right]
		if (isEnvironmentMember(right, 'msg', 'sender')) return left === undefined ? undefined : [left]
		return undefined
	}
	if ((operator === '||' && holds) || (operator === '&&' && !holds)) {
		const leftSenders = allowedSenders(left, holds)
		const rightSenders = allowedSenders(right, holds)
		return leftSenders === undefined || rightSenders === undefined ? undefined : [...leftSenders, ...rightSenders]
	}
	return undefined
}

/** Caller restrictions among a block's top-level statements: `require`/`assert` and `if (...) revert`. A modifier's stop at `_`. */
function senderGuards(block: SolcNode | undefined, analyzer: Analyzer): SolcNode[][] {
	const guards: SolcNode[][] = []
	for (const statement of block === undefined ? [] : childList(block, 'statements')) {
		if (statement.nodeType === 'PlaceholderStatement') break
		const senders = guardSenders(statement, analyzer)
		if (senders !== undefined) guards.push(senders)
	}
	return guards
}

function guardSenders(statement: SolcNode, analyzer: Analyzer): SolcNode[] | undefined {
	const expression = statement.nodeType === 'ExpressionStatement' ? child(statement, 'expression') : undefined
	const builtin = expression?.nodeType === 'FunctionCall' ? builtinName(child(expression, 'expression')) : undefined
	if (expression !== undefined && (builtin === 'require' || builtin === 'assert')) return allowedSenders(childList(expression, 'arguments')[0], true)
	if (statement.nodeType !== 'IfStatement' || child(statement, 'falseBody') !== undefined) return undefined
	const trueBody = child(statement, 'trueBody')
	const revertsOnly = trueBody !== undefined && [...statementCompletions(trueBody, analyzer)].every(completion => completion === 'revert')
	return revertsOnly ? allowedSenders(child(statement, 'condition'), false) : undefined
}

export type CallerContext = {
	sources: readonly AnalyzedSource[]
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	variables: ReadonlyMap<number, SolcNode>
	isDeployable: (file: string) => boolean
	shouldReport: (file: string) => boolean
	report: Report
	analyzer: Analyzer
	sourceText: (node: SolcNode) => string
}

/**
 * State variables that may hold an externally owned account: anything assigned from `msg.sender` or `tx.origin`, or from
 * a parameter of a function other than a constructor, such as an admin setter. Constructor arguments and call results
 * are assumed to name contracts, as components wired together at deployment do.
 */
function possibleAccountRoles(sources: readonly AnalyzedSource[]): Set<number> {
	const roles = new Set<number>()
	const fromAccount = (value: SolcNode | undefined) => {
		let found = false
		if (value !== undefined)
			walk(value, node => {
				if (isEnvironmentMember(node, 'msg', 'sender') || isEnvironmentMember(node, 'tx', 'origin')) found = true
				return !found
			})
		return found
	}
	const settableParameters = new Set<number>()
	for (const { ast } of sources) {
		walk(ast, node => {
			if (node.nodeType === 'FunctionDefinition' && text(node, 'kind') !== 'constructor') for (const parameter of childList(child(node, 'parameters') ?? node, 'parameters')) settableParameters.add(integer(parameter, 'id') ?? -1)
			return true
		})
	}
	const fromParameter = (value: SolcNode | undefined) => {
		let found = false
		if (value !== undefined)
			walk(value, node => {
				if (node.nodeType === 'Identifier' && settableParameters.has(integer(node, 'referencedDeclaration') ?? -1)) found = true
				return !found
			})
		return found
	}
	for (const { ast } of sources) {
		walk(ast, node => {
			if (node.nodeType === 'VariableDeclaration' && node['stateVariable'] === true && fromAccount(child(node, 'value'))) {
				const id = integer(node, 'id')
				if (id !== undefined) roles.add(id)
			}
			if (node.nodeType === 'Assignment' && (fromAccount(child(node, 'rightHandSide')) || fromParameter(child(node, 'rightHandSide')))) {
				walk(child(node, 'leftHandSide') ?? node, target => {
					const id = target.nodeType === 'Identifier' ? integer(target, 'referencedDeclaration') : undefined
					if (id !== undefined) roles.add(id)
					return true
				})
			}
			return true
		})
	}
	return roles
}

/** Whether a caller expression names a fixed contract role: state, constants, `this`, and calls, but no parameter, local, or account role. */
function isFixedRole(expression: SolcNode, variables: ReadonlyMap<number, SolcNode>, accountRoles: ReadonlySet<number>): boolean {
	let fixed = true
	walk(expression, node => {
		if (isEnvironmentMember(node, 'msg', 'sender') || isEnvironmentMember(node, 'tx', 'origin')) fixed = false
		const id = node.nodeType === 'Identifier' ? integer(node, 'referencedDeclaration') : undefined
		const variable = id === undefined ? undefined : variables.get(id)
		if (id !== undefined && (accountRoles.has(id) || (variable !== undefined && variable['stateVariable'] !== true && variable['constant'] !== true))) fixed = false
		return fixed
	})
	return fixed
}

/** Selectors live Solidity code refers to: through a function declaration it names, or a canonical signature string it hashes. */
export function referencedSelectors({ declarations, live, isDeployable }: CallerContext): Set<string> {
	const selectors = new Set<string>()
	for (const declaration of declarations.values()) {
		if (!live.has(declaration.id) || declaration.kind === 'contract' || !isDeployable(declaration.file)) continue
		walk(declaration.node, node => {
			const referenced = integer(node, 'referencedDeclaration')
			const target = referenced === undefined ? undefined : declarations.get(referenced)
			const selector = target === undefined ? undefined : text(target.node, 'functionSelector')
			if (selector !== undefined) selectors.add(selector)
			const signature = node.nodeType === 'Literal' && text(node, 'kind') === 'string' ? signatureSelector(text(node, 'value') ?? '') : undefined
			if (signature !== undefined) selectors.add(signature.slice(0, 8))
			return true
		})
	}
	return selectors
}

/**
 * Reports external functions that accept calls only from fixed contract roles (`require(msg.sender == pool)`, directly or
 * through a modifier) while no live Solidity code calls them, so the only allowed caller never does. Roles that may hold
 * an account (see `possibleAccountRoles`) are skipped, since an account can call from outside.
 */
export function reportUncalledRestrictedFunctions(context: CallerContext): void {
	const { declarations, live, variables, shouldReport, report, analyzer, sourceText } = context
	const accountRoles = possibleAccountRoles(context.sources)
	const selectors = referencedSelectors(context)
	for (const declaration of declarations.values()) {
		const { node } = declaration
		const container = declaration.container === undefined ? undefined : declarations.get(declaration.container)
		const visibility = text(node, 'visibility')
		const selector = text(node, 'functionSelector')
		if (declaration.kind !== 'function' || container === undefined || !live.has(container.id) || !shouldReport(declaration.file) || selector === undefined || selectors.has(selector)) continue
		if (text(container.node, 'contractKind') !== 'contract' || text(node, 'kind') !== 'function' || (visibility !== 'external' && visibility !== 'public')) continue
		const guards = senderGuards(child(node, 'body'), analyzer)
		for (const invocation of childList(node, 'modifiers')) {
			const modifier = declarations.get(integer(child(invocation, 'modifierName') ?? invocation, 'referencedDeclaration') ?? -1)
			if (modifier?.kind === 'modifier') guards.push(...senderGuards(child(modifier.node, 'body'), analyzer))
		}
		const restriction = guards.find(senders => senders.every(sender => isFixedRole(sender, variables, accountRoles)))
		if (restriction === undefined) continue
		report(node, 'uncalled-restricted-function', `function ${declaration.name} only accepts calls from ${restriction.map(sourceText).join(' or ')}, but no live Solidity code calls it`)
	}
}

/** Which return values a call's context uses: none as a statement, the named slots of a destructuring, and all otherwise. */
function usedReturns(call: SolcNode, parent: SolcNode | undefined, count: number): number[] {
	const all = Array.from({ length: count }, (_, index) => index)
	if (parent?.nodeType === 'ExpressionStatement') return []
	const slots = (list: unknown) => (Array.isArray(list) ? list.flatMap((entry, index) => (entry === null ? [] : [index])) : all)
	if (parent?.nodeType === 'VariableDeclarationStatement' && child(parent, 'initialValue') === call) return slots(parent['declarations'])
	if (parent?.nodeType === 'Assignment' && child(parent, 'rightHandSide') === call) {
		const target = child(parent, 'leftHandSide')
		return target?.nodeType === 'TupleExpression' ? slots(target['components']) : all
	}
	return all
}

/** Selectors of canonical signature strings Solidity hashes, as low-level calls by signature do. */
function signatureSelectors(sources: readonly AnalyzedSource[]): Set<string> {
	const selectors = new Set<string>()
	for (const { ast } of sources) {
		walk(ast, node => {
			const signature = node.nodeType === 'Literal' && text(node, 'kind') === 'string' ? signatureSelector(text(node, 'value') ?? '') : undefined
			if (signature !== undefined) selectors.add(signature.slice(0, 8))
			return true
		})
	}
	return selectors
}

/**
 * Reports functions whose callers all ignore a return value. Internal functions are checked when they are called
 * directly and never passed as values, overridden, or virtual, so every caller is known. With `isNamedAnywhere`, external
 * and public functions are checked too when no TypeScript names them and Solidity only ever calls them, through any
 * declaration with the same selector, never taking a selector or hashing their signature, so every caller is again known.
 */
export function reportIgnoredReturnValues({ sources, declarations, live, shouldReport, report }: CallerContext, isNamedAnywhere?: (name: string) => boolean): void {
	const references = new Map<number, number>()
	const used = new Map<number, Set<number>>()
	const calls = new Map<number, number>()
	for (const { ast } of sources) {
		walkWithParents(ast, (node, parent) => {
			if (node.nodeType === 'ImportDirective') return
			const referenced = node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess' ? integer(node, 'referencedDeclaration') : undefined
			if (referenced !== undefined) references.set(referenced, (references.get(referenced) ?? 0) + 1)
			const target = node.nodeType === 'FunctionCall' && text(node, 'kind') === 'functionCall' ? integer(child(node, 'expression') ?? node, 'referencedDeclaration') : undefined
			const declaration = target === undefined ? undefined : declarations.get(target)
			if (target === undefined || declaration?.kind !== 'function') return
			const count = childList(child(declaration.node, 'returnParameters') ?? declaration.node, 'parameters').length
			const slots = used.get(target) ?? new Set<number>()
			for (const index of usedReturns(node, parent, count)) slots.add(index)
			used.set(target, slots)
			calls.set(target, (calls.get(target) ?? 0) + 1)
		})
	}
	const hashed = isNamedAnywhere === undefined ? new Set<string>() : signatureSelectors(sources)
	// A call through any interface declaring the same signature reaches an external function, inherited or not.
	const bySelector = new Map<string, number[]>()
	for (const candidate of declarations.values()) {
		const candidateSelector = candidate.kind === 'function' ? text(candidate.node, 'functionSelector') : undefined
		if (candidateSelector !== undefined) bySelector.set(candidateSelector, [...(bySelector.get(candidateSelector) ?? []), candidate.id])
	}
	const sum = (family: readonly number[], counts: ReadonlyMap<number, number>) => family.reduce((total, member) => total + (counts.get(member) ?? 0), 0)
	for (const declaration of declarations.values()) {
		const { node, id, name } = declaration
		const visibility = text(node, 'visibility')
		const returns = childList(child(node, 'returnParameters') ?? node, 'parameters')
		if (declaration.kind !== 'function' || !live.has(id) || !shouldReport(declaration.file) || returns.length === 0 || child(node, 'body') === undefined || text(node, 'kind') !== 'function') continue
		const internal = visibility === 'internal' || visibility === 'private'
		const selector = text(node, 'functionSelector')
		if (internal ? node['virtual'] === true || integerCount(node, 'baseFunctions') > 0 : isNamedAnywhere === undefined || isNamedAnywhere(name) || (selector !== undefined && hashed.has(selector))) continue
		const family = internal || selector === undefined ? [id] : (bySelector.get(selector) ?? [id])
		const callCount = sum(family, calls)
		if (callCount === 0 || sum(family, references) !== callCount) continue
		const slots = new Set(family.flatMap(member => [...(used.get(member) ?? [])]))
		const offChain = internal ? '' : ', and no TypeScript names it'
		if (slots.size === 0) {
			report(node, 'ignored-return-value', `every caller of ${name} ignores its return value${returns.length === 1 ? '' : 's'} (${callCount} call${callCount === 1 ? '' : 's'})${offChain}`)
			continue
		}
		for (const [index, parameter] of returns.entries()) {
			if (slots.has(index)) continue
			const label = text(parameter, 'name') ?? ''
			report(parameter, 'ignored-return-value', `no caller of ${name} uses return value ${index + 1}${label === '' ? '' : ` (${label})`}${offChain}`)
		}
	}
}

function integerCount(node: SolcNode, key: string): number {
	const value = node[key]
	return Array.isArray(value) ? value.length : 0
}
