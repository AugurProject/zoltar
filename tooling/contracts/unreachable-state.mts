import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { type AnalyzedSource, child, childList, integer, type Report, type SolcNode, text, typeDescription, walk, walkWithParents } from './unreachable-ast.mts'
import { type ConstantLookup, constantBoolean, constantInteger, defaultValueNode } from './unreachable-control-flow.mts'
import type { Declaration } from './unreachable-liveness.mts'

/** How code writes a value: the zero default, or something else. */
type Written = { kind: 'default' } | { kind: 'varies' }

const DEFAULT: Written = { kind: 'default' }
const VARIES: Written = { kind: 'varies' }

function writtenValue(expression: SolcNode | undefined, constantValue: ConstantLookup): Written {
	if (expression === undefined) return VARIES
	return constantBoolean(expression, constantValue) === false || constantInteger(expression, constantValue) === 0n ? DEFAULT : VARIES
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
function accessOf(reference: SolcNode, parents: ReadonlyMap<SolcNode, SolcNode>, constantValue: ConstantLookup): Written | 'read' {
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
		return text(assignment, 'operator') === '=' && target === top ? writtenValue(child(assignment, 'rightHandSide'), constantValue) : VARIES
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
	const writes = new Map<number, Written[]>()
	const reads = new Set<number>()
	const record = (id: number, written: Written) => writes.set(id, [...(writes.get(id) ?? []), written])
	for (const id of tracked) {
		const node = variables.get(id)
		const value = node === undefined ? undefined : child(node, 'value')
		if (value !== undefined) record(id, writtenValue(value, constantValue))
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
				if (tracked.has(id)) record(id, VARIES)
				localWrites.add(id)
			}
			const referenced = node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess' ? integer(node, 'referencedDeclaration') : undefined
			if (referenced !== undefined) {
				const access = accessOf(node, parents, constantValue)
				if (access !== 'read') localWrites.add(referenced)
				if (tracked.has(referenced)) {
					if (access === 'read') reads.add(referenced)
					else record(referenced, access)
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
					if (field !== undefined && fieldStruct.has(field)) record(field, writtenValue(argument, constantValue))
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
	return { defaults, locals, writes, reads }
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
