import { isContractProjectSource, parseContractProject, type ContractProject } from './contractProjects.js'
import { NATIVE_SOLC_PATH_VARIABLE, selectMainCompiler } from './nativeSolc.js'
import { createHash } from 'node:crypto'
import { promises as fs } from 'node:fs'
import * as path from 'node:path'
import solc from 'solc'
import openOracleSolc from 'solc-0-8-28'
import * as funtypes from 'funtypes'
import * as url from 'node:url'

const directoryOfThisFile = path.dirname(url.fileURLToPath(import.meta.url))
const CONTRACT_PATH_APP = path.join(directoryOfThisFile, '..', 'ts', 'types', 'contractArtifact.ts')
// Importers (such as the explorer verification tooling) carry their own CLI
// arguments; only an actual compile invocation selects a contract project.
const selectedProject = import.meta.main && process.argv[2] !== undefined ? parseContractProject(process.argv[2]) : undefined
const HASH_CACHE_PATH = path.join(process.cwd(), ...(selectedProject === undefined ? [] : ['artifacts', selectedProject]), '.contract-hash.json')
const ARTIFACTS_DIR = path.join(process.cwd(), 'artifacts', ...(selectedProject === undefined ? [] : [selectedProject]))
const ARTIFACTS_JSON = path.join(ARTIFACTS_DIR, 'Contracts.json')
const OPEN_ORACLE_LOCAL_PATH = 'contracts/statoblast/openOracle/OpenOracle.sol'
const OPEN_ORACLE_LOCAL_PREFIX = 'contracts/statoblast/openOracle/'
const OPEN_ORACLE_LOCAL_VENDOR_PREFIX = 'contracts/statoblast/openOracle/openzeppelin/contracts/'
const OPEN_ORACLE_UPSTREAM_PATH = 'src/OpenOracleSlim.sol'
const OPEN_ORACLE_UPSTREAM_PREFIX = 'src/'
const OPEN_ORACLE_IMPORT_PREFIX = '@openzeppelin/contracts/'
const MAIN_COMPILER_PROFILE_PREFIX = 'compiler-profiles/main/'
const OPEN_ORACLE_COMPILER_PROFILE_PREFIX = 'compiler-profiles/open-oracle/'
const OPEN_ORACLE_EXACT_PRAGMA = 'pragma solidity 0.8.28;'
const MAIN_COMPILER_PRAGMA = 'pragma solidity 0.8.39;'
const allowedImmutableContractWarnings = [
	{
		sourcePath: 'contracts/statoblast/Multicall3.sol',
		message: 'Since the VM version paris, "difficulty" was replaced by "prevrandao"',
	},
	{
		sourcePath: 'contracts/statoblast/WETH9.sol',
		message: "'transfer' is deprecated and scheduled for removal",
	},
	{
		sourcePath: 'contracts/statoblast/openOracle/OpenOracle.sol',
		message: 'Unnamed return variable can remain unassigned',
	},
	{
		sourcePath: 'contracts/trading/test/TradingProtocolMocks.sol',
		message: '"selfdestruct" has been deprecated',
	},
	{
		sourcePath: OPEN_ORACLE_UPSTREAM_PATH,
		message: 'Unnamed return variable can remain unassigned',
	},
]

const CompileError = funtypes.ReadonlyObject({
	severity: funtypes.String,
	formattedMessage: funtypes.String,
})

const AbiParameter: funtypes.Runtype<{
	readonly name?: string
	readonly type?: string
	readonly internalType?: string
	readonly indexed?: boolean
	readonly components?: readonly unknown[]
}> = funtypes.Lazy(() =>
	funtypes.ReadonlyPartial({
		name: funtypes.String,
		type: funtypes.String,
		internalType: funtypes.String,
		indexed: funtypes.Boolean,
		components: funtypes.ReadonlyArray(AbiParameter),
	}),
)

const AbiEntry = funtypes.ReadonlyPartial({
	type: funtypes.String,
	name: funtypes.String,
	stateMutability: funtypes.String,
	anonymous: funtypes.Boolean,
	inputs: funtypes.ReadonlyArray(AbiParameter),
	outputs: funtypes.ReadonlyArray(AbiParameter),
})

const ContractData = funtypes.ReadonlyPartial({
	abi: funtypes.ReadonlyArray(AbiEntry),
	evm: funtypes.ReadonlyPartial({
		bytecode: funtypes.ReadonlyPartial({
			object: funtypes.String,
			sourceMap: funtypes.String,
			immutableReferences: funtypes.Unknown,
			linkReferences: funtypes.Unknown,
		}),
		deployedBytecode: funtypes.ReadonlyPartial({
			object: funtypes.String,
			sourceMap: funtypes.String,
			immutableReferences: funtypes.Unknown,
			linkReferences: funtypes.Unknown,
		}),
	}),
	storageLayout: funtypes.Unknown,
})

const CompileResult = funtypes.ReadonlyObject({
	contracts: funtypes.Union(funtypes.Record(funtypes.String, funtypes.Record(funtypes.String, ContractData)), funtypes.Undefined),
	sources: funtypes.Union(funtypes.Unknown, funtypes.Undefined),
	errors: funtypes.Union(funtypes.ReadonlyArray(CompileError), funtypes.Undefined),
	compilerProfiles: funtypes.Union(funtypes.Unknown, funtypes.Undefined),
})

const HashCache = funtypes.ReadonlyPartial({
	hash: funtypes.String,
})

export const mainCompilerSettings = {
	viaIR: true,
	evmVersion: 'osaka',
	optimizer: {
		enabled: true,
		// The protocol favors deployability of the immutable coordination contracts.
		// Their lifecycle paths are infrequent compared with deployment, so the
		// size-oriented profile is the safer tradeoff as bounded claim accounting grows.
		runs: 0,
	},
	metadata: {
		// Deployment manifests already bind the compiler settings and complete
		// bytecode, so an appended metadata trailer adds size without adding trust.
		appendCBOR: false,
		bytecodeHash: 'none',
	},
	outputSelection: {
		'*': {
			'*': ['abi', 'evm.bytecode.object', 'evm.bytecode.sourceMap', 'evm.bytecode.immutableReferences', 'evm.bytecode.linkReferences', 'evm.deployedBytecode.object', 'evm.deployedBytecode.sourceMap', 'evm.deployedBytecode.immutableReferences', 'evm.deployedBytecode.linkReferences', 'storageLayout'],
		},
	},
}

export const openOracleCompilerSettings = {
	viaIR: true,
	optimizer: {
		enabled: true,
		runs: 190,
	},
	outputSelection: mainCompilerSettings.outputSelection,
	evmVersion: 'cancun',
}

type SolcCompiler = {
	compile(input: string): string
	version(): string
}

class CompilationError extends Error {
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

async function exists(filePath: string) {
	try {
		await fs.stat(filePath)
		return true
	} catch (error) {
		if (hasNodeErrorCode(error, 'ENOENT')) return false
		throw error
	}
}

function hasNodeErrorCode(error: unknown, code: string): boolean {
	return isObjectRecord(error) && error['code'] === code
}

function isObjectRecord(value: unknown): value is Record<string, unknown> {
	return typeof value === 'object' && value !== null
}

function normalizeSoliditySourceLineEndings(source: string): string {
	return source.replace(/\r\n?/g, '\n')
}

function isCompileError(value: unknown): value is { severity: string; formattedMessage: string } {
	return isObjectRecord(value) && typeof value['severity'] === 'string' && typeof value['formattedMessage'] === 'string'
}

function isAllowedImmutableContractWarning(formattedMessage: string): boolean {
	return allowedImmutableContractWarnings.some(({ sourcePath, message }) => formattedMessage.includes(message) && formattedMessage.includes(sourcePath))
}

function isFuntypesValidationError(error: unknown): error is Error {
	return error instanceof Error && error.name === 'ValidationError'
}

function getCompilerVersion(compiler: SolcCompiler): string {
	return compiler.version()
}

export function getMainCompilerVersion(): string {
	return getCompilerVersion(solc)
}

export function loadOpenOracleCompiler(): SolcCompiler {
	return openOracleSolc
}

async function computeContractHash(sourceFiles: Map<string, string>, openOracleCompiler: SolcCompiler): Promise<string> {
	const hasher = createHash('sha256')

	hasher.update(getCompilerVersion(solc))
	hasher.update('\n')
	hasher.update(getCompilerVersion(openOracleCompiler))
	hasher.update('\n')
	hasher.update(
		JSON.stringify({
			artifactMergeVersion: 4,
			settlementBookOutputPaths: [settlementBookSourcePath, settlementStateSourcePath],
			settlementBookSources: sourceFiles.has(settlementBookSourcePath) ? [...createSettlementBookCompilerSources(sourceFiles).keys()] : [],
			mainCompilerSettings,
			openOracleCompilerSettings,
			openOracleLocalPath: OPEN_ORACLE_LOCAL_PATH,
			openOracleLocalPrefix: OPEN_ORACLE_LOCAL_PREFIX,
			openOracleLocalVendorPrefix: OPEN_ORACLE_LOCAL_VENDOR_PREFIX,
			openOracleUpstreamPath: OPEN_ORACLE_UPSTREAM_PATH,
			openOracleUpstreamPrefix: OPEN_ORACLE_UPSTREAM_PREFIX,
			openOracleImportPrefix: OPEN_ORACLE_IMPORT_PREFIX,
			openOracleMainPassPragma: MAIN_COMPILER_PRAGMA,
		}),
	)
	hasher.update('\n')

	const sortedPaths = Array.from(sourceFiles.keys()).sort()
	for (const relativePath of sortedPaths) {
		hasher.update(relativePath)
		hasher.update('\n')
		hasher.update(sourceFiles.get(relativePath) ?? '')
		hasher.update('\n')
	}

	return hasher.digest('hex')
}

async function loadHashCache(): Promise<{ hash: string | undefined }> {
	try {
		if (await exists(HASH_CACHE_PATH)) {
			const data = await fs.readFile(HASH_CACHE_PATH, 'utf8')
			const parsed = HashCache.parse(JSON.parse(data))
			return { hash: parsed.hash }
		}
	} catch (error) {
		if (error instanceof SyntaxError || hasNodeErrorCode(error, 'ENOENT') || isFuntypesValidationError(error)) return { hash: undefined }
		throw error
	}

	return { hash: undefined }
}

async function saveHashCache(contractHash: string): Promise<void> {
	await fs.mkdir(path.dirname(HASH_CACHE_PATH), { recursive: true })
	await fs.writeFile(HASH_CACHE_PATH, JSON.stringify({ hash: contractHash, updated: Date.now() }))
}

const getAllFiles = async (dirPath: string, baseDir?: string, fileList: string[] = [], visited?: Set<string>): Promise<string[]> => {
	if (!baseDir) baseDir = await fs.realpath(dirPath)
	const visitedSet = visited ?? new Set<string>()
	const canonicalDir = await fs.realpath(dirPath)
	if (visitedSet.has(canonicalDir)) return fileList
	visitedSet.add(canonicalDir)

	const files = await fs.readdir(dirPath, { withFileTypes: true })
	for (const file of files) {
		const filePath = path.join(dirPath, file.name)

		let targetPath = filePath
		if (file.isSymbolicLink()) {
			targetPath = await fs.realpath(filePath)
		}

		const relative = path.relative(baseDir, targetPath)
		if (relative.startsWith('..') || path.isAbsolute(relative)) throw new Error(`Path traversal detected: ${filePath} resolves outside allowed directory`)

		if (file.isDirectory() || (file.isSymbolicLink() && (await fs.stat(targetPath)).isDirectory())) {
			await getAllFiles(targetPath, baseDir, fileList, visitedSet)
			continue
		}

		fileList.push(filePath)
	}

	return fileList
}

export async function loadContractSources(project: ContractProject | undefined = undefined): Promise<Map<string, string>> {
	const solidityRoot = path.join(directoryOfThisFile, '..')
	const files = (await getAllFiles(path.join(solidityRoot, 'contracts'))).filter(file => path.extname(file) === '.sol')
	const sources = new Map<string, string>()
	for (const file of files) {
		const relativePath = path.relative(solidityRoot, file).replace(/\\/g, '/')
		if (project === undefined || isContractProjectSource(relativePath, project)) sources.set(relativePath, normalizeSoliditySourceLineEndings(await fs.readFile(file, 'utf8')))
	}
	return sources
}

const copySolidityContractArtifact = async (contractLocation: string) => {
	const solidityContract = CompileResult.parse(JSON.parse(await fs.readFile(contractLocation, 'utf8')))
	if (!solidityContract.contracts) throw new Error('No contracts compiled')
	const contracts = Object.entries(solidityContract.contracts).flatMap(([filename, contract]) => {
		if (!isObjectRecord(contract)) throw new Error('missing contract')
		return Object.entries(contract).map(([contractName, contractData]) => ({
			contractName: `${filename
				.replace('contracts/', '')
				.replace(/-/g, '')
				.replace(/\//g, '_')
				.replace(/\\/g, '_')
				.replace(/\.sol$/, '')}_${contractName}`,
			contractData: {
				abi: isObjectRecord(contractData) ? contractData['abi'] : undefined,
				evm: isObjectRecord(contractData) ? contractData['evm'] : undefined,
			},
		}))
	})
	if (new Set(contracts.map(contract => contract.contractName)).size !== contracts.length) throw new Error('duplicated contract name!')
	const typescriptString = contracts.map(contract => `export const ${contract.contractName} = ${JSON.stringify(contract.contractData, null, 4)} as const`).join('\r\n\r\n')
	// Image builds copy only compiler inputs, so the generated types/ directory may not exist yet.
	await fs.mkdir(path.dirname(CONTRACT_PATH_APP), { recursive: true })
	await fs.writeFile(CONTRACT_PATH_APP, typescriptString)
}

function buildSourceObject(sources: Map<string, string>) {
	const sourceObject: { [key: string]: { content: string } } = {}
	for (const [sourcePath, content] of sources) {
		sourceObject[sourcePath] = { content }
	}
	return sourceObject
}

function addOpenOracleImportAliases(targetSources: Map<string, string>, sourceFiles: Map<string, string>) {
	for (const [sourcePath, content] of sourceFiles) {
		if (!sourcePath.startsWith(OPEN_ORACLE_LOCAL_VENDOR_PREFIX)) continue
		const aliasedPath = `${OPEN_ORACLE_IMPORT_PREFIX}${sourcePath.slice(OPEN_ORACLE_LOCAL_VENDOR_PREFIX.length)}`
		targetSources.set(aliasedPath, content)
	}
}

export function createMainCompilerSources(sourceFiles: Map<string, string>) {
	const mainSources = new Map(sourceFiles)
	// Keep imported compatibility contracts unchanged on disk. They participate in
	// the main build with its pinned compiler, just like OpenOracle's main-pass copy.
	for (const sourcePath of ['contracts/statoblast/WETH9.sol', 'contracts/statoblast/Multicall3.sol']) {
		const content = sourceFiles.get(sourcePath)
		if (content !== undefined) mainSources.set(sourcePath, content.replace('pragma solidity 0.8.35;', MAIN_COMPILER_PRAGMA))
	}
	const openOracleSource = sourceFiles.get(OPEN_ORACLE_LOCAL_PATH)
	if (openOracleSource === undefined) return mainSources
	if (!openOracleSource.includes(OPEN_ORACLE_EXACT_PRAGMA)) throw new Error(`Expected ${OPEN_ORACLE_LOCAL_PATH} to include ${OPEN_ORACLE_EXACT_PRAGMA}`)
	for (const [sourcePath, content] of sourceFiles) {
		if (!sourcePath.startsWith(OPEN_ORACLE_LOCAL_PREFIX) || !content.includes(OPEN_ORACLE_EXACT_PRAGMA)) continue
		mainSources.set(sourcePath, content.replace(OPEN_ORACLE_EXACT_PRAGMA, MAIN_COMPILER_PRAGMA))
	}
	addOpenOracleImportAliases(mainSources, sourceFiles)
	return mainSources
}

export const settlementBookSourcePath = 'contracts/statoblast/securityPool/settlement/SecurityPoolSettlementBook.sol'
export const settlementStateSourcePath = 'contracts/statoblast/securityPool/settlement/SecurityPoolSettlementState.sol'

export function createSettlementBookCompilerSources(sourceFiles: Map<string, string>) {
	const sources = createMainCompilerSources(sourceFiles)
	const rootSource = sources.get(settlementBookSourcePath)
	if (rootSource === undefined) throw new Error(`Missing ${settlementBookSourcePath}`)
	// Let the pinned Solidity compiler resolve imports, including aliases and cycles.
	// Unrelated files never enter this compilation unit or its AST id allocation.
	const parsed: unknown = JSON.parse(solc.compile(JSON.stringify({
		language: 'Solidity',
		sources: { [settlementBookSourcePath]: { content: rootSource } },
		settings: { outputSelection: { '*': { '': ['ast'] } } },
	}), { import: sourcePath => {
		const content = sources.get(sourcePath)
		return content === undefined ? { error: `Missing compiler source ${sourcePath}` } : { contents: content }
	} }))
	if (!isObjectRecord(parsed)) throw new Error('Invalid settlement source parser output')
	const errors = Array.isArray(parsed['errors']) ? parsed['errors'].filter(isCompileError).filter(error => error.severity === 'error') : []
	if (errors.length > 0) throw new CompilationError(errors.map(error => error.formattedMessage))
	if (!isObjectRecord(parsed['sources'])) throw new Error('Settlement compiler sources are missing')
	return new Map(Object.keys(parsed['sources']).sort().map(sourcePath => {
		const content = sources.get(sourcePath)
		if (content === undefined) throw new Error(`Missing compiler source ${sourcePath}`)
		return [sourcePath, content]
	}))
}

export function createOpenOracleCompilerSources(sourceFiles: Map<string, string>) {
	const openOracleSource = sourceFiles.get(OPEN_ORACLE_LOCAL_PATH)
	if (openOracleSource === undefined) throw new Error(`Missing ${OPEN_ORACLE_LOCAL_PATH}`)
	if (!openOracleSource.includes(OPEN_ORACLE_EXACT_PRAGMA)) throw new Error(`Expected ${OPEN_ORACLE_LOCAL_PATH} to include ${OPEN_ORACLE_EXACT_PRAGMA}`)
	const openOracleSources = new Map<string, string>([[OPEN_ORACLE_UPSTREAM_PATH, normalizeSoliditySourceLineEndings(openOracleSource)]])
	for (const [sourcePath, content] of sourceFiles) {
		if (sourcePath.startsWith(OPEN_ORACLE_LOCAL_VENDOR_PREFIX)) {
			const remappedPath = `${OPEN_ORACLE_IMPORT_PREFIX}${sourcePath.slice(OPEN_ORACLE_LOCAL_VENDOR_PREFIX.length)}`
			openOracleSources.set(remappedPath, normalizeSoliditySourceLineEndings(content))
			continue
		}
		if (sourcePath === OPEN_ORACLE_LOCAL_PATH || !sourcePath.startsWith(OPEN_ORACLE_LOCAL_PREFIX)) continue
		const remappedPath = `${OPEN_ORACLE_UPSTREAM_PREFIX}${sourcePath.slice(OPEN_ORACLE_LOCAL_PREFIX.length)}`
		openOracleSources.set(remappedPath, normalizeSoliditySourceLineEndings(content))
	}
	return openOracleSources
}

function compileSourceMap(label: string, compiler: SolcCompiler, sources: Map<string, string>, settings: Record<string, unknown>) {
	const input = {
		language: 'Solidity',
		sources: buildSourceObject(sources),
		settings,
	}

	console.time(`${label} compilation`)
	const output = compiler.compile(JSON.stringify(input))
	console.timeEnd(`${label} compilation`)

	const result = CompileResult.parse(JSON.parse(output))
	const diagnostics = Array.isArray(result.errors) ? result.errors : []
	const errors: string[] = []

	for (const diagnostic of diagnostics) {
		if (!isCompileError(diagnostic)) continue
		if (diagnostic.severity === 'error') errors.push(diagnostic.formattedMessage)
		if (diagnostic.severity === 'warning' && !isAllowedImmutableContractWarning(diagnostic.formattedMessage)) errors.push(diagnostic.formattedMessage)
	}

	if (errors.length > 0) throw new CompilationError(errors.map(error => `${label}: ${error}`))

	return result
}

function isTemporaryCompilerSourcePath(sourcePath: string) {
	return sourcePath === OPEN_ORACLE_UPSTREAM_PATH || sourcePath.startsWith(OPEN_ORACLE_IMPORT_PREFIX)
}

function isReplacedLocalOracleSourcePath(sourcePath: string) {
	return sourcePath.startsWith(OPEN_ORACLE_LOCAL_PREFIX)
}

function remapOpenOracleSourcePath(sourcePath: string): string | undefined {
	if (sourcePath === OPEN_ORACLE_UPSTREAM_PATH) return OPEN_ORACLE_LOCAL_PATH
	if (sourcePath.startsWith(OPEN_ORACLE_UPSTREAM_PREFIX)) return `${OPEN_ORACLE_LOCAL_PREFIX}${sourcePath.slice(OPEN_ORACLE_UPSTREAM_PREFIX.length)}`
	if (sourcePath.startsWith(OPEN_ORACLE_IMPORT_PREFIX)) return `${OPEN_ORACLE_LOCAL_VENDOR_PREFIX}${sourcePath.slice(OPEN_ORACLE_IMPORT_PREFIX.length)}`
	return undefined
}

function getNextCompilerSourceId(mainSources: unknown) {
	let maximumSourceId = -1
	if (!isObjectRecord(mainSources)) return 0
	for (const [sourcePath, sourceData] of Object.entries(mainSources)) {
		if (!isObjectRecord(sourceData) || typeof sourceData['id'] !== 'number') throw new Error(`Invalid source metadata for ${sourcePath}`)
		maximumSourceId = Math.max(maximumSourceId, sourceData['id'])
	}
	return maximumSourceId + 1
}

function remapCompilerSourceMap(sourceMap: string, sourceIdOffset: number) {
	return sourceMap
		.split(';')
		.map(segment => {
			const fields = segment.split(':')
			const sourceIdField = fields[2]
			if (sourceIdField === undefined || sourceIdField === '' || sourceIdField === '-1') return segment
			if (!/^[0-9]+$/.test(sourceIdField)) throw new Error(`Invalid Solidity source-map id ${sourceIdField}`)
			fields[2] = (Number.parseInt(sourceIdField, 10) + sourceIdOffset).toString()
			return fields.join(':')
		})
		.join(';')
}

function remapContractSourceMaps(contractData: unknown, sourceIdOffset: number) {
	if (!isObjectRecord(contractData)) throw new Error('Invalid compiler contract output')
	if (!isObjectRecord(contractData['evm'])) return contractData
	const evm = { ...contractData['evm'] }
	for (const sectionName of ['bytecode', 'deployedBytecode']) {
		const section = evm[sectionName]
		if (!isObjectRecord(section) || typeof section['sourceMap'] !== 'string') continue
		evm[sectionName] = { ...section, sourceMap: remapCompilerSourceMap(section['sourceMap'], sourceIdOffset) }
	}
	return { ...contractData, evm }
}

function mergeCompileSources(mainSources: unknown, openOracleSources: unknown, sourceIdOffset: number) {
	const mergedSources: Record<string, unknown> = {}

	if (isObjectRecord(mainSources)) {
		for (const [sourcePath, sourceData] of Object.entries(mainSources)) {
			if (!isObjectRecord(sourceData) || typeof sourceData['id'] !== 'number') throw new Error(`Invalid source metadata for ${sourcePath}`)
			if (sourcePath.startsWith(OPEN_ORACLE_IMPORT_PREFIX)) {
				const localSourcePath = remapOpenOracleSourcePath(sourcePath)
				if (localSourcePath === undefined) throw new Error(`Cannot remap main compiler source ${sourcePath}`)
				mergedSources[`${MAIN_COMPILER_PROFILE_PREFIX}${sourcePath}`] = { ...sourceData, sourcePath: localSourcePath }
				continue
			}
			mergedSources[sourcePath] = sourceData
		}
	}

	if (isObjectRecord(openOracleSources)) {
		for (const [sourcePath, sourceData] of Object.entries(openOracleSources)) {
			const remappedPath = remapOpenOracleSourcePath(sourcePath)
			if (remappedPath === undefined) throw new Error(`Cannot remap OpenOracle compiler source ${sourcePath}`)
			if (!isObjectRecord(sourceData) || typeof sourceData['id'] !== 'number') throw new Error(`Invalid OpenOracle source metadata for ${sourcePath}`)
			mergedSources[`${OPEN_ORACLE_COMPILER_PROFILE_PREFIX}${sourcePath}`] = { ...sourceData, id: sourceData['id'] + sourceIdOffset, sourcePath: remappedPath }
		}
	}

	return Object.keys(mergedSources).length > 0 ? mergedSources : undefined
}

function mergeCompileResults(mainResult: funtypes.Static<typeof CompileResult>, openOracleResult: funtypes.Static<typeof CompileResult>, openOracleCompiler: SolcCompiler) {
	const mergedContracts: Record<string, Record<string, unknown>> = {}
	const openOracleSourceIdOffset = getNextCompilerSourceId(mainResult.sources)

	if (mainResult.contracts) {
		for (const [sourcePath, contractFile] of Object.entries(mainResult.contracts)) {
			if (isTemporaryCompilerSourcePath(sourcePath) || isReplacedLocalOracleSourcePath(sourcePath)) continue
			if (!isObjectRecord(contractFile)) throw new Error(`Invalid contract output for ${sourcePath}`)
			mergedContracts[sourcePath] = contractFile
		}
	}

	if (openOracleResult.contracts) {
		for (const [sourcePath, contractFile] of Object.entries(openOracleResult.contracts)) {
			if (sourcePath.startsWith(OPEN_ORACLE_IMPORT_PREFIX)) continue
			const remappedPath = remapOpenOracleSourcePath(sourcePath)
			if (remappedPath === undefined) continue
			if (!isObjectRecord(contractFile)) throw new Error(`Invalid contract output for ${sourcePath}`)
			mergedContracts[remappedPath] = Object.fromEntries(Object.entries(contractFile).map(([contractName, contractData]) => [contractName, remapContractSourceMaps(contractData, openOracleSourceIdOffset)]))
		}
	}

	return {
		compilerProfiles: {
			main: { settings: mainCompilerSettings, version: getCompilerVersion(solc) },
			openOracle: { settings: openOracleCompilerSettings, version: getCompilerVersion(openOracleCompiler) },
		},
		contracts: mergedContracts,
		sources: mergeCompileSources(mainResult.sources, openOracleResult.sources, openOracleSourceIdOffset),
	}
}

function mergeSettlementBookResult(baseResult: funtypes.Static<typeof CompileResult>, settlementResult: funtypes.Static<typeof CompileResult>) {
	const offset = getNextCompilerSourceId(baseResult.sources)
	const contracts = { ...baseResult.contracts }
	// The book creates its writer in its constructor. Publish both from this same
	// unit so the standalone writer artifact matches the constructor's bytecode.
	for (const sourcePath of [settlementBookSourcePath, settlementStateSourcePath]) {
		const file = settlementResult.contracts?.[sourcePath]
		if (file === undefined) throw new Error(`Missing settlement output ${sourcePath}`)
		contracts[sourcePath] = Object.fromEntries(Object.entries(file).map(([name, data]) => [name, ContractData.parse(remapContractSourceMaps(data, offset))]))
	}
	const sources = isObjectRecord(baseResult.sources) ? { ...baseResult.sources } : {}
	if (!isObjectRecord(settlementResult.sources)) throw new Error('Missing settlement source metadata')
	for (const [sourcePath, data] of Object.entries(settlementResult.sources)) {
		if (!isObjectRecord(data) || typeof data['id'] !== 'number') throw new Error(`Invalid settlement source metadata ${sourcePath}`)
		sources[`compiler-profiles/settlement-book/${sourcePath}`] = { ...data, id: data['id'] + offset, sourcePath }
	}
	return CompileResult.parse({
		...baseResult,
		contracts,
		sources,
		compilerProfiles: {
			...(isObjectRecord(baseResult.compilerProfiles) ? baseResult.compilerProfiles : { main: { settings: mainCompilerSettings, version: getCompilerVersion(solc) } }),
			settlementBook: { settings: mainCompilerSettings, version: getCompilerVersion(solc) },
		},
	})
}

const compileContracts = async () => {
	console.log('Computing contract hash...')

	const sources = await loadContractSources(selectedProject)

	const openOracleCompiler = loadOpenOracleCompiler()
	const currentContractHash = await computeContractHash(sources, openOracleCompiler)
	const cache = await loadHashCache()
	let needsRecompilation = !(cache.hash === currentContractHash && (await exists(ARTIFACTS_JSON)))

	if (!needsRecompilation) {
		console.log('No changes detected in Solidity contracts. Skipping recompilation.')
		try {
			const artifactContent = await fs.readFile(ARTIFACTS_JSON, 'utf8')
			CompileResult.parse(JSON.parse(artifactContent))
		} catch (error) {
			if (!(error instanceof SyntaxError) && !hasNodeErrorCode(error, 'ENOENT') && !isFuntypesValidationError(error)) throw error
			console.log('Artifact file is missing, inaccessible, or corrupted, recompiling...')
			needsRecompilation = true
		}
	}

	if (needsRecompilation) {
		console.log('Changes detected or first run. Compiling Solidity contracts...')
		const mainSources = createMainCompilerSources(sources)
		const mainSettings = sources.has(OPEN_ORACLE_LOCAL_PATH)
			? {
					...mainCompilerSettings,
					outputSelection: Object.fromEntries([...mainSources.keys()].filter(sourcePath => !isTemporaryCompilerSourcePath(sourcePath) && !isReplacedLocalOracleSourcePath(sourcePath)).map(sourcePath => [sourcePath, mainCompilerSettings.outputSelection['*']])),
				}
			: mainCompilerSettings
		const mainCompiler = selectMainCompiler(solc)
		if (mainCompiler !== solc) console.log(`Using native solc from ${NATIVE_SOLC_PATH_VARIABLE}.`)
		const mainResult = compileSourceMap('main contracts', mainCompiler, mainSources, mainSettings)
		const oracleMergedResult = sources.has(OPEN_ORACLE_LOCAL_PATH) ? CompileResult.parse(mergeCompileResults(mainResult, compileSourceMap('OpenOracle', openOracleCompiler, createOpenOracleCompilerSources(sources), openOracleCompilerSettings), openOracleCompiler)) : mainResult

		const mergedResult = sources.has(settlementBookSourcePath) ? mergeSettlementBookResult(oracleMergedResult, compileSourceMap('settlement book', mainCompiler, createSettlementBookCompilerSources(sources), mainCompilerSettings)) : oracleMergedResult

		if (!(await exists(ARTIFACTS_DIR))) await fs.mkdir(ARTIFACTS_DIR, { recursive: true })
		await fs.writeFile(ARTIFACTS_JSON, JSON.stringify(mergedResult))
		await saveHashCache(currentContractHash)
		console.log('Compilation complete. Hash cache updated.')
	}

	if (selectedProject === undefined) {
		await copySolidityContractArtifact(ARTIFACTS_JSON)
		console.log('TypeScript artifact generated.')
	}
}

if (import.meta.main) {
	compileContracts().catch((error: unknown) => {
		if (error instanceof CompilationError) {
			console.error(error.toString())
		} else {
			console.error(error)
		}
		process.exit(1)
	})
}
