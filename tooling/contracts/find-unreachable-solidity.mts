import { execFileSync } from 'node:child_process'
import { promises as fs } from 'node:fs'
import * as path from 'node:path'
import { getChangedFiles } from '../repo/changed-files.mts'
import { generatedArtifacts } from '../repo/generated-artifacts.ts'
import { repositoryRoot as projectRoot } from '../repo/root.mts'
import { type AnalyzedSource, analyzeSolidity, child, childList, createLocator, createSourceText, type Report, type SolcNode, text, type UnreachableFinding, walk } from './unreachable-ast.mts'
import { referencedSelectors, reportIgnoredReturnValues, reportUncalledRestrictedFunctions } from './unreachable-callers.mts'
import { type ArgumentRanges, type CallFacts, reportCallerEstablishedChecks, reportIdenticalBranches, reportRedundantConditions, reportTautologicalComparison } from './unreachable-conditions.mts'
import { type Analyzer, type Completion, type Completions, type IntegerRange, NORMAL, reportAssemblyDeadCode, reportConstantOperands, sameCompletions, statementCompletions } from './unreachable-control-flow.mts'
import { directCallSites, findConstantParameters, findParameterRanges, reportConstantParameters, reportDataflow } from './unreachable-dataflow.mts'
import { type Deployments, findConstructorConstants, findImmutableConstants } from './unreachable-deployments.mts'
import { reportExhaustedEnumChains } from './unreachable-enums.mts'
import { type BranchCoverage, branchCoverageFromLcov, createNameSearch, createReadSearch, type LineCoverage, lineCoverageFromLcov, type OffChainEvidence, reportConstantTestReads, reportNeverExecuted, reportOffChainEvidence, reportOneWayBranches, reportUntestedReverts } from './unreachable-evidence.mts'
import { collectDeclarations, collectImplementations, type Declaration, describeUnused, findLiveDeclarations, isNamedDelegate } from './unreachable-liveness.mts'
import { applyBaseline, type Baseline, githubAnnotations, readBaseline, sarifReport, writeBaseline } from './unreachable-output.mts'
import { analyzeState, reportConstantState, reportStateValueConditions, type StateAnalysis } from './unreachable-state.mts'
import { reportUncalledEntryPoints } from './unreachable-entrypoints.mts'
import { reportFixedLoops } from './unreachable-loops.mts'
import { reportMutability } from './unreachable-mutability.mts'
import { reportCheckedArithmeticGuards } from './unreachable-overflow.mts'
import { reportOverwrittenStorage } from './unreachable-storage.mts'
import { findReachableStates } from './unreachable-transitions.mts'
import { dispatchTargets, findConstantReturns, reportConstantReturns } from './unreachable-summaries.mts'
import { collectOpaqueTypes, reportUnusedValues } from './unreachable-usage.mts'
import { findValueFreeCode, reportValueFreeReads } from './unreachable-value.mts'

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
	/** Conditional-jump outcomes for the one-way branch check, which also needs line coverage. */
	branches?: BranchCoverage
	/**
	 * Files whose code only this repository deploys, so a call through an interface they declare can only reach the
	 * implementations they hold. Defaults to none, so interface calls are never folded.
	 */
	isOwnedProduction?: (file: string) => boolean
	/** Test harnesses and mocks, held to looser entry-point and mutability checks; defaults to none. */
	isTestFile?: (file: string) => boolean
	/**
	 * Deployments outside Solidity, with their constructor arguments, taken as the only ones of the contracts they deploy,
	 * so values all of them and every Solidity creation pass fold.
	 */
	deployments?: Deployments
	/** Whether any TypeScript test mentions a revert message, for the untested-revert check, which is skipped without it. */
	isMentionedInTests?: (message: string) => boolean
}

/**
 * Runs the condition analysis over every function and modifier to learn the ranges callers keep parameters within,
 * repeating while a newly found range narrows another call's arguments.
 */
function findCallerRanges(
	sources: readonly AnalyzedSource[],
	declarations: ReadonlyMap<number, Declaration>,
	sites: ReadonlyMap<number, readonly SolcNode[]>,
	context: { analyzer: Analyzer; variables: ReadonlyMap<number, SolcNode>; modifierDefinition: (id: number) => SolcNode | undefined },
): { parameterRanges: Map<number, IntegerRange>; callFacts: Map<SolcNode, CallFacts> } {
	let parameterRanges = new Map<number, IntegerRange>()
	const callFacts = new Map<SolcNode, CallFacts>()
	for (let round = 0; round < 4; round += 1) {
		const recorded = new Map<SolcNode, ArgumentRanges>()
		callFacts.clear()
		const recordCall = (call: SolcNode, ranges: ArgumentRanges, facts: CallFacts) => {
			recorded.set(call, ranges)
			callFacts.set(call, facts)
		}
		const conditionContext = { ...context, report: () => undefined, parameterRanges, recordCall }
		for (const { ast } of sources) {
			walk(ast, node => {
				if (node.nodeType === 'FunctionDefinition' || node.nodeType === 'ModifierDefinition') reportRedundantConditions(node, conditionContext)
				return true
			})
		}
		const next = findParameterRanges(declarations, sites, recorded)
		const same = next.size === parameterRanges.size && [...next].every(([id, range]) => parameterRanges.get(id)?.minimum === range.minimum && parameterRanges.get(id)?.maximum === range.maximum)
		parameterRanges = next
		if (same) break
	}
	return { parameterRanges, callFacts }
}

/** Runs the state analysis twice, so writes of state found constant in the first round fold in the second. */
function analyzeStateConstants(sources: readonly AnalyzedSource[], declarations: ReadonlyMap<number, Declaration>, variables: ReadonlyMap<number, SolcNode>): { state: StateAnalysis; lookup: (id: number) => SolcNode | undefined } {
	const known = new Map<number, SolcNode>()
	const lookup = (id: number) => {
		const variable = variables.get(id)
		return variable?.['constant'] === true ? child(variable, 'value') : known.get(id)
	}
	const opaque = collectOpaqueTypes({ sources, declarations, variables })
	let state = analyzeState(sources, declarations, variables, opaque, lookup)
	for (let round = 0; round < 2; round += 1) {
		known.clear()
		for (const [id, value] of [...state.defaults, ...state.locals]) known.set(id, value)
		state = analyzeState(sources, declarations, variables, opaque, lookup)
	}
	known.clear()
	for (const [id, value] of [...state.defaults, ...state.locals]) known.set(id, value)
	return { state, lookup }
}

/** Finds code in solc-analyzed sources that can never execute, never runs under tests, or whose result is never used. */
export function findUnreachableCode(sources: readonly AnalyzedSource[], options: ScanOptions = {}): UnreachableFinding[] {
	const { shouldReport = () => true, isDeployable = () => true, isDelegate = isNamedDelegate } = options
	const findings: UnreachableFinding[] = []
	const locate = createLocator(sources)
	const lineOf = (node: SolcNode) => locate(node).line
	// Two checks can reach the same conclusion about one node, such as a condition every caller decides.
	const reported = new Set<string>()
	const report: Report = (node, kind, message) => {
		const key = `${node.src}\u0000${kind}`
		if (reported.has(key)) return
		reported.add(key)
		findings.push({ ...locate(node), kind, message })
	}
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
	const { state, lookup: declaredConstant } = analyzeStateConstants(sources, declarations, variables)
	const sites = directCallSites(sources, declarations, implementations)
	const parameterConstants = findConstantParameters(declarations, sites, declaredConstant)
	const callerConstant = (id: number) => parameterConstants.get(id) ?? declaredConstant(id)
	const constructorConstants = findConstructorConstants(sources, declarations, options.deployments ?? new Map(), callerConstant, options.offChain?.isConsumedByName)
	const createdConstant = (id: number) => constructorConstants.get(id) ?? callerConstant(id)
	const immutableConstants = findImmutableConstants(sources, declarations, variables, createdConstant)
	const baseConstant = (id: number) => immutableConstants.get(id) ?? createdConstant(id)
	const targets = dispatchTargets(declarations, implementations, options.isOwnedProduction ?? (() => false))
	const preliminary = findNeverReturning(declarations, targets, { constantValue: baseConstant, report: undefined, lineOf })
	const returns = findConstantReturns(declarations, targets, baseConstant, lookup => ({ ...preliminary, constantValue: lookup }))
	const constantValue = (id: number) => baseConstant(id) ?? returns.get(id)
	const silent = findNeverReturning(declarations, targets, { constantValue, report: undefined, lineOf })
	const analyzer: Analyzer = { ...silent, report }
	const modifierDefinition = (id: number) => {
		const declaration = declarations.get(id)
		return declaration?.kind === 'modifier' ? declaration.node : undefined
	}
	const { parameterRanges, callFacts } = findCallerRanges(sources, declarations, sites, { analyzer: silent, variables, modifierDefinition })
	const conditionContext = { analyzer: silent, report, variables, parameterRanges, modifierDefinition }

	for (const { file, ast } of sources) {
		if (!shouldReport(file)) continue
		walk(ast, node => {
			if (node.nodeType === 'FunctionDefinition' || node.nodeType === 'ModifierDefinition') {
				const body = child(node, 'body')
				if (body !== undefined) statementCompletions(body, analyzer)
				reportRedundantConditions(node, conditionContext)
			}
			if (node.nodeType === 'InlineAssembly') reportAssemblyDeadCode(node, report)
			reportIdenticalBranches(node, report)
			reportFixedLoops(node, report, silent)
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
	reportConstantParameters({ declarations, live, shouldReport, report }, sites, parameterConstants, constantValue)
	reportValueFreeReads({ declarations, live, shouldReport, report }, findValueFreeCode(sources, declarations))
	reportCheckedArithmeticGuards({ sources, variables, locals: state.locals, shouldReport, report })
	reportConstantState({ declarations, live, shouldReport, report }, state)
	const reachable = findReachableStates({ sources, variables, shouldReport, report, constantValue, analyzer: silent }, state)
	reportStateValueConditions({ sources, variables, shouldReport, report, constantValue }, state, reachable)
	reportExhaustedEnumChains({ sources, shouldReport, report, constantValue }, state, reachable)
	reportCallerEstablishedChecks(declarations, sites, callFacts, (node, kind, message) => {
		if (shouldReport(locate(node).file)) report(node, kind, message)
	})
	const isTestFile = options.isTestFile ?? (() => false)
	reportMutability({ declarations, live, shouldReport, report, isDelegate, isTestFile }, state)
	reportOverwrittenStorage({ declarations, live, variables, shouldReport, report, lineOf })
	reportConstantReturns({ declarations, live, shouldReport, report }, returns)
	const callerContext = { sources, declarations, live, variables, isDeployable, shouldReport, report, analyzer: silent, sourceText: createSourceText(sources) }
	reportUncalledRestrictedFunctions(callerContext)
	reportIgnoredReturnValues(callerContext, options.offChain?.isDeployedByName)
	if (options.offChain !== undefined) {
		const { isConsumedByName, isDeployedByName } = options.offChain
		reportUncalledEntryPoints({ declarations, live, shouldReport, report, isDelegate, selectors: referencedSelectors(callerContext), isCalledByName: isConsumedByName, isNamedAnywhere: isDeployedByName, isTestFile })
	}
	const evidenceContext = { sources, declarations, live, shouldReport, report, lineOf }
	if (options.offChain !== undefined) {
		reportOffChainEvidence(evidenceContext, options.offChain)
		reportConstantTestReads(evidenceContext, new Set([...state.defaults.keys()].filter(id => declarations.get(id)?.kind === 'variable')), options.offChain)
	}
	if (options.isMentionedInTests !== undefined) reportUntestedReverts(evidenceContext, options.isMentionedInTests, isTestFile)
	if (options.coverage !== undefined) reportNeverExecuted(evidenceContext, options.coverage)
	if (options.coverage !== undefined && options.branches !== undefined) reportOneWayBranches(evidenceContext, options.branches, options.coverage, silent)

	return findings.sort((left, right) => left.file.localeCompare(right.file) || left.line - right.line || left.column - right.column)
}

/** Test harnesses and mocks live in `test` directories. */
function isTestSource(projectPath: string): boolean {
	return projectPath.split('/').includes('test')
}

type Arguments = { roots: string[]; json: boolean; production: boolean; coverage: string | undefined; baseline: string | undefined; writeBaseline: string | undefined; changed: boolean; sarif: string | undefined; revertEvidence: boolean; deploymentPlans: boolean }

const defaultCoverageReport = path.join(projectRoot, 'solidity', 'coverage', 'lcov.info')

const usage = [
	'Usage: bun tooling/contracts/find-unreachable-solidity.mts [options] [paths...]',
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
	'  tautological-comparison  comparisons the operand type decides, such as unsigned >= 0, and overflow guards',
	'                            checked arithmetic decides, such as a + b >= a',
	'  redundant-condition       conditions an earlier check on the same path (including a modifier, checked',
	'                            subtraction or division, and earlier operands of && and ||), or every caller,',
	'                            already decides, and leading checks every caller already made before the call',
	'  state-value-condition     comparisons of state with a constant that every value the state is ever assigned decides',
	'  constant-return           internal functions that always return the same constant',
	'  unreachable-state         writes to state whose guards need a value the state never reaches from its start',
	'  fixed-loop                for loops whose constant bounds run the body never or at most once',
	'  could-be-immutable        state only assigned during construction (or only by a constant initializer)',
	'  identical-branches        if/else branches or conditional operands that are the same',
	'  write-only-variable       non-public state variables that are assigned but never read',
	'  never-assigned-variable   state variables only ever set to their default, so every read returns it',
	'  unused-struct-field       fields never read, in structs that do not cross the ABI',
	'  constant-struct-field     fields only ever set to their default, in structs that do not cross the ABI',
	'  unused-enum-value         values never named, in enums whose values only come from source',
	'  unused-import             imports that provide nothing the file uses',
	'  unused-assembly-function  Yul functions nothing calls (dead Yul statements use after-terminator)',
	'  dead-store                values assigned to value-typed locals or parameters that are never read, and',
	'                            state variable writes the next statements overwrite before anything reads them',
	'  unused-parameter          named parameters a body (or its base constructor or modifier arguments) never uses',
	'  unassigned-return         named returns never assigned, so callers always get the default',
	'  ignored-return-value      return values every caller discards: of internal functions, and of external or',
	'                            public ones only Solidity calls and no TypeScript names',
	'  constant-parameter        internal function parameters every one of several callers passes the same constant for',
	'  non-payable-value         msg.value read in internal functions only non-payable code reaches, so always 0',
	'  exhausted-enum            else-if links always true, and else branches never run, once earlier links handle',
	'                            every value the tested enum or state can hold',
	'  modifier-skips-body       modifiers that never reach `_`, naming the functions they disable',
	'  uncalled-restricted-function  functions only a fixed contract may call (msg.sender checks), which no Solidity calls',
	'  undeployed-contract       concrete contracts no Solidity creates and no TypeScript names',
	'  uncalled-entry-point      external functions no Solidity calls and no production TypeScript names (in test',
	'                            harnesses: no TypeScript at all)',
	'  unconsumed-event          emitted events no production TypeScript reads',
	'  constant-test-read        never-assigned public state that TypeScript tests still read and assert on',
	'  never-executed            (with --coverage) live code the test suite never runs',
	'  one-way-branch            (with --coverage) if conditions always true and checks that never fail under tests',
	'  untested-revert           (with --revert-evidence) revert messages no TypeScript test mentions',
	'',
	'Delegatecall targets (contracts named ...Delegate) have no entry points of their own: their external',
	'functions are live only when a caller references them, so unrouted delegate functions are reported.',
	'Conditions fold named and numeric constants, state nothing assigns, locals that keep their initializer, the',
	'ranges earlier checks impose on integer locals, the constants and ranges every caller passes, and calls to',
	'functions that always return one constant. Calls through an interface fold only when every implementation',
	'is production code in this repository. Constructor parameters fold when every creation passes the same',
	'integer or boolean through Solidity `new` and base constructor arguments; contracts production TypeScript names',
	'may be deployed with anything. With --deployment-plans, the Zoltar and Statoblast deployment plans count as the',
	'only deployments outside Solidity of the contracts they deploy. Immutables fold when every construction gives',
	'them one value and no code running during construction reads them.',
	'',
	'Concrete contracts and their external entry points are live. Anything else is live only when live',
	'code refers to it through the declaration solc resolved, so code used only by dead code is dead.',
	'Paths inside solidity/contracts limit what is reported. Imported compatibility contracts and',
	'vendored code are never reported. Exits 1 when anything new is found.',
	'',
	'Options:',
	'  --json                 print findings as JSON',
	'  --production           ignore contracts in test directories, so code only test harnesses use is reported',
	'  --coverage[=lcov.info] also read an LCOV report (default solidity/coverage/lcov.info from',
	'                         bun run coverage:contracts:bytecode); its BRDA records drive one-way-branch',
	'  --changed              report only files changed since the merge base with main, including uncommitted work',
	'  --baseline=file        accept the findings listed in file; only others fail, and entries that no longer',
	'                         occur are listed so the file can be refreshed',
	'  --write-baseline=file  write the current findings to file as a baseline and exit 0',
	'  --sarif=file           also write the findings as SARIF 2.1.0',
	'  --revert-evidence      also report revert messages no TypeScript test mentions',
	'  --deployment-plans     also fold the constructor arguments the Sepolia and mainnet Zoltar and Statoblast',
	'                         deployment plans pass, assuming nothing else deploys those contracts',
	'Under GitHub Actions, failing findings are also printed as annotations on their lines.',
	'Set ZOLTAR_SOLC_NATIVE_PATH to a matching native solc binary for faster analysis.',
].join('\n')

function parseArguments(argv: readonly string[]): Arguments {
	const parsed: Arguments = { roots: [], json: false, production: false, coverage: undefined, baseline: undefined, writeBaseline: undefined, changed: false, sarif: undefined, revertEvidence: false, deploymentPlans: false }
	const value = (argument: string, option: string) => (argument.startsWith(`${option}=`) ? path.resolve(argument.slice(option.length + 1)) : undefined)
	for (const argument of argv) {
		if (argument === '--json') parsed.json = true
		else if (argument === '--production') parsed.production = true
		else if (argument === '--changed') parsed.changed = true
		else if (argument === '--revert-evidence') parsed.revertEvidence = true
		else if (argument === '--deployment-plans') parsed.deploymentPlans = true
		else if (argument === '--coverage') parsed.coverage = defaultCoverageReport
		else if (argument.startsWith('--coverage=')) parsed.coverage = value(argument, '--coverage')
		else if (argument.startsWith('--baseline=')) parsed.baseline = value(argument, '--baseline')
		else if (argument.startsWith('--write-baseline=')) parsed.writeBaseline = value(argument, '--write-baseline')
		else if (argument.startsWith('--sarif=')) parsed.sarif = value(argument, '--sarif')
		else if (argument === '--help' || argument === '-h') {
			console.log(usage)
			process.exit(0)
		} else if (argument.startsWith('-')) throw new Error(`Unknown option ${argument}; see --help`)
		else parsed.roots.push(path.resolve(argument))
	}
	return parsed
}

type TypeScriptFile = { file: string; source: string }

/** Tracked, hand-written TypeScript: generated outputs would name every contract and event. */
async function loadTypeScript(): Promise<{ all: TypeScriptFile[]; production: TypeScriptFile[]; tests: TypeScriptFile[] }> {
	const excluded = [...generatedArtifacts.map(artifact => `:(exclude,glob)${artifact.pattern}`), ':(exclude,glob)**/*.generated.ts']
	const output = execFileSync('git', ['ls-files', '-z', '--', '*.ts', '*.mts', '*.tsx', ...excluded], { cwd: projectRoot, encoding: 'utf8', maxBuffer: 64 * 1024 * 1024 })
	const all: TypeScriptFile[] = []
	for (const file of output.split('\0')) {
		if (file === '') continue
		try {
			all.push({ file, source: await fs.readFile(path.join(projectRoot, file), 'utf8') })
		} catch (error) {
			// A tracked file deleted in the worktree but not yet staged is simply gone.
			if (error instanceof Error && 'code' in error && error.code === 'ENOENT') continue
			throw error
		}
	}
	const isTest = (file: string) => /(?:^|\/)(?:tests?|testSupport)\/|\.test\.tsx?$/.test(file)
	return { all, production: all.filter(entry => !isTest(entry.file)), tests: all.filter(entry => isTest(entry.file)) }
}

function changedSolidityFiles(): Set<string> {
	return new Set(getChangedFiles().filter(file => file.endsWith('.sol')))
}

async function main(): Promise<void> {
	const options = parseArguments(process.argv.slice(2))
	for (const root of options.roots) {
		if (root !== contractsRoot && !root.startsWith(`${contractsRoot}${path.sep}`)) throw new Error(`${root} is not inside ${contractsRoot}`)
		await fs.stat(root)
	}
	// A baseline written from a filtered run would silently drop the accepted findings of every file it skipped.
	if (options.writeBaseline !== undefined && (options.roots.length > 0 || options.changed || options.production || options.revertEvidence || options.deploymentPlans))
		throw new Error('--write-baseline needs a full scan without evidence options: drop paths, --changed, --production, --revert-evidence, and --deployment-plans')
	const requested = options.roots.map(toProjectPath)
	const changed = options.changed ? changedSolidityFiles() : undefined
	const isRequested = (file: string) => (requested.length === 0 || requested.some(root => file === root || file.startsWith(`${root}/`))) && (changed === undefined || changed.has(file))

	// The compile pipeline owns source loading and import aliasing, so the analysis sees what gets deployed.
	const { createMainCompilerSources, loadContractSources, loadMainCompiler } = await import('../../solidity/ts/compile.ts')
	const analyzed = analyzeSolidity(loadMainCompiler(), createMainCompilerSources(await loadContractSources())).map(source => ({ ...source, file: `solidity/${source.file}` }))
	const isOwnedRequest = (file: string) => file.startsWith('solidity/contracts/') && isRequested(file) && !(options.production && isTestSource(file))
	const typeScript = await loadTypeScript()
	const contracts: { file: string; name: string }[] = []
	for (const { file, ast } of analyzed) for (const node of childList(ast, 'nodes')) if (node.nodeType === 'ContractDefinition') contracts.push({ file, name: text(node, 'name') ?? '' })
	const { captureDeployments } = await import('./unreachable-deployment-plan.mts')
	const deployments = options.deploymentPlans ? await captureDeployments(contracts) : undefined
	const testSources = typeScript.tests.map(entry => entry.source)
	const report = options.coverage === undefined ? undefined : await fs.readFile(options.coverage, 'utf8')
	const lineCoverage = report === undefined ? undefined : lineCoverageFromLcov(report, projectRoot)
	if (lineCoverage !== undefined && !analyzed.some(source => lineCoverage.has(source.file))) throw new Error(`${options.coverage ?? ''} covers none of the scanned Solidity files; regenerate it with bun run coverage:contracts:bytecode`)
	const findings = findUnreachableCode(analyzed, {
		shouldReport: file => isOwnedRequest(file) && isReported(file),
		isTestFile: isTestSource,
		isOwnedProduction: file => file.startsWith('solidity/contracts/') && isReported(file) && !isTestSource(file),
		...(deployments === undefined ? {} : { deployments }),
		...(options.revertEvidence ? { isMentionedInTests: (message: string) => testSources.some(source => source.includes(message)) } : {}),
		isDeployable: file => !(options.production && isTestSource(file)),
		offChain: {
			isDeployedByName: createNameSearch(typeScript.all.map(entry => entry.source)),
			isConsumedByName: createNameSearch(typeScript.production.map(entry => entry.source)),
			testReadsOf: createReadSearch(typeScript.tests),
		},
		...(lineCoverage === undefined ? {} : { coverage: lineCoverage }),
		...(report === undefined ? {} : { branches: branchCoverageFromLcov(report, projectRoot) }),
	})
	if (options.writeBaseline !== undefined) {
		await writeBaseline(options.writeBaseline, findings)
		console.log(`Wrote ${findings.length} finding(s) to ${toProjectPath(options.writeBaseline)}.`)
		return
	}
	const baseline: Baseline = options.baseline === undefined ? [] : await readBaseline(options.baseline)
	const { fresh, stale } = applyBaseline(findings, baseline)
	// Under --changed or path filters, baseline entries for files not scanned are not stale.
	const staleScanned = stale.filter(entry => isOwnedRequest(entry.file))
	if (options.sarif !== undefined) await fs.writeFile(options.sarif, sarifReport(fresh))
	const scanned = analyzed.filter(source => isOwnedRequest(source.file)).length
	if (options.json) console.log(JSON.stringify(fresh, undefined, '\t'))
	else {
		for (const finding of fresh) console.log(`${finding.file}:${finding.line}:${finding.column} [${finding.kind}] ${finding.message}`)
		const accepted = findings.length - fresh.length
		const acceptedNote = accepted === 0 ? '' : ` (${accepted} more accepted by the baseline)`
		console.log(fresh.length === 0 ? `No new unreachable code found in ${scanned} Solidity file(s)${acceptedNote}.` : `\nFound ${fresh.length} unreachable code finding(s) in ${scanned} Solidity file(s)${acceptedNote}.`)
		for (const entry of staleScanned) console.log(`Baseline entry no longer occurs; remove it or rerun with --write-baseline: ${entry.file} [${entry.kind}] ${entry.message}`)
	}
	if (process.env['GITHUB_ACTIONS'] === 'true') for (const annotation of githubAnnotations(fresh)) console.log(annotation)
	if (fresh.length > 0) process.exitCode = 1
}

if (import.meta.main) await main()
