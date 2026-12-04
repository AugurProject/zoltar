import { type AnalyzedSource, child, childList, integer, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import { type ConstantLookup, literalNode } from './unreachable-control-flow.mts'
import { constantRendering } from './unreachable-dataflow.mts'
import { writtenVariables } from './unreachable-facts.mts'
import type { Declaration } from './unreachable-liveness.mts'

/**
 * One deployment of a contract made outside Solidity, such as a step of a deployment plan, with the constructor
 * arguments it passes: integers and booleans, and `undefined` for anything else, which is never folded.
 */
export type Deployment = { label: string; values: readonly (bigint | boolean | undefined)[] }

/** Deployments made outside Solidity, by `file:ContractName`. */
export type Deployments = ReadonlyMap<string, readonly Deployment[]>

/** How a contract is created: the arguments of a `new` expression or base constructor specifier, or an outside deployment. */
type Creation = { arguments: readonly SolcNode[] } | { deployment: Deployment }

/** The contract a `new` expression creates, looking through call options such as `{salt: ...}`. */
function createdContract(call: SolcNode): number | undefined {
	let callee = child(call, 'expression')
	if (callee?.nodeType === 'FunctionCallOptions') callee = child(callee, 'expression')
	const typeName = callee?.nodeType === 'NewExpression' ? child(callee, 'typeName') : undefined
	return typeName === undefined ? undefined : integer(typeName, 'referencedDeclaration')
}

/**
 * Every way each contract is created. A contract whose creation code Solidity reads (`type(C).creationCode`), that a
 * `new` expression with named arguments creates, or that code outside Solidity may deploy without being among the given
 * deployments has creations this cannot see, so it is left out. Contracts among the given deployments are assumed to be
 * deployed outside Solidity only as those deployments record.
 */
function collectCreations(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>, deployments: Deployments, isDeployedOffChain: (contract: string) => boolean): Map<number, Creation[]> {
	const creations = new Map<number, Creation[]>()
	const unknown = new Set<number>()
	const add = (contract: number | undefined, creation: Creation) => {
		if (contract !== undefined) creations.set(contract, [...(creations.get(contract) ?? []), creation])
	}
	for (const { ast } of sources) {
		walk(ast, node => {
			if (node.nodeType === 'FunctionCall') {
				const created = createdContract(node)
				const names = node['names']
				if (created !== undefined && Array.isArray(names) && names.length > 0) unknown.add(created)
				else add(created, { arguments: childList(node, 'arguments') })
			}
			if (node.nodeType === 'InheritanceSpecifier' && Array.isArray(node['arguments'])) add(integer(child(node, 'baseName') ?? node, 'referencedDeclaration'), { arguments: childList(node, 'arguments') })
			if (node.nodeType === 'ModifierInvocation' && text(node, 'kind') === 'baseConstructorSpecifier') add(integer(child(node, 'modifierName') ?? node, 'referencedDeclaration'), { arguments: childList(node, 'arguments') })
			if (node.nodeType === 'MemberAccess' && ['creationCode', 'runtimeCode'].includes(text(node, 'memberName') ?? '')) {
				const typeQuery = child(node, 'expression')
				const argument = typeQuery === undefined ? undefined : childList(typeQuery, 'arguments')[0]
				const contract = argument === undefined ? undefined : integer(argument, 'referencedDeclaration')
				if (contract !== undefined) unknown.add(contract)
			}
			return true
		})
	}
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'contract') continue
		const deployed = deployments.get(`${declaration.file}:${declaration.name}`) ?? []
		for (const deployment of deployed) add(declaration.id, { deployment })
		// Code outside Solidity that names a contract may deploy it, such as from creation code it supplies in chunks.
		if (deployed.length === 0 && isDeployedOffChain(declaration.name)) unknown.add(declaration.id)
	}
	for (const contract of unknown) creations.delete(contract)
	return creations
}

function constructorOf(contract: Declaration): SolcNode | undefined {
	return childList(contract.node, 'nodes').find(member => member.nodeType === 'FunctionDefinition' && text(member, 'kind') === 'constructor')
}

/**
 * Finds constructor parameters every creation of their contract passes the same integer or boolean for: Solidity `new`
 * expressions and base constructor arguments, and the given outside deployments. A value an outside deployment passes
 * is a literal carrying an `origin` note, so a condition it decides can say where the value comes from.
 */
export function findConstructorConstants(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>, deployments: Deployments, constantValue: ConstantLookup, isDeployedOffChain: (contract: string) => boolean = () => false): Map<number, SolcNode> {
	const found = new Map<number, SolcNode>()
	const lookup: ConstantLookup = id => found.get(id) ?? constantValue(id)
	const candidates: { parameter: number; name: string; index: number; creations: readonly Creation[] }[] = []
	for (const [contract, creations] of collectCreations(sources, declarations, deployments, isDeployedOffChain)) {
		const declaration = declarations.get(contract)
		const constructorNode = declaration === undefined ? undefined : constructorOf(declaration)
		const body = constructorNode === undefined ? undefined : child(constructorNode, 'body')
		if (constructorNode === undefined || body === undefined) continue
		const assigned = writtenVariables(body)
		for (const [index, parameter] of childList(child(constructorNode, 'parameters') ?? constructorNode, 'parameters').entries()) {
			const id = integer(parameter, 'id')
			if (id !== undefined && !assigned.has(id)) candidates.push({ parameter: id, name: text(parameter, 'name') ?? '', index, creations })
		}
	}
	// A base constructor argument can be a parameter of the derived constructor that is itself constant.
	for (let pass = 0, changed = true; changed && pass < 5; pass += 1) {
		changed = false
		for (const { parameter, name, index, creations } of candidates) {
			if (found.has(parameter)) continue
			const values = creations.map(creation => {
				if ('arguments' in creation) {
					const argument = creation.arguments[index]
					return argument === undefined ? undefined : constantRendering(argument, lookup)
				}
				const value = creation.deployment.values[index]
				return value === undefined ? undefined : `${typeof value === 'boolean' ? 'bool' : 'int'}:${value}`
			})
			const [first] = creations
			if (first === undefined || values.some(value => value === undefined || value !== values[0])) continue
			const labels = creations.flatMap(creation => ('deployment' in creation ? [creation.deployment.label] : []))
			const argument = 'arguments' in first ? first.arguments[index] : undefined
			const value = 'deployment' in first ? first.deployment.values[index] : undefined
			const node = argument ?? (value === undefined ? undefined : { ...literalNode(value), origin: `${name} is ${value} in every deployment plan step (${labels.join(', ')})${labels.length === creations.length ? '' : ' and every Solidity creation'}` })
			if (node === undefined) continue
			found.set(parameter, node)
			changed = true
		}
	}
	return found
}

/**
 * The code that can run while a contract is constructed: constructors with their modifiers, state variable initializers,
 * base constructor arguments, and every function or modifier they reach, including each override of a virtual callee.
 * External calls are left out, since the contract under construction has no code to call yet.
 */
function constructionCode(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>): SolcNode[] {
	const overriders = new Map<number, number[]>()
	for (const declaration of declarations.values()) {
		if (declaration.kind !== 'function' && declaration.kind !== 'modifier') continue
		const pending = [declaration.id]
		for (const seen = new Set<number>(); pending.length > 0; ) {
			const current = pending.pop() ?? declaration.id
			const node = declarations.get(current)?.node
			for (const list of node === undefined ? [] : [node['baseFunctions'], node['baseModifiers']]) {
				for (const base of Array.isArray(list) ? list : []) {
					if (typeof base !== 'number' || seen.has(base)) continue
					seen.add(base)
					overriders.set(base, [...(overriders.get(base) ?? []), declaration.id])
					pending.push(base)
				}
			}
		}
	}
	const reached: SolcNode[] = []
	const visited = new Set<number>()
	for (const { ast } of sources) {
		walk(ast, node => {
			const constructs = (node.nodeType === 'FunctionDefinition' && text(node, 'kind') === 'constructor') || node.nodeType === 'InheritanceSpecifier'
			const initializer = node.nodeType === 'VariableDeclaration' && node['stateVariable'] === true ? child(node, 'value') : undefined
			if (constructs) reached.push(node)
			if (initializer !== undefined) reached.push(initializer)
			return true
		})
	}
	// Code found reachable joins the list while it is being walked, so its own callees are found too.
	for (const code of reached) {
		walk(code, node => {
			const referenced = ['Identifier', 'MemberAccess', 'IdentifierPath'].includes(node.nodeType) ? integer(node, 'referencedDeclaration') : undefined
			const target = referenced === undefined ? undefined : declarations.get(referenced)
			if (referenced === undefined || (target?.kind !== 'function' && target?.kind !== 'modifier') || (typeDescription(node, 'typeIdentifier') ?? '').startsWith('t_function_external')) return true
			for (const id of [referenced, ...(overriders.get(referenced) ?? [])]) {
				const callee = declarations.get(id)?.node
				if (callee === undefined || visited.has(id)) continue
				visited.add(id)
				reached.push(callee)
			}
			return true
		})
	}
	return reached
}

/**
 * The one value an immutable is ever given: its initializer when nothing assigns it, or else a single assignment that is a
 * top-level statement of its own contract's constructor, with no `return` or assembly before it and no modifier that could
 * skip the body, so every construction assigns it.
 */
function onlyValue(variable: SolcNode, assignments: readonly SolcNode[], constructors: readonly SolcNode[]): SolcNode | undefined {
	const initializer = child(variable, 'value')
	if (initializer !== undefined) return assignments.length === 0 ? initializer : undefined
	const [assignment] = assignments
	if (assignment === undefined || assignments.length !== 1 || text(assignment, 'operator') !== '=' || child(assignment, 'leftHandSide')?.nodeType !== 'Identifier') return undefined
	for (const constructorNode of constructors) {
		const body = child(constructorNode, 'body')
		const statements = body === undefined ? [] : childList(body, 'statements')
		const index = statements.findIndex(statement => statement.nodeType === 'ExpressionStatement' && child(statement, 'expression') === assignment)
		if (index < 0) continue
		if (integer(constructorNode, 'scope') !== integer(variable, 'scope') || childList(constructorNode, 'modifiers').some(modifier => text(modifier, 'kind') !== 'baseConstructorSpecifier')) return undefined
		let exits = false
		for (const statement of statements.slice(0, index))
			walk(statement, node => {
				if (node.nodeType === 'Return' || node.nodeType === 'InlineAssembly') exits = true
				return !exits
			})
		return exits ? undefined : child(assignment, 'rightHandSide')
	}
	return undefined
}

/**
 * Finds immutables that hold one integer or boolean for as long as any code can read them: the value every construction
 * gives them (see `onlyValue`), when nothing that runs during construction reads them first. solc lets construction code
 * read an immutable, and it reads zero before the assignment.
 */
export function findImmutableConstants(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>, variables: ReadonlyMap<number, SolcNode>, constantValue: ConstantLookup): Map<number, SolcNode> {
	const assignments = new Map<number, SolcNode[]>()
	const targets = new Set<SolcNode>()
	const constructors: SolcNode[] = []
	for (const { ast } of sources) {
		walk(ast, node => {
			if (node.nodeType === 'FunctionDefinition' && text(node, 'kind') === 'constructor') constructors.push(node)
			if (node.nodeType !== 'Assignment') return true
			const target = child(node, 'leftHandSide')
			const plain = target?.nodeType === 'Identifier' && text(node, 'operator') === '='
			if (plain) targets.add(target)
			for (const written of writtenVariables(node)) assignments.set(written, [...(assignments.get(written) ?? []), node])
			return true
		})
	}
	const readDuringConstruction = new Set<number>()
	for (const code of constructionCode(sources, declarations)) {
		walk(code, node => {
			const id = node.nodeType === 'Identifier' && !targets.has(node) ? integer(node, 'referencedDeclaration') : undefined
			if (id !== undefined) readDuringConstruction.add(id)
			return true
		})
	}
	const found = new Map<number, SolcNode>()
	for (const [id, variable] of variables) {
		if (text(variable, 'mutability') !== 'immutable' || readDuringConstruction.has(id)) continue
		const value = onlyValue(variable, assignments.get(id) ?? [], constructors)
		if (value !== undefined && constantRendering(value, constantValue) !== undefined) found.set(id, value)
	}
	return found
}
