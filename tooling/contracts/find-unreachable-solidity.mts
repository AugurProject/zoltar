import { promises as fs } from 'node:fs'
import * as path from 'node:path'
import { repositoryRoot as projectRoot } from '../repo/root.mts'
import { type AnalyzedSource, analyzeSolidity, child, childList, createLocator, type Report, type SolcNode, text, type UnreachableFinding, walk } from './unreachable-ast.mts'
import { reportRedundantConditions, reportTautologicalComparison } from './unreachable-conditions.mts'
import { type Analyzer, type Completion, type Completions, NORMAL, reportAssemblyDeadCode, reportConstantOperands, sameCompletions, statementCompletions } from './unreachable-control-flow.mts'
import { collectDeclarations, collectImplementations, type Declaration, describeUnused, findLiveDeclarations } from './unreachable-liveness.mts'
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
function findNeverReturning(declarations: ReadonlyMap<number, Declaration>, base: Omit<Analyzer, 'exitsOfCall'>): Analyzer {
	const implementations = collectImplementations(declarations)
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

/**
 * Finds code in solc-analyzed sources that can never execute or whose result is never used, reporting only files
 * `shouldReport` accepts. Concrete contracts are deployment roots only in files `isDeployable` accepts, so test
 * harnesses can be kept from counting as users.
 */
export function findUnreachableCode(sources: readonly AnalyzedSource[], shouldReport: (file: string) => boolean = () => true, isDeployable: (file: string) => boolean = () => true): UnreachableFinding[] {
	const findings: UnreachableFinding[] = []
	const locate = createLocator(sources)
	const report: Report = (node, kind, message) => findings.push({ ...locate(node), kind, message })
	const declarations = collectDeclarations(sources)
	const live = findLiveDeclarations(declarations, isDeployable)

	const variables = new Map<number, SolcNode>()
	for (const { ast } of sources) {
		walk(ast, node => {
			const id = node.nodeType === 'VariableDeclaration' ? node['id'] : undefined
			if (typeof id === 'number') variables.set(id, node)
			return true
		})
	}
	const constantValue = (id: number) => {
		const variable = variables.get(id)
		return variable?.['constant'] === true ? child(variable, 'value') : undefined
	}
	const silent = findNeverReturning(declarations, { constantValue, report: undefined, lineOf: node => locate(node).line })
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
			reportTautologicalComparison(node, report)
			return true
		})
	}

	for (const declaration of declarations.values()) {
		if (live.has(declaration.id) || !shouldReport(declaration.file)) continue
		// Members of an unused contract are reported through the contract.
		if (declaration.container !== undefined && !live.has(declaration.container)) continue
		const unused = describeUnused(declaration)
		if (unused !== undefined) findings.push({ ...locate(declaration.node), ...unused })
	}
	reportUnusedValues({ sources, declarations, live, variables, shouldReport, report })

	return findings.sort((left, right) => left.file.localeCompare(right.file) || left.line - right.line || left.column - right.column)
}

/** Test harnesses and mocks live in `test` directories. */
function isTestSource(projectPath: string): boolean {
	return projectPath.split('/').includes('test')
}

function parseArguments(argv: readonly string[]): { roots: string[]; json: boolean; production: boolean } {
	const roots: string[] = []
	let json = false
	let production = false
	for (const argument of argv) {
		if (argument === '--json') json = true
		else if (argument === '--production') production = true
		else if (argument === '--help' || argument === '-h') {
			console.log(
				[
					'Usage: bun tooling/contracts/find-unreachable-solidity.mts [--json] [--production] [paths...]',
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
					'',
					'Concrete contracts and their external entry points are live. Anything else is live only when live',
					'code refers to it through the declaration solc resolved, so code used only by dead code is dead.',
					'Paths inside solidity/contracts limit what is reported. Imported compatibility contracts and',
					'vendored code are never reported. Exits 1 when anything is found.',
					'--production ignores contracts in test directories, so code only test harnesses use is reported.',
					'Set ZOLTAR_SOLC_NATIVE_PATH to a matching native solc binary for faster analysis.',
				].join('\n'),
			)
			process.exit(0)
		} else roots.push(path.resolve(argument))
	}
	return { roots, json, production }
}

async function main(): Promise<void> {
	const { roots, json, production } = parseArguments(process.argv.slice(2))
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
	const findings = findUnreachableCode(
		analyzed,
		file => isOwnedRequest(file) && isReported(file),
		file => !(production && isTestSource(file)),
	)
	const scanned = analyzed.filter(source => isOwnedRequest(source.file)).length
	if (json) console.log(JSON.stringify(findings, undefined, '\t'))
	else {
		for (const finding of findings) console.log(`${finding.file}:${finding.line}:${finding.column} [${finding.kind}] ${finding.message}`)
		console.log(findings.length === 0 ? `No unreachable code found in ${scanned} Solidity file(s).` : `\nFound ${findings.length} unreachable code finding(s) in ${scanned} Solidity file(s).`)
	}
	if (findings.length > 0) process.exitCode = 1
}

if (import.meta.main) await main()
