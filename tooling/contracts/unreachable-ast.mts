import { isPlainRecord } from '@zoltar/core-shared/validation/guards'

export type UnreachableKind =
	| 'after-terminator'
	| 'constant-condition'
	| 'tautological-comparison'
	| 'redundant-condition'
	| 'unused-function'
	| 'unused-modifier'
	| 'unused-event'
	| 'unused-error'
	| 'unused-type'
	| 'unused-contract'
	| 'unused-variable'
	| 'write-only-variable'
	| 'unused-struct-field'
	| 'unused-enum-value'
	| 'unused-import'
	| 'unused-assembly-function'
	| 'dead-store'
	| 'unused-parameter'
	| 'unassigned-return'
	| 'modifier-skips-body'
	| 'undeployed-contract'
	| 'unconsumed-event'
	| 'never-executed'
	| 'never-assigned-variable'
	| 'constant-struct-field'
	| 'uncalled-restricted-function'
	| 'ignored-return-value'
	| 'identical-branches'
	| 'one-way-branch'
	| 'constant-test-read'
	| 'state-value-condition'
	| 'constant-return'
	| 'unreachable-state'
	| 'fixed-loop'
	| 'could-be-immutable'
	| 'uncalled-entry-point'
	| 'constant-parameter'
	| 'non-payable-value'
	| 'exhausted-enum'
	| 'untested-revert'

export type UnreachableFinding = {
	file: string
	line: number
	column: number
	kind: UnreachableKind
	message: string
}

export type Report = (node: SolcNode, kind: UnreachableKind, message: string) => void

/** A node of solc's compact JSON AST. Yul nodes carry no `id`. */
export type SolcNode = { readonly nodeType: string; readonly src: string; readonly [key: string]: unknown }

/** A source file with the AST solc produced for it. */
export type AnalyzedSource = {
	file: string
	source: string
	ast: SolcNode
}

type SolidityCompiler = { compile(input: string): string }

export function isSolcNode(value: unknown): value is SolcNode {
	return isPlainRecord(value) && typeof value['nodeType'] === 'string' && typeof value['src'] === 'string'
}

export function child(node: SolcNode, key: string): SolcNode | undefined {
	const value = node[key]
	return isSolcNode(value) ? value : undefined
}

export function childList(node: SolcNode, key: string): SolcNode[] {
	const value = node[key]
	return Array.isArray(value) ? value.filter(isSolcNode) : []
}

export function text(node: SolcNode, key: string): string | undefined {
	const value = node[key]
	return typeof value === 'string' ? value : undefined
}

export function integer(node: SolcNode, key: string): number | undefined {
	const value = node[key]
	return typeof value === 'number' ? value : undefined
}

export function integerList(node: SolcNode, key: string): number[] {
	const value = node[key]
	return Array.isArray(value) ? value.filter(item => typeof item === 'number') : []
}

/** `typeString` (such as `uint8`) or `typeIdentifier` (such as `t_struct$_S_$12_memory_ptr`) of an expression or declaration. */
export function typeDescription(node: SolcNode, key: 'typeString' | 'typeIdentifier'): string | undefined {
	const descriptions = node['typeDescriptions']
	const value = isPlainRecord(descriptions) ? descriptions[key] : undefined
	return typeof value === 'string' ? value : undefined
}

function forEachChild(node: SolcNode, visit: (child: SolcNode) => void): void {
	for (const value of Object.values(node)) {
		if (isSolcNode(value)) visit(value)
		else if (Array.isArray(value)) for (const item of value) if (isSolcNode(item)) visit(item)
	}
}

/** Depth-first traversal; returning `false` from `visit` skips the node's children. */
export function walk(node: SolcNode, visit: (node: SolcNode) => boolean): void {
	if (!visit(node)) return
	forEachChild(node, inner => walk(inner, visit))
}

/** Depth-first traversal that also passes each node's parent. */
export function walkWithParents(node: SolcNode, visit: (node: SolcNode, parent: SolcNode | undefined) => void, parent?: SolcNode): void {
	visit(node, parent)
	forEachChild(node, inner => walkWithParents(inner, visit, node))
}

/**
 * Whether a declaration id names a built-in such as `revert` or `require`. solc before 0.8.36 numbers them downward from
 * 2^32 - 1, far above any source declaration; later versions give them negative ids.
 */
function isBuiltinId(id: number): boolean {
	return id < 0 || id >= 2 ** 31
}

export function builtinName(callee: SolcNode | undefined): string | undefined {
	if (callee?.nodeType !== 'Identifier') return undefined
	const declaration = integer(callee, 'referencedDeclaration')
	return declaration !== undefined && isBuiltinId(declaration) ? text(callee, 'name') : undefined
}

/** External calls and delegatecalls (public library functions) run in their own frame. */
export function isSeparateFrameCall(callee: SolcNode): boolean {
	const typeIdentifier = typeDescription(callee, 'typeIdentifier')
	return typeIdentifier !== undefined && (typeIdentifier.startsWith('t_function_external') || typeIdentifier.startsWith('t_function_delegatecall'))
}

const ignoredKeyFields = new Set(['id', 'src', 'nativeSrc', 'typeDescriptions', 'argumentTypes', 'isConstant', 'isLValue', 'isPure', 'lValueRequested', 'overloadedDeclarations', 'nameLocation', 'nameLocations', 'memberLocation', 'hexValue', 'commonType'])

function keyOf(value: unknown): string {
	if (isSolcNode(value)) return expressionKey(value)
	if (Array.isArray(value)) return `[${value.map(keyOf).join(',')}]`
	return JSON.stringify(value) ?? 'undefined'
}

/** A structural key that is equal for expressions written the same way over the same declarations. */
export function expressionKey(node: SolcNode): string {
	const fields = Object.keys(node)
		.filter(key => !ignoredKeyFields.has(key))
		.sort()
		.map(key => `${key}:${keyOf(node[key])}`)
	return `{${fields.join(';')}}`
}

export type Position = { file: string; line: number; column: number }

/** solc source ranges are `start:length:sourceIndex` with byte offsets. */
export function createLocator(sources: readonly AnalyzedSource[]): (node: SolcNode) => Position {
	const byIndex = new Map<number, { file: string; bytes: Buffer; lineStarts: number[] }>()
	for (const { file, source, ast } of sources) {
		const bytes = Buffer.from(source, 'utf8')
		const lineStarts = [0]
		for (const [offset, byte] of bytes.entries()) if (byte === 0x0a) lineStarts.push(offset + 1)
		byIndex.set(Number.parseInt(ast.src.split(':')[2] ?? '', 10), { file, bytes, lineStarts })
	}
	return node => {
		const [startText, , indexText] = node.src.split(':')
		const start = Number.parseInt(startText ?? '', 10)
		const entry = byIndex.get(Number.parseInt(indexText ?? '', 10))
		if (entry === undefined || Number.isNaN(start)) throw new Error(`Cannot locate solc source range ${node.src}`)
		let low = 0
		let high = entry.lineStarts.length - 1
		while (low < high) {
			const middle = Math.ceil((low + high) / 2)
			if ((entry.lineStarts[middle] ?? Number.POSITIVE_INFINITY) <= start) low = middle
			else high = middle - 1
		}
		const lineStart = entry.lineStarts[low] ?? 0
		return { file: entry.file, line: low + 1, column: entry.bytes.subarray(lineStart, start).toString('utf8').length + 1 }
	}
}

/** The source text a node spans, for messages. */
export function createSourceText(sources: readonly AnalyzedSource[]): (node: SolcNode) => string {
	const byIndex = new Map<number, Buffer>()
	for (const { source, ast } of sources) byIndex.set(Number.parseInt(ast.src.split(':')[2] ?? '', 10), Buffer.from(source, 'utf8'))
	return node => {
		const [startText, lengthText, indexText] = node.src.split(':')
		const bytes = byIndex.get(Number.parseInt(indexText ?? '', 10))
		const start = Number.parseInt(startText ?? '', 10)
		const length = Number.parseInt(lengthText ?? '', 10)
		return bytes === undefined || Number.isNaN(start) || Number.isNaN(length) ? '' : bytes.subarray(start, start + length).toString('utf8')
	}
}

function diagnosticMessage(diagnostic: unknown): string | undefined {
	if (!isPlainRecord(diagnostic) || diagnostic['severity'] !== 'error') return undefined
	return typeof diagnostic['formattedMessage'] === 'string' ? diagnostic['formattedMessage'] : 'unknown solc error'
}

/** Runs solc's analysis without code generation and returns each source with its AST. */
export function analyzeSolidity(compiler: SolidityCompiler, sources: ReadonlyMap<string, string>): AnalyzedSource[] {
	const input = { language: 'Solidity', sources: Object.fromEntries([...sources].map(([file, content]) => [file, { content }])), settings: { outputSelection: { '*': { '': ['ast'] } } } }
	const output: unknown = JSON.parse(compiler.compile(JSON.stringify(input)))
	if (!isPlainRecord(output)) throw new Error('solc returned a non-object result')
	const errors = (Array.isArray(output['errors']) ? output['errors'] : []).flatMap(diagnostic => diagnosticMessage(diagnostic) ?? [])
	if (errors.length > 0) throw new Error(`solc analysis failed:\n${errors.join('\n')}`)
	const outputSources = output['sources']
	if (!isPlainRecord(outputSources)) throw new Error('solc returned no sources')
	return [...sources].map(([file, source]) => {
		const entry = outputSources[file]
		const ast = isPlainRecord(entry) ? entry['ast'] : undefined
		if (!isSolcNode(ast)) throw new Error(`solc returned no AST for ${file}`)
		return { file, source, ast }
	})
}
