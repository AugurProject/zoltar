import { keccak_256 } from '@noble/hashes/sha3.js'
import { bytesToHex } from '@noble/hashes/utils.js'
import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import { type AnalyzedSource, child, childList, integer, integerList, type SolcNode, text, type UnreachableKind, walk } from './unreachable-ast.mts'

type DeclarationKind = 'contract' | 'function' | 'modifier' | 'event' | 'error' | 'struct' | 'enum' | 'value-type' | 'variable'

export type Declaration = {
	id: number
	node: SolcNode
	kind: DeclarationKind
	name: string
	file: string
	/** The contract that declares it; file-level declarations have none. */
	container: number | undefined
}

const declarationKinds = new Map<string, DeclarationKind>([
	['ContractDefinition', 'contract'],
	['FunctionDefinition', 'function'],
	['ModifierDefinition', 'modifier'],
	['EventDefinition', 'event'],
	['ErrorDefinition', 'error'],
	['StructDefinition', 'struct'],
	['EnumDefinition', 'enum'],
	['UserDefinedValueTypeDefinition', 'value-type'],
	['VariableDeclaration', 'variable'],
])

/** A canonical signature such as `'Transfer(address,uint256)'`, as hashed for raw `log` topics. */
const canonicalSignaturePattern = /^[A-Za-z_$][A-Za-z0-9_$]*\([A-Za-z0-9_$,()[\]]*\)$/

/** The keccak-256 hex digest of a canonical signature, without `0x`; a function selector is its first 8 digits. */
export function signatureSelector(signature: string): string | undefined {
	return canonicalSignaturePattern.test(signature) ? bytesToHex(keccak_256(new TextEncoder().encode(signature))) : undefined
}

export function collectDeclarations(sources: readonly AnalyzedSource[]): Map<number, Declaration> {
	const declarations = new Map<number, Declaration>()
	const add = (node: SolcNode, file: string, container: number | undefined) => {
		const kind = declarationKinds.get(node.nodeType)
		const id = integer(node, 'id')
		if (kind === undefined || id === undefined) return
		declarations.set(id, { id, node, kind, name: text(node, 'name') ?? '', file, container })
	}
	for (const { file, ast } of sources) {
		for (const topLevel of childList(ast, 'nodes')) {
			add(topLevel, file, undefined)
			if (topLevel.nodeType !== 'ContractDefinition') continue
			const container = integer(topLevel, 'id')
			for (const member of childList(topLevel, 'nodes')) add(member, file, container)
		}
	}
	return declarations
}

/** Declarations a node mentions: identifiers, type names, user-defined operators, and assembly references. */
function directReferences(node: SolcNode): number[] {
	const references: number[] = []
	const referenced = integer(node, 'referencedDeclaration')
	if (referenced !== undefined && referenced >= 0) references.push(referenced)
	const operatorFunction = integer(node, 'function')
	if (operatorFunction !== undefined && (node.nodeType === 'BinaryOperation' || node.nodeType === 'UnaryOperation')) references.push(operatorFunction)
	const external = node.nodeType === 'InlineAssembly' ? node['externalReferences'] : undefined
	if (Array.isArray(external)) for (const reference of external) if (isPlainRecord(reference) && typeof reference['declaration'] === 'number') references.push(reference['declaration'])
	return references
}

function isEntryPoint(declaration: Declaration): boolean {
	const { node, kind } = declaration
	if (kind === 'variable') return text(node, 'visibility') === 'public'
	if (kind !== 'function') return false
	const functionKind = text(node, 'kind')
	if (functionKind === 'constructor' || functionKind === 'fallback' || functionKind === 'receive') return true
	const visibility = text(node, 'visibility')
	return visibility === 'public' || visibility === 'external'
}

export type LivenessOptions = {
	/** Files whose concrete contracts are deployment roots. */
	isDeployable: (file: string) => boolean
	/**
	 * Contracts that run only through another contract's delegatecall. Their external functions are entry points only
	 * when a caller routes to them by reference, such as `abi.encodeCall(Delegate.fn, ...)` or `Delegate.fn.selector`.
	 */
	isDelegate: (contract: Declaration) => boolean
}

/** Delegatecall targets follow the repository's `...Delegate` naming convention. */
export function isNamedDelegate(contract: Declaration): boolean {
	return contract.kind === 'contract' && contract.name.endsWith('Delegate')
}

function isConcreteContract(declaration: Declaration): boolean {
	return declaration.kind === 'contract' && text(declaration.node, 'contractKind') === 'contract' && declaration.node['abstract'] !== true
}

/**
 * Marks every declaration reachable from deployable code. Concrete contracts in deployable files are live. A live
 * contract makes its entry points and inherited contracts live; live code makes what it references live; a live
 * member makes its contract live; a live implementation makes the unimplemented signature it satisfies live; and a
 * live virtual function or modifier makes its overrides in live contracts live.
 */
export function findLiveDeclarations(declarations: ReadonlyMap<number, Declaration>, { isDeployable, isDelegate }: LivenessOptions): Set<number> {
	const eventsBySelector = new Map<string, number[]>()
	for (const declaration of declarations.values()) {
		const selector = declaration.kind === 'event' ? text(declaration.node, 'eventSelector') : undefined
		if (selector !== undefined) eventsBySelector.set(selector, [...(eventsBySelector.get(selector) ?? []), declaration.id])
	}
	const live = new Set<number>()
	const pending: number[] = []
	const membersByContract = new Map<number, Declaration[]>()
	for (const declaration of declarations.values()) {
		if (declaration.container !== undefined) membersByContract.set(declaration.container, [...(membersByContract.get(declaration.container) ?? []), declaration])
	}
	const markLive = (id: number) => {
		if (live.has(id) || !declarations.has(id)) return
		live.add(id)
		pending.push(id)
	}
	const markReferences = (root: SolcNode) => {
		walk(root, node => {
			if (node.nodeType === 'ImportDirective') return false
			for (const reference of directReferences(node)) markLive(reference)
			// `type(I).interfaceId` hashes every function selector in `I`, so each signature is in use.
			const typeQuery = node.nodeType === 'MemberAccess' && text(node, 'memberName') === 'interfaceId' ? child(node, 'expression') : undefined
			const queried = typeQuery === undefined ? undefined : childList(typeQuery, 'arguments')[0]
			const queriedInterface = queried === undefined ? undefined : integer(queried, 'referencedDeclaration')
			for (const member of queriedInterface === undefined ? [] : (membersByContract.get(queriedInterface) ?? [])) if (member.kind === 'function') markLive(member.id)
			if (node.nodeType === 'Literal' && text(node, 'kind') === 'string') {
				const selector = signatureSelector(text(node, 'value') ?? '')
				for (const event of selector === undefined ? [] : (eventsBySelector.get(selector) ?? [])) markLive(event)
			}
			return true
		})
	}

	for (const declaration of declarations.values()) if (isConcreteContract(declaration) && isDeployable(declaration.file)) markLive(declaration.id)

	for (let changed = true; changed; ) {
		for (let id = pending.pop(); id !== undefined; id = pending.pop()) {
			const declaration = declarations.get(id)
			if (declaration === undefined) continue
			if (declaration.container !== undefined) markLive(declaration.container)
			if (declaration.kind !== 'contract') {
				markReferences(declaration.node)
				for (const base of [...integerList(declaration.node, 'baseFunctions'), ...integerList(declaration.node, 'baseModifiers')]) {
					const signature = declarations.get(base)
					if (signature !== undefined && child(signature.node, 'body') === undefined) markLive(base)
				}
				continue
			}
			for (const base of childList(declaration.node, 'baseContracts')) markReferences(base)
			// Library and interface functions run only through calls solc resolved, so they have no entry points of their own.
			const contractKind = text(declaration.node, 'contractKind')
			if (contractKind === 'library' || contractKind === 'interface') continue
			const delegate = isDelegate(declaration)
			for (const member of membersByContract.get(declaration.id) ?? []) {
				if (isEntryPoint(member) && !(delegate && member.kind === 'function' && text(member.node, 'kind') === 'function')) markLive(member.id)
			}
		}
		changed = false
		for (const declaration of declarations.values()) {
			if (live.has(declaration.id) || declaration.container === undefined || !live.has(declaration.container)) continue
			const bases = [...integerList(declaration.node, 'baseFunctions'), ...integerList(declaration.node, 'baseModifiers')]
			if (!bases.some(base => live.has(base))) continue
			markLive(declaration.id)
			changed = true
		}
	}
	return live
}

/** Maps each function to itself and every function that overrides it, directly or transitively. */
export function collectImplementations(declarations: ReadonlyMap<number, Declaration>): Map<number, number[]> {
	const overriders = new Map<number, number[]>()
	for (const declaration of declarations.values()) {
		for (const base of integerList(declaration.node, 'baseFunctions')) overriders.set(base, [...(overriders.get(base) ?? []), declaration.id])
	}
	const implementations = new Map<number, number[]>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'function') continue
		const found = new Set<number>()
		const queue = [declaration.id]
		for (let next = queue.pop(); next !== undefined; next = queue.pop()) {
			if (found.has(next)) continue
			found.add(next)
			queue.push(...(overriders.get(next) ?? []))
		}
		implementations.set(declaration.id, [...found])
	}
	return implementations
}

export function describeUnused(declaration: Declaration, inDelegate = false): { kind: UnreachableKind; message: string } | undefined {
	const { node, name } = declaration
	switch (declaration.kind) {
		case 'contract': {
			const label = node['abstract'] === true ? 'abstract contract' : text(node, 'contractKind')
			return { kind: 'unused-contract', message: `${label} ${name} is never inherited, called, or used as a type by live code` }
		}
		case 'function': {
			// Constructors, fallbacks, and receive functions run with their contract.
			const functionKind = text(node, 'kind')
			if (functionKind !== 'function' && functionKind !== 'freeFunction') return undefined
			if (child(node, 'body') === undefined) return { kind: 'unused-function', message: `function ${name} is declared but never called or implemented by live code` }
			const visibility = text(node, 'visibility')
			if (inDelegate && (visibility === 'external' || visibility === 'public')) return { kind: 'unused-function', message: `delegate function ${name} is never routed to: no caller references it to delegatecall` }
			const label = declaration.container === undefined ? 'free function' : `${visibility} function`
			return { kind: 'unused-function', message: `${label} ${name} is never called by live code` }
		}
		case 'modifier':
			return child(node, 'body') === undefined ? undefined : { kind: 'unused-modifier', message: `modifier ${name} is never applied by live code` }
		case 'event':
			return { kind: 'unused-event', message: `event ${name} is never emitted` }
		case 'error':
			return { kind: 'unused-error', message: `error ${name} is never raised` }
		case 'struct':
		case 'enum':
		case 'value-type':
			return { kind: 'unused-type', message: `${declaration.kind === 'value-type' ? 'type' : declaration.kind} ${name} is never used by live code` }
		case 'variable': {
			const label = declaration.container === undefined ? 'file-level constant' : `${text(node, 'visibility')} state variable`
			return { kind: 'unused-variable', message: `${label} ${name} is never used by live code` }
		}
		default: {
			const unhandled: never = declaration.kind
			throw new Error(`Unhandled declaration kind ${String(unhandled)}`)
		}
	}
}
