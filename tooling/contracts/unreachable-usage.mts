import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { type AnalyzedSource, builtinName, child, childList, integer, isSeparateFrameCall, isSolcNode, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import type { Declaration } from './unreachable-liveness.mts'

export type UsageContext = {
	sources: readonly AnalyzedSource[]
	declarations: ReadonlyMap<number, Declaration>
	live: ReadonlySet<number>
	/** Every variable declaration by id. */
	variables: ReadonlyMap<number, SolcNode>
	shouldReport: (file: string) => boolean
	report: Report
}

function markLvalue(node: SolcNode | undefined, positions: Set<SolcNode>): void {
	if (node === undefined) return
	positions.add(node)
	if (node.nodeType === 'IndexAccess' || node.nodeType === 'IndexRangeAccess') markLvalue(child(node, 'baseExpression'), positions)
	else if (node.nodeType === 'MemberAccess') markLvalue(child(node, 'expression'), positions)
	else if (node.nodeType === 'TupleExpression') for (const component of childList(node, 'components')) markLvalue(component, positions)
}

/**
 * Nodes on the target path of a plain assignment or `delete`, such as `m`, `m[k]`, and `m[k].f` in `m[k].f = v`.
 * Index expressions stay reads, and compound assignments and increments read their target too.
 */
function writePositions(ast: SolcNode): Set<SolcNode> {
	const positions = new Set<SolcNode>()
	walk(ast, node => {
		if (node.nodeType === 'Assignment' && text(node, 'operator') === '=') markLvalue(child(node, 'leftHandSide'), positions)
		if (node.nodeType === 'UnaryOperation' && text(node, 'operator') === 'delete') markLvalue(child(node, 'subExpression'), positions)
		return true
	})
	return positions
}

function assemblyReferences(node: SolcNode): number[] {
	const external = node.nodeType === 'InlineAssembly' ? node['externalReferences'] : undefined
	if (!Array.isArray(external)) return []
	return external.flatMap(reference => (isPlainRecord(reference) && typeof reference['declaration'] === 'number' ? [reference['declaration']] : []))
}

/** Declaration ids each file reads and writes; assembly references count as reads. Imports are not uses. */
function collectAccesses(sources: readonly AnalyzedSource[]): { reads: Set<number>; writes: Set<number> } {
	const reads = new Set<number>()
	const writes = new Set<number>()
	for (const { ast } of sources) {
		const writeOnly = writePositions(ast)
		walk(ast, node => {
			if (node.nodeType === 'ImportDirective') return false
			const referenced = node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess' ? integer(node, 'referencedDeclaration') : undefined
			if (referenced !== undefined) (writeOnly.has(node) ? writes : reads).add(referenced)
			for (const declaration of assemblyReferences(node)) reads.add(declaration)
			return true
		})
	}
	return { reads, writes }
}

const userTypePattern = /t_(?:struct|enum)\$_.*?_\$(\d+)/g

function addUserTypes(target: Set<number>, node: SolcNode | undefined): void {
	const typeIdentifier = node === undefined ? undefined : typeDescription(node, 'typeIdentifier')
	for (const match of typeIdentifier?.matchAll(userTypePattern) ?? []) target.add(Number.parseInt(match[1] ?? '', 10))
}

function addParameterTypes(target: Set<number>, list: SolcNode | undefined): void {
	for (const parameter of list === undefined ? [] : childList(list, 'parameters')) addUserTypes(target, parameter)
}

/**
 * Structs and enums whose values cross the ABI or come from outside named source: external signatures, public getters,
 * events, errors, `abi.*` calls, external call results, integer conversions, `type(E).min/max`, and assembly access. Every field of such a
 * struct is observable, and such an enum can hold values its source never names.
 */
export function collectOpaqueTypes({ sources, declarations, variables }: Pick<UsageContext, 'sources' | 'declarations' | 'variables'>): Set<number> {
	const opaque = new Set<number>()
	for (const { ast } of sources) {
		walk(ast, node => {
			// Assembly addresses a value's memory or storage directly, so it may read any field.
			for (const declaration of assemblyReferences(node)) addUserTypes(opaque, variables.get(declaration))
			const visibility = text(node, 'visibility')
			if (node.nodeType === 'FunctionDefinition' && (visibility === 'public' || visibility === 'external')) {
				addParameterTypes(opaque, child(node, 'parameters'))
				addParameterTypes(opaque, child(node, 'returnParameters'))
			}
			if (node.nodeType === 'VariableDeclaration' && node['stateVariable'] === true && visibility === 'public') addUserTypes(opaque, node)
			if (node.nodeType === 'EventDefinition' || node.nodeType === 'ErrorDefinition') addParameterTypes(opaque, child(node, 'parameters'))
			if (node.nodeType === 'MemberAccess' && ['min', 'max'].includes(text(node, 'memberName') ?? '')) addUserTypes(opaque, node)
			if (node.nodeType !== 'FunctionCall') return true
			const callee = child(node, 'expression')
			const receiver = callee?.nodeType === 'MemberAccess' ? child(callee, 'expression') : undefined
			if (builtinName(receiver) === 'abi') for (const argument of childList(node, 'arguments')) addUserTypes(opaque, argument)
			if (builtinName(receiver) === 'abi' || text(node, 'kind') === 'typeConversion' || (callee !== undefined && isSeparateFrameCall(callee))) addUserTypes(opaque, node)
			return true
		})
	}
	for (let size = -1; size !== opaque.size; ) {
		size = opaque.size
		for (const id of [...opaque]) {
			const declaration = declarations.get(id)
			if (declaration?.kind === 'struct') for (const member of childList(declaration.node, 'members')) addUserTypes(opaque, member)
		}
	}
	return opaque
}

type UnitUses = { ids: Set<number>; names: Set<string> }

/** Declarations and qualifier names a file uses itself. solc resolves only the last segment of a type path such as `Library.Struct`, so qualifiers are kept by name. */
function directUses(ast: SolcNode): UnitUses {
	const uses: UnitUses = { ids: new Set(), names: new Set() }
	walk(ast, node => {
		if (node.nodeType === 'ImportDirective') return false
		const referenced = integer(node, 'referencedDeclaration')
		if (referenced !== undefined) uses.ids.add(referenced)
		for (const declaration of assemblyReferences(node)) uses.ids.add(declaration)
		const path = node.nodeType === 'IdentifierPath' ? text(node, 'name') : undefined
		if (path?.includes('.')) uses.names.add(path.split('.')[0] ?? '')
		return true
	})
	return uses
}

/**
 * What each unit must keep in scope: its own uses plus, transitively, the uses of every file that imports it whole (bare or
 * with a unit alias), since such an importer sees every symbol the unit imports.
 */
function scopeUses(sources: readonly AnalyzedSource[]): Map<number, UnitUses> {
	const uses = new Map<number, UnitUses>()
	const wholeImporters = new Map<number, number[]>()
	for (const { ast } of sources) {
		const id = integer(ast, 'id')
		if (id === undefined) continue
		uses.set(id, directUses(ast))
		for (const directive of childList(ast, 'nodes')) {
			const target = directive.nodeType === 'ImportDirective' ? integer(directive, 'sourceUnit') : undefined
			const aliases = directive['symbolAliases']
			if (target !== undefined && !(Array.isArray(aliases) && aliases.length > 0)) wholeImporters.set(target, [...(wholeImporters.get(target) ?? []), id])
		}
	}
	for (let changed = true; changed; ) {
		changed = false
		for (const [unit, importers] of wholeImporters) {
			const target = uses.get(unit)
			if (target === undefined) continue
			const before = target.ids.size + target.names.size
			for (const importer of importers) {
				const inherited = uses.get(importer)
				for (const id of inherited?.ids ?? []) target.ids.add(id)
				for (const name of inherited?.names ?? []) target.names.add(name)
			}
			if (target.ids.size + target.names.size !== before) changed = true
		}
	}
	return uses
}

function reportUnusedImports(context: UsageContext): void {
	const units = new Map<number, SolcNode>()
	for (const { ast } of context.sources) {
		const id = integer(ast, 'id')
		if (id !== undefined) units.set(id, ast)
	}
	const scope = scopeUses(context.sources)
	for (const { file, ast } of context.sources) {
		const unitId = integer(ast, 'id')
		const uses = unitId === undefined ? undefined : scope.get(unitId)
		if (!context.shouldReport(file) || uses === undefined) continue
		const used = uses.ids
		const qualifiers = uses.names
		for (const directive of childList(ast, 'nodes')) {
			if (directive.nodeType !== 'ImportDirective') continue
			const unitAlias = text(directive, 'unitAlias') ?? ''
			const aliases = Array.isArray(directive['symbolAliases']) ? directive['symbolAliases'] : []
			if (unitAlias !== '') {
				const id = integer(directive, 'id')
				if (id !== undefined && !used.has(id) && !qualifiers.has(unitAlias)) context.report(directive, 'unused-import', `import alias ${unitAlias} is never used`)
				continue
			}
			if (aliases.length > 0) {
				for (const alias of aliases) {
					const foreign = isPlainRecord(alias) && isSolcNode(alias['foreign']) ? alias['foreign'] : undefined
					const referenced = foreign === undefined ? undefined : integer(foreign, 'referencedDeclaration')
					const foreignName = foreign === undefined ? undefined : text(foreign, 'name')
					const local = isPlainRecord(alias) && typeof alias['local'] === 'string' ? alias['local'] : foreignName
					if (referenced === undefined || used.has(referenced) || (local !== undefined && qualifiers.has(local))) continue
					context.report(directive, 'unused-import', `imported symbol ${local ?? ''} is never used`)
				}
				continue
			}
			const importedUnit = integer(directive, 'sourceUnit')
			const exported = importedUnit === undefined ? undefined : units.get(importedUnit)?.['exportedSymbols']
			const provided = isPlainRecord(exported) ? Object.values(exported).flatMap(ids => (Array.isArray(ids) ? ids.filter(id => typeof id === 'number') : [])) : []
			const providedNames = isPlainRecord(exported) ? Object.keys(exported) : []
			if (provided.length > 0 && !provided.some(id => used.has(id)) && !providedNames.some(name => qualifiers.has(name))) context.report(directive, 'unused-import', `import of ${text(directive, 'absolutePath') ?? ''} provides nothing this file uses`)
		}
	}
}

/**
 * Reports values that are stored or declared but never consumed: write-only internal and private state variables,
 * struct fields never read, enum values nothing can produce, and imports nothing uses. Structs and enums whose
 * values cross the ABI are skipped, since outside code may read their fields or supply any value.
 */
export function reportUnusedValues(context: UsageContext): void {
	const { declarations, live, shouldReport, report } = context
	const { reads, writes } = collectAccesses(context.sources)
	const opaque = collectOpaqueTypes(context)
	for (const declaration of declarations.values()) {
		const { id, node, kind, name, file, container } = declaration
		if (!live.has(id) || (container !== undefined && !live.has(container)) || !shouldReport(file)) continue
		if (kind === 'variable' && container !== undefined && text(node, 'visibility') !== 'public' && node['constant'] !== true && writes.has(id) && !reads.has(id)) {
			report(node, 'write-only-variable', `${text(node, 'visibility') ?? ''} state variable ${name} is written but never read`)
		}
		if (kind === 'struct' && !opaque.has(id)) {
			for (const member of childList(node, 'members')) {
				const memberId = integer(member, 'id')
				if (memberId !== undefined && !reads.has(memberId)) report(member, 'unused-struct-field', `field ${name}.${text(member, 'name') ?? ''} is never read`)
			}
		}
		if (kind === 'enum' && !opaque.has(id)) {
			// The first value is the default, so it exists without being named.
			for (const value of childList(node, 'members').slice(1)) {
				const valueId = integer(value, 'id')
				if (valueId !== undefined && !reads.has(valueId) && !writes.has(valueId)) report(value, 'unused-enum-value', `enum value ${name}.${text(value, 'name') ?? ''} is never used, and nothing converts other values into ${name}`)
			}
		}
	}
	reportUnusedImports(context)
}
