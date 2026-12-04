import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { type AnalyzedSource, child, childList, integer, type Report, type SolcNode, text, typeDescription, walk, walkWithParents } from './unreachable-ast.mts'
import { type ConstantLookup, constantBoolean, constantInteger, defaultValueNode } from './unreachable-control-flow.mts'
import type { Declaration } from './unreachable-liveness.mts'

/** How code writes a value: the zero default, another integer or enum constant, or something else. */
type Written = { kind: 'default' } | { kind: 'constant'; value: bigint } | { kind: 'varies' }

const DEFAULT: Written = { kind: 'default' }
const VARIES: Written = { kind: 'varies' }

/** Enum values by declaration id, as the integer each one is stored as. */
type EnumValues = ReadonlyMap<number, bigint>

/** An integer constant, or an enum value named directly or converted from a constant. */
export function integerOrEnum(expression: SolcNode | undefined, constantValue: ConstantLookup, enumValues: EnumValues): bigint | undefined {
	if (expression === undefined) return undefined
	const referenced = expression.nodeType === 'MemberAccess' || expression.nodeType === 'Identifier' ? integer(expression, 'referencedDeclaration') : undefined
	const enumValue = referenced === undefined ? undefined : enumValues.get(referenced)
	if (enumValue !== undefined) return enumValue
	if (expression.nodeType === 'TupleExpression' && expression['isInlineArray'] !== true && childList(expression, 'components').length === 1) return integerOrEnum(childList(expression, 'components')[0], constantValue, enumValues)
	if (expression.nodeType === 'FunctionCall' && text(expression, 'kind') === 'typeConversion' && (typeDescription(expression, 'typeString') ?? '').startsWith('enum ')) return integerOrEnum(childList(expression, 'arguments')[0], constantValue, enumValues)
	return constantInteger(expression, constantValue)
}

function writtenValue(expression: SolcNode | undefined, constantValue: ConstantLookup, enumValues: EnumValues = new Map()): Written {
	if (expression === undefined) return VARIES
	if (constantBoolean(expression, constantValue) === false) return DEFAULT
	const value = integerOrEnum(expression, constantValue, enumValues)
	if (value === undefined) return VARIES
	return value === 0n ? DEFAULT : { kind: 'constant', value }
}

function assemblyReferences(node: SolcNode): number[] {
	const external = node.nodeType === 'InlineAssembly' ? node['externalReferences'] : undefined
	if (!Array.isArray(external)) return []
	return external.flatMap(reference => (isPlainRecord(reference) && typeof reference['declaration'] === 'number' ? [reference['declaration']] : []))
}

function isAssignmentTarget(node: SolcNode, parents: ReadonlyMap<SolcNode, SolcNode>): SolcNode | undefined {
	let current = node
	for (let parent = parents.get(current); parent?.nodeType === 'TupleExpression'; parent = parents.get(current)) current = parent
	const parent = parents.get(current)
	return parent?.nodeType === 'Assignment' && child(parent, 'leftHandSide') === current ? parent : undefined
}

/**
 * What a reference to a variable does with it. The access path is followed up through indexes, struct fields, and
 * non-function members (`m[k].f`), then its use decides: a plain assignment or `delete` writes the value it assigns, an
 * increment, compound assignment, tuple assignment, `push`, or a storage reference that escapes (bound to a local,
 * passed, or returned) may write anything, and anything else only reads.
 */
function accessOf(reference: SolcNode, parents: ReadonlyMap<SolcNode, SolcNode>, constantValue: ConstantLookup, enumValues: EnumValues): Written | 'read' {
	let top = reference
	for (let parent = parents.get(top); parent !== undefined; parent = parents.get(top)) {
		const climbs = (parent.nodeType === 'IndexAccess' && child(parent, 'baseExpression') === top) || (parent.nodeType === 'MemberAccess' && !(typeDescription(parent, 'typeIdentifier') ?? '').startsWith('t_function'))
		if (!climbs) break
		top = parent
	}
	const parent = parents.get(top)
	const assignment = isAssignmentTarget(top, parents)
	if (assignment !== undefined) {
		const target = child(assignment, 'leftHandSide')
		return text(assignment, 'operator') === '=' && target === top ? writtenValue(child(assignment, 'rightHandSide'), constantValue, enumValues) : VARIES
	}
	if (parent?.nodeType === 'UnaryOperation') {
		const operator = text(parent, 'operator')
		if (operator === 'delete') return DEFAULT
		if (operator === '++' || operator === '--') return VARIES
	}
	// `push` and `pop` change the array they are called on; a call on a contract or address only reads it.
	if (parent?.nodeType === 'MemberAccess' && ['push', 'pop'].includes(text(parent, 'memberName') ?? '')) return VARIES
	if ((typeDescription(top, 'typeIdentifier') ?? '').includes('_storage')) return VARIES
	return 'read'
}

export type StateAnalysis = {
	/** State variables and struct fields whose every write stores the default, with a stand-in default value. */
	defaults: Map<number, SolcNode>
	/** Value-typed locals with an initializer that nothing reassigns, so the initializer is their value. */
	locals: Map<number, SolcNode>
	/** Per state variable and struct field: whether each write stores the default, and whether anything reads it. */
	writes: Map<number, Written[]>
	reads: Set<number>
	/** State variables and value-typed struct fields whose writes are recorded. */
	tracked: Set<number>
	/** Plain state variables with an initializer, which never hold the default once construction starts. */
	initialized: Set<number>
	enumValues: Map<number, bigint>
	/** Each enum's value names by enum id, in order. */
	enumNames: Map<number, string[]>
	/**
	 * Where each state variable is written: the function or modifier around each write, `initializer` for its declared
	 * value, or `assembly` for a reference from inline assembly, which may write it anywhere.
	 */
	writeSites: Map<number, WriteSite[]>
}

export type WriteSite = SolcNode | 'initializer' | 'assembly'

function enclosingFunction(node: SolcNode, parents: ReadonlyMap<SolcNode, SolcNode>): SolcNode | undefined {
	for (let current = parents.get(node); current !== undefined; current = parents.get(current)) {
		if (current.nodeType === 'FunctionDefinition' || current.nodeType === 'ModifierDefinition') return current
	}
	return undefined
}

function isValueType(declaration: SolcNode): boolean {
	const typeIdentifier = typeDescription(declaration, 'typeIdentifier') ?? ''
	return !/_(?:memory|storage|calldata)/.test(typeIdentifier) && !typeIdentifier.startsWith('t_function') && !typeIdentifier.startsWith('t_mapping')
}

/**
 * Finds state variables and struct fields that never hold anything but their default, and locals that keep their
 * initializer. `constantValue` folds the values writes store; it may see a partial result.
 */
export function analyzeState(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>, variables: ReadonlyMap<number, SolcNode>, opaqueStructs: ReadonlySet<number>, constantValue: ConstantLookup): StateAnalysis {
	const tracked = new Set<number>()
	for (const declaration of declarations.values()) if (declaration.kind === 'variable' && declaration.container !== undefined && declaration.node['constant'] !== true) tracked.add(declaration.id)
	const fieldStruct = new Map<number, number>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'struct' || opaqueStructs.has(declaration.id)) continue
		for (const member of childList(declaration.node, 'members')) {
			const id = integer(member, 'id')
			if (id !== undefined && isValueType(member)) {
				tracked.add(id)
				fieldStruct.set(id, declaration.id)
			}
		}
	}
	const membersOf = new Map<number, number[]>()
	for (const [field, struct] of fieldStruct) membersOf.set(struct, [...(membersOf.get(struct) ?? []), field])
	const enumValues = new Map<number, bigint>()
	const enumNames = new Map<number, string[]>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'enum') continue
		const members = childList(declaration.node, 'members')
		enumNames.set(
			declaration.id,
			members.map(member => `${declaration.name}.${text(member, 'name') ?? ''}`),
		)
		for (const [index, member] of members.entries()) {
			const id = integer(member, 'id')
			if (id !== undefined) enumValues.set(id, BigInt(index))
		}
	}
	const writes = new Map<number, Written[]>()
	const reads = new Set<number>()
	const initialized = new Set<number>()
	const writeSites = new Map<number, WriteSite[]>()
	const record = (id: number, written: Written, site?: WriteSite) => {
		writes.set(id, [...(writes.get(id) ?? []), written])
		if (site !== undefined) writeSites.set(id, [...(writeSites.get(id) ?? []), site])
	}
	for (const id of tracked) {
		const node = variables.get(id)
		const value = node === undefined ? undefined : child(node, 'value')
		if (value === undefined || node === undefined) continue
		record(id, writtenValue(value, constantValue, enumValues), 'initializer')
		if (isValueType(node)) initialized.add(id)
	}
	const localWrites = new Set<number>()
	for (const { ast } of sources) {
		const parents = new Map<SolcNode, SolcNode>()
		walkWithParents(ast, (node, parent) => {
			if (parent !== undefined) parents.set(node, parent)
		})
		walk(ast, node => {
			if (node.nodeType === 'ImportDirective') return false
			for (const id of assemblyReferences(node)) {
				if (tracked.has(id)) record(id, VARIES, 'assembly')
				localWrites.add(id)
			}
			const referenced = node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess' ? integer(node, 'referencedDeclaration') : undefined
			if (referenced !== undefined) {
				const access = accessOf(node, parents, constantValue, enumValues)
				if (access !== 'read') localWrites.add(referenced)
				if (tracked.has(referenced)) {
					if (access === 'read') reads.add(referenced)
					else record(referenced, access, enclosingFunction(node, parents) ?? 'initializer')
				}
			}
			// `delete s` on a whole struct resets every field; a struct constructor sets each field from an argument.
			if (node.nodeType === 'UnaryOperation' && text(node, 'operator') === 'delete') {
				const struct = /^t_struct\$_.*?_\$(\d+)/.exec(typeDescription(child(node, 'subExpression') ?? node, 'typeIdentifier') ?? '')?.[1]
				for (const field of membersOf.get(Number(struct)) ?? []) record(field, DEFAULT)
			}
			if (node.nodeType === 'FunctionCall' && text(node, 'kind') === 'structConstructorCall') {
				const struct = integer(child(node, 'expression') ?? node, 'referencedDeclaration')
				const declaration = struct === undefined ? undefined : declarations.get(struct)
				const members = declaration === undefined ? [] : childList(declaration.node, 'members')
				const names = Array.isArray(node['names']) ? node['names'] : []
				for (const [index, argument] of childList(node, 'arguments').entries()) {
					const name = names[index]
					const member = typeof name === 'string' ? members.find(candidate => text(candidate, 'name') === name) : members[index]
					const field = member === undefined ? undefined : integer(member, 'id')
					if (field !== undefined && fieldStruct.has(field)) record(field, writtenValue(argument, constantValue, enumValues))
				}
			}
			return true
		})
	}
	const defaults = new Map<number, SolcNode>()
	for (const id of tracked) {
		const node = variables.get(id)
		if ((writes.get(id) ?? []).every(written => written.kind === 'default')) defaults.set(id, defaultValueNode(node === undefined ? undefined : typeDescription(node, 'typeString')))
	}
	const locals = new Map<number, SolcNode>()
	for (const { ast } of sources) {
		walk(ast, node => {
			if (node.nodeType !== 'VariableDeclarationStatement') return true
			const declared = childList(node, 'declarations')
			const only = declared.length === 1 && Array.isArray(node['declarations']) && node['declarations'].length === 1 ? declared[0] : undefined
			const id = only === undefined ? undefined : integer(only, 'id')
			const initialValue = child(node, 'initialValue')
			if (only !== undefined && id !== undefined && initialValue !== undefined && isValueType(only) && !localWrites.has(id)) locals.set(id, initialValue)
			return true
		})
	}
	return { defaults, locals, writes, reads, tracked, initialized, enumValues, enumNames, writeSites }
}

export type StateContext = {
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	shouldReport: (file: string) => boolean
	report: Report
}

/**
 * Reports state variables and struct fields nothing assigns a value to (only, at most, their default), so every read
 * sees the default. Variables never read are left to the unused and write-only checks.
 */
export function reportConstantState({ declarations, live, shouldReport, report }: StateContext, analysis: StateAnalysis): void {
	for (const declaration of declarations.values()) {
		if (!live.has(declaration.id) || !shouldReport(declaration.file)) continue
		if (declaration.kind === 'variable' && declaration.container !== undefined && live.has(declaration.container) && declaration.node['constant'] !== true) {
			const observed = analysis.reads.has(declaration.id) || text(declaration.node, 'visibility') === 'public'
			if (observed && analysis.defaults.has(declaration.id)) report(declaration.node, 'never-assigned-variable', `state variable ${declaration.name} is never assigned a value, so every read returns its default`)
		}
		if (declaration.kind !== 'struct') continue
		for (const member of childList(declaration.node, 'members')) {
			const id = integer(member, 'id')
			const written = id === undefined ? undefined : analysis.writes.get(id)
			if (id === undefined || written === undefined || written.length === 0 || !analysis.reads.has(id)) continue
			// A field set to one nonzero constant still holds two values, its default and that constant, like a one-way flag.
			if (analysis.defaults.has(id)) report(member, 'constant-struct-field', `field ${declaration.name}.${text(member, 'name') ?? ''} is never assigned anything but its default, so every read returns the default`)
		}
	}
}

const comparisonOperators = new Set(['<', '<=', '>', '>=', '==', '!='])

function compare(operator: string, left: bigint, right: bigint): boolean {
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
		default:
			return left !== right
	}
}

/**
 * The tracked state variable or struct field a comparison operand reads as a whole integer or enum: the variable, a
 * mapping or array element of it (`m[k]`), or a field (`s.f`, `m[k].f`). Anything else, such as `a.length`, is not one.
 */
export function stateOperand(operand: SolcNode, analysis: StateAnalysis): number | undefined {
	const type = typeDescription(operand, 'typeString') ?? ''
	if (!/^u?int\d*$/.test(type) && !type.startsWith('enum ')) return undefined
	let current = operand
	while (current.nodeType === 'IndexAccess') {
		const base = child(current, 'baseExpression')
		if (base === undefined) return undefined
		current = base
	}
	const id = current.nodeType === 'Identifier' || current.nodeType === 'MemberAccess' ? integer(current, 'referencedDeclaration') : undefined
	return id !== undefined && analysis.tracked.has(id) ? id : undefined
}

/** Every value a tracked variable or field can hold, when each write stores a constant; the default unless initialized. */
export function possibleValues(id: number, analysis: StateAnalysis): bigint[] | undefined {
	const values = new Set<bigint>(analysis.initialized.has(id) ? [] : [0n])
	for (const written of analysis.writes.get(id) ?? []) {
		if (written.kind === 'varies') return undefined
		values.add(written.kind === 'constant' ? written.value : 0n)
	}
	return [...values].sort((left, right) => (left < right ? -1 : 1))
}

function renderValues(values: readonly bigint[], operand: SolcNode, analysis: StateAnalysis): string {
	const enumId = /^t_enum\$_.*?_\$(\d+)/.exec(typeDescription(operand, 'typeIdentifier') ?? '')?.[1]
	const names = enumId === undefined ? undefined : analysis.enumNames.get(Number(enumId))
	return values.map(value => names?.[Number(value)] ?? value.toString()).join(', ')
}

export type StateValueContext = { sources: readonly AnalyzedSource[]; variables: ReadonlyMap<number, SolcNode>; shouldReport: (file: string) => boolean; report: Report; constantValue: ConstantLookup }

/**
 * Reports comparisons of state with a constant that every value the state can hold decides: a variable or field only
 * ever assigned constants holds only those and its default, so `status == Status.Closed` is always false when nothing
 * assigns `Status.Closed`. `reachable` narrows a variable to the values its guarded writes can actually reach. Variables
 * only ever holding their default are left to the never-assigned check.
 */
export function reportStateValueConditions({ sources, variables, shouldReport, report, constantValue }: StateValueContext, analysis: StateAnalysis, reachable: ReadonlyMap<number, readonly bigint[]> = new Map()): void {
	for (const { file, ast } of sources) {
		if (!shouldReport(file)) continue
		walk(ast, node => {
			const operator = node.nodeType === 'BinaryOperation' ? text(node, 'operator') : undefined
			const left = child(node, 'leftExpression')
			const right = child(node, 'rightExpression')
			if (operator === undefined || !comparisonOperators.has(operator) || left === undefined || right === undefined) return true
			const sides: { operand: SolcNode; other: SolcNode; flipped: boolean }[] = [
				{ operand: left, other: right, flipped: false },
				{ operand: right, other: left, flipped: true },
			]
			for (const { operand, other, flipped } of sides) {
				const id = stateOperand(operand, analysis)
				const constant = id === undefined ? undefined : integerOrEnum(other, constantValue, analysis.enumValues)
				const values = id === undefined ? undefined : (reachable.get(id) ?? possibleValues(id, analysis))
				if (id === undefined || constant === undefined || values === undefined || values.every(value => value === 0n)) continue
				const outcomes = new Set(values.map(value => (flipped ? compare(operator, constant, value) : compare(operator, value, constant))))
				const [outcome] = outcomes
				const name = text(variables.get(id) ?? operand, 'name') ?? ''
				if (outcomes.size === 1) report(node, 'state-value-condition', `comparison is always ${String(outcome)}: ${name} can only hold ${renderValues(values, operand, analysis)}`)
			}
			return true
		})
	}
}
