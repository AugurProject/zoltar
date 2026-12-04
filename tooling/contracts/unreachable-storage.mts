import { child, childList, integer, type Report, type SolcNode, text, typeDescription, walk } from './unreachable-ast.mts'
import type { Declaration } from './unreachable-liveness.mts'

const quietStatements = new Set(['ExpressionStatement', 'VariableDeclarationStatement', 'EmitStatement'])

/**
 * Whether a statement can neither read a state variable indirectly nor leave the block: no call except to `pure`
 * functions, conversions, and struct constructors, no assembly, and no nested control flow.
 */
function isQuiet(statement: SolcNode): boolean {
	if (!quietStatements.has(statement.nodeType)) return false
	let quiet = true
	walk(statement, node => {
		if (node.nodeType === 'InlineAssembly' || node.nodeType === 'NewExpression' || node.nodeType === 'FunctionCallOptions') quiet = false
		if (node.nodeType === 'FunctionCall' && text(node, 'kind') === 'functionCall') {
			const callee = child(node, 'expression')
			if (callee === undefined || !/_pure\$/.test(typeDescription(callee, 'typeIdentifier') ?? '')) quiet = false
		}
		return quiet
	})
	return quiet
}

/**
 * The value-typed state variable a plain `x = ...` statement overwrites, with the identifier it assigns through. Structs
 * and arrays can be read through storage pointers that do not name them, so their writes are not followed.
 */
function stateWrite(statement: SolcNode, variables: ReadonlyMap<number, SolcNode>): { id: number; target: SolcNode } | undefined {
	const expression = statement.nodeType === 'ExpressionStatement' ? child(statement, 'expression') : undefined
	const target = expression?.nodeType === 'Assignment' && text(expression, 'operator') === '=' ? child(expression, 'leftHandSide') : undefined
	const id = target?.nodeType === 'Identifier' ? integer(target, 'referencedDeclaration') : undefined
	const declaration = id === undefined ? undefined : variables.get(id)
	const type = declaration === undefined ? '' : (typeDescription(declaration, 'typeIdentifier') ?? '')
	const valueType = !/_(?:memory|storage|calldata)/.test(type) && !type.startsWith('t_mapping') && !type.startsWith('t_function')
	return target !== undefined && id !== undefined && declaration?.['stateVariable'] === true && valueType ? { id, target } : undefined
}

function referencesIn(statement: SolcNode, except: SolcNode | undefined): Set<number> {
	const references = new Set<number>()
	walk(statement, node => {
		const id = node !== except && (node.nodeType === 'Identifier' || node.nodeType === 'MemberAccess') ? integer(node, 'referencedDeclaration') : undefined
		if (id !== undefined) references.add(id)
		return true
	})
	return references
}

type StorageContext = { declarations: ReadonlyMap<number, Declaration>; live: ReadonlySet<number>; variables: ReadonlyMap<number, SolcNode>; shouldReport: (file: string) => boolean; report: Report; lineOf: (node: SolcNode) => number }

/**
 * Reports values written to a state variable that a later statement of the same block overwrites before anything can
 * read them. Any call that is not `pure`, assembly, or nested control flow in between might read the value, so it ends
 * the search.
 */
export function reportOverwrittenStorage({ declarations, live, variables, shouldReport, report, lineOf }: StorageContext): void {
	for (const declaration of declarations.values()) {
		const body = child(declaration.node, 'body')
		if (body === undefined || !live.has(declaration.id) || !shouldReport(declaration.file) || (declaration.kind !== 'function' && declaration.kind !== 'modifier')) continue
		walk(body, block => {
			if (block.nodeType !== 'Block' && block.nodeType !== 'UncheckedBlock') return true
			const pending = new Map<number, SolcNode>()
			for (const statement of childList(block, 'statements')) {
				if (!isQuiet(statement)) {
					pending.clear()
					continue
				}
				const write = stateWrite(statement, variables)
				for (const read of referencesIn(statement, write?.target)) pending.delete(read)
				if (write === undefined) continue
				const earlier = pending.get(write.id)
				if (earlier !== undefined) report(earlier, 'dead-store', `value written to state variable ${text(write.target, 'name') ?? ''} is overwritten on line ${lineOf(statement)} before anything reads it`)
				pending.set(write.id, statement)
			}
			return true
		})
	}
}
