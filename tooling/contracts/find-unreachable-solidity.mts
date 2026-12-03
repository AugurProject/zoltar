import { execFileSync } from 'node:child_process'
import { promises as fs } from 'node:fs'
import * as path from 'node:path'
import { generatedArtifacts } from '../repo/generated-artifacts.ts'
import { repositoryRoot as projectRoot } from '../repo/root.mts'
import { type AnalyzedSource, analyzeSolidity, child, childList, createLocator, type Report, type SolcNode, text, type UnreachableFinding, walk } from './unreachable-ast.mts'
import { reportRedundantConditions, reportTautologicalComparison } from './unreachable-conditions.mts'
import { type Analyzer, type Completion, type Completions, NORMAL, reportAssemblyDeadCode, reportConstantOperands, sameCompletions, statementCompletions } from './unreachable-control-flow.mts'
import { findConstantParameters, reportDataflow } from './unreachable-dataflow.mts'
import { createNameSearch, type LineCoverage, lineCoverageFromLcov, type OffChainEvidence, reportNeverExecuted, reportOffChainEvidence } from './unreachable-evidence.mts'
import { collectDeclarations, collectImplementations, type Declaration, describeUnused, findLiveDeclarations, isNamedDelegate } from './unreachable-liveness.mts'
import { reportUnusedValues } from './unreachable-usage.mts'

const contractsRoot = path.join(projectRoot, 'solidity', 'contracts')
// Imported compatibility contracts are not owned here. They still count as users of owned code.
const notReportedFiles = new Set(['solidity/contracts/statoblast/Multicall3.sol', 'solidity/contracts/statoblast/WETH9.sol'])
const notReportedPrefixes = ['solidity/contracts/statoblast/openOracle/', 'solidity/contracts/vendor/']

function toProjectPath(filePath: string): string {
	return path.relative(projectRoot, filePath).replaceAll('\\', '/')
}

function isReported(projectPath: string): boolean {
	if (notReportedFiles.has(projectPath)) return false
	return !notReportedPrefixes.some(prefix => projectPath.startsWith(prefix))
}

/**
 * Finds, for each function, how a call to it ends when it never returns: every path reverts or halts. A call never
 * returns when no implementation it can dispatch to does. Exit sets are recomputed until none changes, since a callee
 * found to halt later can add exits to, or restore a normal return to, a caller classified earlier. Without
 * convergence every call is treated as returning.
 */
function findNeverReturning(declarations: ReadonlyMap<number, Declaration>, implementations: ReadonlyMap<number, readonly number[]>, base: Omit<Analyzer, 'exitsOfCall'>): Analyzer {
	const neverReturning = new Map<number, Completions>()
	const exitsOfCall = (id: number) => {
		const exits = new Set<Completion>()
		for (const candidate of implementations.get(id) ?? []) {
			const candidateExits = neverReturning.get(candidate)
			if (candidateExits === undefined) return undefined
			for (const exit of candidateExits) exits.add(exit)
		}
		return exits.size === 0 ? undefined : exits
	}
	const analyzer: Analyzer = { ...base, exitsOfCall }
	// A function with modifiers can complete without running its body, since a modifier may return before `_`.
	const candidates = [...declarations.values()].filter(declaration => declaration.kind === 'function' && child(declaration.node, 'body') !== undefined && !childList(declaration.node, 'modifiers').some(modifier => text(modifier, 'kind') !== 'baseConstructorSpecifier'))
	let stable = false
	for (let pass = 0; pass < candidates.length + 10 && !stable; pass += 1) {
		stable = true
		for (const declaration of candidates) {
			const body = child(declaration.node, 'body')
			const completions = body === undefined ? NORMAL : statementCompletions(body, analyzer)
			const exits = completions.has('normal') || completions.has('return') ? undefined : completions
			if (sameCompletions(neverReturning.get(declaration.id), exits)) continue
			stable = false
			if (exits === undefined) neverReturning.delete(declaration.id)
			else neverReturning.set(declaration.id, exits)
		}
	}
	if (!stable) neverReturning.clear()
	return analyzer
}

export type ScanOptions = {
	/** Files whose findings are reported; every file still counts as a user of code. */
	shouldReport?: (file: string) => boolean
	/** Files whose concrete contracts are deployment roots, so test harnesses can be kept from counting as users. */
	isDeployable?: (file: string) => boolean
	/** Contracts that run only through delegatecall; defaults to the `...Delegate` naming convention. */
	isDelegate?: (contract: Declaration) => boolean
	/** TypeScript name lookups for the never-deployed contract and unconsumed event checks, which are skipped without it. */
	offChain?: OffChainEvidence
	/** Line coverage for the never-executed check, which is skipped without it. */
	coverage?: LineCoverage
}

/** Finds code in solc-analyzed sources that can never execute, never runs under tests, or whose result is never used. */
export function findUnreachableCode(sources: readonly AnalyzedSource[], options: ScanOptions = {}): UnreachableFinding[] {
	const { shouldReport = () => true, isDeployable = () => true, isDelegate = isNamedDelegate } = options
	const findings: UnreachableFinding[] = []
	const locate = createLocator(sources)
	const lineOf = (node: SolcNode) => locate(node).line
	const report: Report = (node, kind, message) => findings.push({ ...locate(node), kind, message })
	const declarations = collectDeclarations(sources)
	const live = findLiveDeclarations(declarations, { isDeployable, isDelegate })
	const implementations = collectImplementations(declarations)

	const variables = new Map<number, SolcNode>()
	for (const { ast } of sources) {
		walk(ast, node => {
			const id = node.nodeType === 'VariableDeclaration' ? node['id'] : undefined
			if (typeof id === 'number') variables.set(id, node)
			return true
		})
	}
	const declaredConstant = (id: number) => {
		const variable = variables.get(id)
		return variable?.['constant'] === true ? child(variable, 'value') : undefined
	}
	const parameterConstants = findConstantParameters(sources, declarations, implementations, declaredConstant)
	const constantValue = (id: number) => parameterConstants.get(id) ?? declaredConstant(id)
	const silent = findNeverReturning(declarations, implementations, { constantValue, report: undefined, lineOf })
	const analyzer: Analyzer = { ...silent, report }
	const conditionContext = { analyzer: silent, report, variables }

	for (const { file, ast } of sources) {
		if (!shouldReport(file)) continue
		walk(ast, node => {
			if (node.nodeType === 'FunctionDefinition' || node.nodeType === 'ModifierDefinition') {
				const body = child(node, 'body')
				if (body !== undefined) {
					statementCompletions(body, analyzer)
					reportRedundantConditions(body, conditionContext)
				}
			}
			if (node.nodeType === 'InlineAssembly') reportAssemblyDeadCode(node, report)
			reportConstantOperands(node, analyzer)
			reportTautologicalComparison(node, report, constantValue)
			return true
		})
	}

	for (const declaration of declarations.values()) {
		if (live.has(declaration.id) || !shouldReport(declaration.file)) continue
		// Members of an unused contract are reported through the contract.
		const container = declaration.container === undefined ? undefined : declarations.get(declaration.container)
		if (container !== undefined && !live.has(container.id)) continue
		const unused = describeUnused(declaration, container !== undefined && isDelegate(container))
		if (unused !== undefined) findings.push({ ...locate(declaration.node), ...unused })
	}
	reportUnusedValues({ sources, declarations, live, variables, shouldReport, report })
	reportDataflow({ declarations, live, shouldReport, report, analyzer: silent, lineOf })
	const evidenceContext = { sources, declarations, live, shouldReport, report, lineOf }
	if (options.offChain !== undefined) reportOffChainEvidence(evidenceContext, options.offChain)
	if (options.coverage !== undefined) reportNeverExecuted(evidenceContext, options.coverage)

	return findings.sort((left, right) => left.file.localeCompare(right.file) || left.line - right.line || left.column - right.column)
}

/** Test harnesses and mocks live in `test` directories. */
function isTestSource(projectPath: string): boolean {
	return projectPath.split('/').includes('test')
}

type Arguments = { roots: string[]; json: boolean; production: boolean; coverage: string | undefined }

const defaultCoverageReport = path.join(projectRoot, 'solidity', 'coverage', 'lcov.info')

function parseArguments(argv: readonly string[]): Arguments {
	const roots: string[] = []
	let json = false
	let production = false
	let coverage: string | undefined
	for (const argument of argv) {
		if (argument === '--json') json = true
		else if (argument === '--production') production = true
		else if (argument === '--coverage') coverage = defaultCoverageReport
		else if (argument.startsWith('--coverage=')) coverage = path.resolve(argument.slice('--coverage='.length))
		else if (argument === '--help' || argument === '-h') {
			console.log(
				[
					'Usage: bun tooling/contracts/find-unreachable-solidity.mts [--json] [--production] [--coverage[=lcov.info]] [paths...]',
					'',
					'Analyzes solidity/contracts with solc and reports code that can never execute or is never used.',
					'  after-terminator    statements after return, revert, break, continue, or a call that never returns',
					'  constant-condition  branches, loop bodies, and operands guarded by true/false or a bool constant',
					'  unused-function     non-external functions no live code calls, and interface or abstract',
					'                      signatures no live code calls or implements',
					'  unused-modifier     modifiers no live function applies',
					'  unused-event        events no live code emits',
					'  unused-error        custom errors no live code raises',
					'  unused-type         structs, enums, and user-defined value types no live code uses',
					'  unused-contract     interfaces, libraries, and abstract contracts no live code uses',
					'  unused-variable     non-public state variables and file-level constants no live code uses',
					'  tautological-comparison  comparisons the operand type decides, such as unsigned >= 0',
					'  redundant-condition       conditions an earlier check on the same path already decides',
					'  write-only-variable       non-public state variables that are assigned but never read',
					'  unused-struct-field       fields never read, in structs that do not cross the ABI',
					'  unused-enum-value         values never named, in enums whose values only come from source',
					'  unused-import             imports that provide nothing the file uses',
					'  unused-assembly-function  Yul functions nothing calls (dead Yul statements use after-terminator)',
					'  dead-store                values assigned to value-typed locals or parameters that are never read',
					'  unused-parameter          named parameters a body (or its base constructor or modifier arguments) never uses',
					'  unassigned-return         named returns never assigned, so callers always get the default',
					'  modifier-skips-body       modifiers that never reach `_`, naming the functions they disable',
					'  undeployed-contract       concrete contracts no Solidity creates and no TypeScript names',
					'  unconsumed-event          emitted events no production TypeScript reads',
					'  never-executed            (with --coverage) live code the test suite never runs',
					'',
					'Delegatecall targets (contracts named ...Delegate) have no entry points of their own: their external',
					'functions are live only when a caller references them, so unrouted delegate functions are reported.',
					'Conditions fold named and numeric constants, the ranges earlier checks impose on integer locals, and',
					'parameters every caller passes the same constant for.',
					'',
					'Concrete contracts and their external entry points are live. Anything else is live only when live',
					'code refers to it through the declaration solc resolved, so code used only by dead code is dead.',
					'Paths inside solidity/contracts limit what is reported. Imported compatibility contracts and',
					'vendored code are never reported. Exits 1 when anything is found.',
					'--production ignores contracts in test directories, so code only test harnesses use is reported.',
					'--coverage reads an LCOV report (default solidity/coverage/lcov.info from bun run coverage:contracts:bytecode).',
					'Set ZOLTAR_SOLC_NATIVE_PATH to a matching native solc binary for faster analysis.',
				].join('\n'),
			)
			process.exit(0)
		} else roots.push(path.resolve(argument))
	}
	return { roots, json, production, coverage }
}

/** Tracked, hand-written TypeScript: generated outputs would name every contract and event. */
async function loadTypeScript(): Promise<{ all: string[]; production: string[] }> {
	const excluded = [...generatedArtifacts.map(artifact => `:(exclude,glob)${artifact.pattern}`), ':(exclude,glob)**/*.generated.ts']
	const output = execFileSync('git', ['ls-files', '-z', '--', '*.ts', '*.mts', '*.tsx', ...excluded], { cwd: projectRoot, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 })
	const all: string[] = []
	const production: string[] = []
	for (const file of output.split('\0')) {
		if (file === '') continue
		let source: string
		try {
			source = await fs.readFile(path.join(projectRoot, file), 'utf8')
		} catch (error) {
			// A tracked file deleted in the worktree but not yet staged is simply gone.
			if (error instanceof Error && 'code' in error && error.code === 'ENOENT') continue
			throw error
		}
		all.push(source)
		if (!/(?:^|\/)(?:tests?|testSupport)\/|\.test\.tsx?$/.test(file)) production.push(source)
	}
	return { all, production }
}

async function main(): Promise<void> {
	const { roots, json, production, coverage } = parseArguments(process.argv.slice(2))
	for (const root of roots) {
		if (root !== contractsRoot && !root.startsWith(`${contractsRoot}${path.sep}`)) throw new Error(`${root} is not inside ${contractsRoot}`)
		await fs.stat(root)
	}
	const requested = roots.map(toProjectPath)
	const isRequested = (file: string) => requested.length === 0 || requested.some(root => file === root || file.startsWith(`${root}/`))

	// The compile pipeline owns source loading and import aliasing, so the analysis sees what gets deployed.
	const { createMainCompilerSources, loadContractSources, loadMainCompiler } = await import('../../solidity/ts/compile.ts')
	const analyzed = analyzeSolidity(loadMainCompiler(), createMainCompilerSources(await loadContractSources())).map(source => ({ ...source, file: `solidity/${source.file}` }))
	const isOwnedRequest = (file: string) => file.startsWith('solidity/contracts/') && isRequested(file) && !(production && isTestSource(file))
	const typeScript = await loadTypeScript()
	const lineCoverage = coverage === undefined ? undefined : lineCoverageFromLcov(await fs.readFile(coverage, 'utf8'), projectRoot)
	if (lineCoverage !== undefined && !analyzed.some(source => lineCoverage.has(source.file))) throw new Error(`${coverage} covers none of the scanned Solidity files; regenerate it with bun run coverage:contracts:bytecode`)
	const findings = findUnreachableCode(analyzed, {
		shouldReport: file => isOwnedRequest(file) && isReported(file),
		isDeployable: file => !(production && isTestSource(file)),
		offChain: { isDeployedByName: createNameSearch(typeScript.all), isConsumedByName: createNameSearch(typeScript.production) },
		...(lineCoverage === undefined ? {} : { coverage: lineCoverage }),
	})
	const scanned = analyzed.filter(source => isOwnedRequest(source.file)).length
	if (json) console.log(JSON.stringify(findings, undefined, '\t'))
	else {
		for (const finding of findings) console.log(`${finding.file}:${finding.line}:${finding.column} [${finding.kind}] ${finding.message}`)
		console.log(findings.length === 0 ? `No unreachable code found in ${scanned} Solidity file(s).` : `\nFound ${findings.length} unreachable code finding(s) in ${scanned} Solidity file(s).`)
	}
	if (findings.length > 0) process.exitCode = 1
}

if (import.meta.main) await main()
