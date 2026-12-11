import solc from 'solc'
import * as funtypes from 'funtypes'

const SourceDiscoveryResult = funtypes.ReadonlyPartial({
	errors: funtypes.ReadonlyArray(funtypes.ReadonlyObject({ severity: funtypes.String, formattedMessage: funtypes.String })),
	sources: funtypes.Record(funtypes.String, funtypes.Unknown),
})

export class CompilationError extends Error {
	errors: string[]

	constructor(errors: string[]) {
		super('compilation error')
		this.name = 'CompilationError'
		this.errors = errors
	}

	override toString() {
		const unescapeWhitespace = (str: string) => str.replace(/\\n/g, '\n').replace(/\\t/g, '\t')
		return `${this.name}: ${this.message}\n errors:\n${this.errors.map((error, index) => `  [${index}] ${unescapeWhitespace(error)}`).join('\n')}`
	}
}

export function buildSourceObject(sources: Map<string, string>) {
	const sourceObject: { [key: string]: { content: string } } = {}
	for (const [sourcePath, content] of sources) {
		sourceObject[sourcePath] = { content }
	}
	return sourceObject
}

export function collectCompilerSources(sources: Map<string, string>, rootPath: string) {
	const rootSource = sources.get(rootPath)
	if (rootSource === undefined) throw new Error(`Missing ${rootPath}`)
	// Let the pinned Solidity compiler resolve imports, including aliases and cycles.
	// Unrelated files never enter this compilation unit or its AST id allocation.
	const parsed = SourceDiscoveryResult.parse(
		JSON.parse(
			solc.compile(
				JSON.stringify({
					language: 'Solidity',
					sources: { [rootPath]: { content: rootSource } },
					settings: { outputSelection: { '*': { '': ['ast'] } } },
				}),
				{
					import: sourcePath => {
						const content = sources.get(sourcePath)
						return content === undefined ? { error: `Missing compiler source ${sourcePath}` } : { contents: content }
					},
				},
			),
		),
	)
	const errors = (parsed.errors ?? []).filter(error => error.severity === 'error')
	if (errors.length > 0) throw new CompilationError(errors.map(error => error.formattedMessage))
	if (parsed.sources === undefined) throw new Error('Compiler sources are missing')
	return new Map(
		Object.keys(parsed.sources)
			.sort()
			.map(sourcePath => {
				const content = sources.get(sourcePath)
				if (content === undefined) throw new Error(`Missing compiler source ${sourcePath}`)
				return [sourcePath, content]
			}),
	)
}
