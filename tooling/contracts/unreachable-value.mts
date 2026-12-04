import { type AnalyzedSource, builtinName, child, childList, integer, type Report, type SolcNode, text, typeDescription, walk, walkWithParents } from './unreachable-ast.mts'
import type { Declaration } from './unreachable-liveness.mts'

/** Where a function or modifier is referenced: the code it runs in, and whether the reference only names it. */
type Use = { code: number | undefined; kind: 'call' | 'name' | 'value' }

function isMessageValue(node: SolcNode): boolean {
	return node.nodeType === 'MemberAccess' && text(node, 'memberName') === 'value' && builtinName(child(node, 'expression')) === 'msg'
}

/**
 * How code uses each function and modifier: called in the caller's frame (so with its `msg.value`), only named (an
 * external call, or `.selector`), or taken as a value that could be called from anywhere.
 */
function collectUses(sources: readonly AnalyzedSource[]): Map<number, Use[]> {
	const uses = new Map<number, Use[]>()
	for (const { ast } of sources) {
		const parents = new Map<SolcNode, SolcNode>()
		walkWithParents(ast, (node, parent) => {
			if (parent !== undefined) parents.set(node, parent)
		})
		walk(ast, node => {
			if (node.nodeType === 'ImportDirective') return false
			const referenced = ['Identifier', 'MemberAccess', 'IdentifierPath'].includes(node.nodeType) ? integer(node, 'referencedDeclaration') : undefined
			if (referenced === undefined) return true
			const parent = parents.get(node)
			let code: number | undefined
			for (let current = parent; current !== undefined && code === undefined; current = parents.get(current)) {
				if (current.nodeType === 'FunctionDefinition' || current.nodeType === 'ModifierDefinition') code = integer(current, 'id')
			}
			const external = (typeDescription(node, 'typeIdentifier') ?? '').startsWith('t_function_external')
			const called = parent?.nodeType === 'FunctionCall' && child(parent, 'expression') === node
			const named = parent?.nodeType === 'MemberAccess' && ['selector', 'address'].includes(text(parent, 'memberName') ?? '')
			let kind: Use['kind'] = 'value'
			if (external || named) kind = 'name'
			else if (called || parent?.nodeType === 'ModifierInvocation') kind = 'call'
			uses.set(referenced, [...(uses.get(referenced) ?? []), { code, kind }])
			return true
		})
	}
	return uses
}

/** The declaration and every declaration it overrides, whose calls may dispatch to it. */
function overriddenFamily(declaration: Declaration, declarations: ReadonlyMap<number, Declaration>): number[] {
	const family = [declaration.id]
	for (let index = 0; index < family.length; index += 1) {
		const node = declarations.get(family[index] ?? -1)?.node
		const bases = node === undefined ? [] : [node['baseFunctions'], node['baseModifiers']]
		for (const list of bases) if (Array.isArray(list)) for (const base of list) if (typeof base === 'number' && !family.includes(base)) family.push(base)
	}
	return family
}

/** Whether a constructor rejects value in every contract it runs for: its own, and each contract that inherits it. */
function constructorRejectsValue(declaration: Declaration, declarations: ReadonlyMap<number, Declaration>): boolean {
	for (const contract of declarations.values()) {
		const bases = contract.node['linearizedBaseContracts']
		if (contract.kind !== 'contract' || !Array.isArray(bases) || !bases.includes(declaration.container)) continue
		const derivedConstructor = childList(contract.node, 'nodes').find(member => member.nodeType === 'FunctionDefinition' && text(member, 'kind') === 'constructor')
		if (derivedConstructor !== undefined && text(derivedConstructor, 'stateMutability') === 'payable') return false
	}
	return text(declaration.node, 'stateMutability') !== 'payable'
}

/**
 * Finds the functions and modifiers that only ever run with `msg.value` zero. A non-payable external entry point rejects
 * value; a non-payable constructor does when no contract inheriting it has a payable one. Internal and public functions
 * and modifiers run with their caller's value, so they are value-free when every use is a call from value-free code.
 * Library entry points are left out, since a delegatecall into a library does not check value.
 */
export function findValueFreeCode(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>): Set<number> {
	const uses = collectUses(sources)
	const free = new Set<number>()
	const entries = new Set<number>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'function' && declaration.kind !== 'modifier') continue
		const container = declaration.container === undefined ? undefined : declarations.get(declaration.container)
		const kind = text(declaration.node, 'kind')
		const visibility = text(declaration.node, 'visibility')
		const library = container !== undefined && text(container.node, 'contractKind') === 'library'
		if (kind === 'constructor') {
			if (constructorRejectsValue(declaration, declarations)) free.add(declaration.id)
			entries.add(declaration.id)
			continue
		}
		const entry = kind === 'receive' || kind === 'fallback' || visibility === 'external' || visibility === 'public'
		if (entry && (library || text(declaration.node, 'stateMutability') === 'payable')) continue
		if (kind === 'receive' || kind === 'fallback' || visibility === 'external') entries.add(declaration.id)
		free.add(declaration.id)
	}
	for (let changed = true; changed; ) {
		changed = false
		for (const id of free) {
			const declaration = declarations.get(id)
			if (declaration === undefined || entries.has(id)) continue
			const allUses = overriddenFamily(declaration, declarations).flatMap(member => uses.get(member) ?? [])
			if (allUses.every(use => use.kind === 'name' || (use.kind === 'call' && use.code !== undefined && free.has(use.code)))) continue
			free.delete(id)
			changed = true
		}
	}
	return free
}

export type ValueContext = { declarations: ReadonlyMap<number, Declaration>; live: ReadonlySet<number>; shouldReport: (file: string) => boolean; report: Report }

/** Reports reads of `msg.value` in code that only ever runs with it zero, so the read is always 0. */
export function reportValueFreeReads({ declarations, live, shouldReport, report }: ValueContext, free: ReadonlySet<number>): void {
	for (const id of free) {
		const declaration = declarations.get(id)
		if (declaration === undefined || !live.has(id) || !shouldReport(declaration.file)) continue
		const visibility = text(declaration.node, 'visibility')
		const entry = text(declaration.node, 'kind') !== 'function' || visibility === 'external' || visibility === 'public'
		const reason = entry && declaration.kind === 'function' ? `${declaration.name || text(declaration.node, 'kind') || 'it'} is not payable` : `nothing payable reaches ${declaration.name}`
		walk(declaration.node, node => {
			if (isMessageValue(node)) report(node, 'non-payable-value', `msg.value is always 0 here: ${reason}`)
			return true
		})
	}
}
