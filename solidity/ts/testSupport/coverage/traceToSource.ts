import { maskBytecodeRanges, findCompatibleProfilesForBytecode, findProfilesForCreationBytecode, type BytecodeRange, type CoverageProfile, type CoverageProfileMap } from './bytecodeMatching'
import * as path from 'node:path'
import { promises as fs } from 'node:fs'
import { findDeadCallFallthroughPcs } from './deadCallFallthrough'
import { buildPcToSourceMap, normalizeBytecode, type ParsedSourceMapSegment } from './sourceMapParser'
import { getSolidityBytecodeCoverageConfig, isSolidityBytecodeCoverageEnabled } from './coverageConfig'
import { writeCoverageArtifacts } from './reporter'
import { coverageLineExclusions, type KnownSourceMapCoverageGapLineRule } from './sourceMapCoverageGaps'
import { isObjectRecord } from '@zoltar/core-shared/validation/guards'
import { alignCreationInputs, creationFrameKey, isCreationFrameKey, isCreationOp, parseCallTracerCreationInputs, rootCreationFrameKey, type CreationFrame } from './creationFrames'
import { callTracerConfig, parseTraceSteps, requestTrace, requestTraceCall, type RpcRequest, type RpcTransactionReceiptData, type RpcTransactionRequest } from './traceRequests'

type CoverageProfileMaps = {
	readonly creation: CoverageProfileMap
	readonly deployed: CoverageProfileMap
}

type CachedAddressProfiles = {
	readonly normalizedCode: string
	readonly profiles: CoverageProfile[] | undefined
}

type CallCoverageContext = {
	readonly blockNumberOrHash?: unknown
	readonly stateOverrides?: unknown
	readonly blockOverrides?: unknown
}

type ResolvedTraceStep = {
	readonly rawStep: Record<string, unknown>
	readonly stepAddress?: string
	readonly codeAddress?: string
}

type SourceFileData = {
	readonly absoluteSourcePath: string
	readonly sourceBytes: Buffer
	readonly lineStartOffsets: readonly number[]
	readonly coverableLines: readonly boolean[]
}

type SegmentCoverageLines = {
	readonly absoluteSourcePath: string
	readonly lineNumbers: readonly number[]
}

type ContractArtifactEvmBytecode = {
	readonly object: string
	readonly sourceMap: string
	readonly immutableReferences: readonly BytecodeRange[]
	readonly linkReferences: readonly BytecodeRange[]
}

type ContractArtifact = {
	readonly evm?: {
		readonly bytecode?: ContractArtifactEvmBytecode
		readonly deployedBytecode?: ContractArtifactEvmBytecode
	}
}

type ContractArtifacts = Record<string, Record<string, ContractArtifact>>

type ContractsJson = {
	readonly contracts?: Record<string, unknown>
	readonly sources?: Record<string, unknown>
}

const flattenBytecodeRanges = (value: unknown): BytecodeRange[] => {
	if (Array.isArray(value)) {
		return value.flatMap(range => {
			if (!isObjectRecord(range) || typeof range['start'] !== 'number' || typeof range['length'] !== 'number') return []
			return [{ start: range['start'], length: range['length'] }]
		})
	}
	if (!isObjectRecord(value)) return []
	return Object.values(value).flatMap(flattenBytecodeRanges)
}

const parseContractsJson = (raw: ContractsJson): ContractArtifacts => {
	const contractsValue = raw.contracts
	if (!isObjectRecord(contractsValue)) return {}

	const contracts: ContractArtifacts = {}
	for (const [sourceFileName, sourceContractsValue] of Object.entries(contractsValue)) {
		if (!isObjectRecord(sourceContractsValue)) continue

		for (const [contractName, contractValue] of Object.entries(sourceContractsValue)) {
			if (!isObjectRecord(contractValue)) continue

			const evmValue = contractValue['evm']
			if (!isObjectRecord(evmValue)) continue

			const getSection = (field: 'bytecode' | 'deployedBytecode'): ContractArtifactEvmBytecode | undefined => {
				const sectionValue = evmValue[field]
				if (!isObjectRecord(sectionValue)) return undefined
				const object = typeof sectionValue['object'] === 'string' ? sectionValue['object'] : undefined
				const sourceMap = typeof sectionValue['sourceMap'] === 'string' ? sectionValue['sourceMap'] : undefined
				const immutableReferences = flattenBytecodeRanges(sectionValue['immutableReferences'])
				const linkReferences = flattenBytecodeRanges(sectionValue['linkReferences'])
				if (object === undefined && sourceMap === undefined) return undefined

				return {
					object: object === undefined ? '' : object,
					sourceMap: sourceMap === undefined ? '' : sourceMap,
					immutableReferences,
					linkReferences,
				}
			}

			const bytecodeSection = getSection('bytecode')
			const deployedBytecodeSection = getSection('deployedBytecode')
			if (bytecodeSection === undefined && deployedBytecodeSection === undefined) continue

			const sourceFileContracts = contracts[sourceFileName] ?? {}
			const evm: { bytecode?: ContractArtifactEvmBytecode; deployedBytecode?: ContractArtifactEvmBytecode } = {}
			if (bytecodeSection !== undefined) evm.bytecode = bytecodeSection
			if (deployedBytecodeSection !== undefined) evm.deployedBytecode = deployedBytecodeSection
			sourceFileContracts[contractName] = { evm }
			contracts[sourceFileName] = sourceFileContracts
		}
	}

	return contracts
}

const readArtifactsMetadata = async (artifactsPath: string): Promise<{ contracts: ContractArtifacts; sourceFiles: ReadonlyArray<string | undefined> }> => {
	const rawJson = JSON.parse(await fs.readFile(artifactsPath, 'utf8'))
	if (!isObjectRecord(rawJson)) return { contracts: {}, sourceFiles: [] }
	const raw: ContractsJson = rawJson
	const contracts = parseContractsJson(raw)
	const sourceFiles: Array<string | undefined> = []
	if (isObjectRecord(raw.sources)) {
		for (const [sourcePath, sourceValue] of Object.entries(raw.sources)) {
			if (!isObjectRecord(sourceValue)) continue
			const id = sourceValue['id']
			if (typeof id !== 'number') continue
			sourceFiles[id] = typeof sourceValue['sourcePath'] === 'string' ? sourceValue['sourcePath'] : sourcePath
		}
	}
	return { contracts, sourceFiles }
}

export const buildCoveragePcToSourceMapForTest = (bytecode: string, sourceMap: string, linkRanges: readonly BytecodeRange[]) => buildPcToSourceMap(maskBytecodeRanges(normalizeBytecode(bytecode), linkRanges), sourceMap)

const isBytecodeProfile = (bytecode: string | undefined, sourceMap: string | undefined, sourceFileNames: ReadonlyArray<string | undefined>, immutableRanges: readonly BytecodeRange[], linkRanges: readonly BytecodeRange[]): CoverageProfile | undefined => {
	if (bytecode === undefined || sourceMap === undefined) return undefined
	const bytecodeHex = normalizeBytecode(bytecode)
	if (bytecodeHex.length === 0) return undefined
	const maskedBytecode = maskBytecodeRanges(bytecodeHex, linkRanges)
	const pcToSource = new Map(buildPcToSourceMap(maskedBytecode, sourceMap))
	// Dead instructions never run, so dropping them only stops their source ranges from counting as executable lines.
	for (const deadPc of findDeadCallFallthroughPcs(Buffer.from(maskedBytecode, 'hex'))) pcToSource.delete(deadPc)
	if (pcToSource.size === 0) return undefined
	return { sourceFileNames, pcToSource, mutableRanges: [...immutableRanges, ...linkRanges] }
}

const addProfileToMap = (profileByBytecode: CoverageProfileMap, bytecode: string | undefined, profile: CoverageProfile): void => {
	const key = normalizeBytecode(bytecode ?? '')
	const existing = profileByBytecode.get(key) ?? []
	existing.push(profile)
	profileByBytecode.set(key, existing)
}

const collectProfilesByBytecode = async (artifactsPath: string): Promise<CoverageProfileMaps> => {
	const { contracts, sourceFiles } = await readArtifactsMetadata(artifactsPath)
	const profileMaps: CoverageProfileMaps = {
		creation: new Map(),
		deployed: new Map(),
	}

	for (const sourceFileContracts of Object.values(contracts)) {
		for (const contract of Object.values(sourceFileContracts)) {
			const evm = contract.evm
			if (evm === undefined) continue

			const creationProfile = isBytecodeProfile(evm.bytecode?.object, evm.bytecode?.sourceMap, sourceFiles, evm.bytecode?.immutableReferences ?? [], evm.bytecode?.linkReferences ?? [])
			if (creationProfile !== undefined) addProfileToMap(profileMaps.creation, evm.bytecode?.object, creationProfile)

			const deployedProfile = isBytecodeProfile(evm.deployedBytecode?.object, evm.deployedBytecode?.sourceMap, sourceFiles, evm.deployedBytecode?.immutableReferences ?? [], evm.deployedBytecode?.linkReferences ?? [])
			if (deployedProfile !== undefined) addProfileToMap(profileMaps.deployed, evm.deployedBytecode?.object, deployedProfile)
		}
	}

	return profileMaps
}

const traceStepAddress = (step: Record<string, unknown>): string | undefined => {
	const explicitContractAddress = step['contractAddress']
	if (typeof explicitContractAddress === 'string') return normalizeAddress(explicitContractAddress)
	const explicitAddress = step['address']
	return typeof explicitAddress === 'string' ? normalizeAddress(explicitAddress) : undefined
}

const normalizeAddress = (address: string): string => (address.startsWith('0x') ? address.toLowerCase() : `0x${address.toLowerCase()}`)

const serializeCoverageContextValue = (value: unknown): string => {
	if (value === undefined) return 'undefined'
	if (value === null) return 'null'
	if (typeof value === 'string') return `string:${value}`
	if (typeof value === 'number') return `number:${value}`
	if (typeof value === 'bigint') return `bigint:${value.toString(10)}`
	if (typeof value === 'boolean') return `boolean:${String(value)}`
	try {
		return `json:${JSON.stringify(value)}`
	} catch (error) {
		if (!(error instanceof Error)) return `string:${String(value)}`
		return `string:${String(value)}`
	}
}

const parseStateOverrideCodeByAddress = (stateOverrides: unknown): Map<string, string> => {
	const result = new Map<string, string>()
	if (!isObjectRecord(stateOverrides)) return result
	for (const [address, overrideValue] of Object.entries(stateOverrides)) {
		if (!isObjectRecord(overrideValue)) continue
		const code = overrideValue['code']
		if (typeof code !== 'string') continue
		result.set(normalizeAddress(address), code)
	}
	return result
}

const getAddressProfileCacheKey = (options: { readonly address: string; readonly blockNumberOrHash?: unknown; readonly overrideCode?: string }): string => {
	const blockSelectorKey = options.blockNumberOrHash === undefined ? 'latest' : serializeCoverageContextValue(options.blockNumberOrHash)
	const overrideKey = options.overrideCode === undefined ? 'no-override' : `override:${normalizeBytecode(options.overrideCode)}`
	return `${normalizeAddress(options.address)}|${blockSelectorKey}|${overrideKey}`
}

const parsePcValue = (value: unknown): number | undefined => {
	if (typeof value === 'number') return value
	if (typeof value !== 'string') return undefined
	const parsedPc = value.startsWith('0x') ? Number.parseInt(value, 16) : Number.parseInt(value, 10)
	return Number.isNaN(parsedPc) ? undefined : parsedPc
}

const parseDepthValue = (value: unknown): number | undefined => {
	if (typeof value === 'number') return value
	if (typeof value !== 'string') return undefined
	const parsedDepth = value.startsWith('0x') ? Number.parseInt(value, 16) : Number.parseInt(value, 10)
	return Number.isNaN(parsedDepth) ? undefined : parsedDepth
}

const parseOpValue = (value: unknown): string | undefined => (typeof value === 'string' ? value.toUpperCase() : undefined)

const toAddressList = (value: unknown): readonly string[] => {
	if (typeof value !== 'string') return []
	const normalized = normalizeAddress(value)
	return normalized === '' ? [] : [normalized]
}

const computeLineStartOffsets = (source: string): readonly number[] => {
	const lineStartOffsets = [0]
	const sourceBytes = Buffer.from(source, 'utf8')
	for (let index = 0; index < sourceBytes.length; index++) {
		if (sourceBytes[index] === 10) lineStartOffsets.push(index + 1)
	}
	return lineStartOffsets
}

const lineForOffset = (sourceLength: number, lineStartOffsets: readonly number[], offset: number): number => {
	if (offset <= 0) return 1
	if (offset >= sourceLength) return lineStartOffsets.length

	let low = 0
	let high = lineStartOffsets.length - 1
	while (low <= high) {
		const middle = Math.floor((low + high) / 2)
		const lineStartOffset = lineStartOffsets[middle]
		if (lineStartOffset === undefined) break
		if (lineStartOffset <= offset) {
			low = middle + 1
		} else {
			high = middle - 1
		}
	}
	return high + 1
}

const lineRangeFromSourceOffset = (sourceLength: number, lineStartOffsets: readonly number[], sourceOffset: number, sourceLengthForSegment: number): { readonly startLine: number; readonly endLine: number } => {
	const length = Math.max(0, sourceLengthForSegment)
	const startLine = lineForOffset(sourceLength, lineStartOffsets, sourceOffset)
	const endOffset = length === 0 ? sourceOffset : sourceOffset + length - 1
	return { startLine, endLine: lineForOffset(sourceLength, lineStartOffsets, endOffset) }
}

export const getSoliditySourceLineRangeForTest = (source: string, offset: number, length: number) => lineRangeFromSourceOffset(Buffer.byteLength(source), computeLineStartOffsets(source), offset, length)

const stripSolidityComments = (source: string): readonly string[] => {
	let insideBlockComment = false
	return source.split('\n').map(line => {
		let output = ''
		let index = 0
		while (index < line.length) {
			if (insideBlockComment) {
				const blockEnd = line.indexOf('*/', index)
				if (blockEnd === -1) break
				insideBlockComment = false
				index = blockEnd + 2
				continue
			}

			const lineComment = line.indexOf('//', index)
			const blockStart = line.indexOf('/*', index)
			if (lineComment !== -1 && (blockStart === -1 || lineComment < blockStart)) {
				output += line.slice(index, lineComment)
				break
			}
			if (blockStart !== -1) {
				output += line.slice(index, blockStart)
				insideBlockComment = true
				index = blockStart + 2
				continue
			}
			output += line.slice(index)
			break
		}
		return output.trim()
	})
}

const isSolidityDeclarationOrSignatureLine = (line: string): boolean =>
	/^(pragma|import)\b/.test(line) ||
	/^(abstract\s+contract|contract|library|interface)\b/.test(line) ||
	/^(struct|enum|event|error|modifier)\b/.test(line) ||
	/^(function|constructor)\b/.test(line) ||
	/^\)\s*(public|external|internal|private|view|pure|payable|virtual|override|returns)\b/.test(line) ||
	/^(public|external|internal|private|view|pure|payable|virtual|override|returns)\b/.test(line) ||
	/^returns\b/.test(line) ||
	/^(mapping|bytes\d*|u?int\d*|address|bool|string)\b.*\b(private|public|internal|external|constant|immutable)\b/.test(line) ||
	/^([A-Za-z_][A-Za-z0-9_<>[\].]*\s+)*(memory|storage|calldata)?\s*[A-Za-z_][A-Za-z0-9_]*[,)]?$/.test(line)

const solidityTypeLikeCallTargets = new Set(['address', 'bool', 'bytes', 'int', 'mapping', 'string', 'uint'])

const isSolidityCallStatementLine = (line: string): boolean => {
	const directCallMatch = /^([A-Za-z_][A-Za-z0-9_]*)(?:\.[A-Za-z_][A-Za-z0-9_]*)*\s*\(/.exec(line)
	const castMemberCallMatch = /^[A-Za-z_][A-Za-z0-9_]*\([^;]*\)(?:\.[A-Za-z_][A-Za-z0-9_]*)+\s*\(/.test(line)
	if (directCallMatch === null && !castMemberCallMatch) return false
	const directTarget = directCallMatch?.[1]
	if (directTarget !== undefined && solidityTypeLikeCallTargets.has(directTarget.replace(/\d+$/, '')) && !line.includes(').')) return false
	return line.endsWith(';') || line.endsWith('(') || line.includes(');')
}

const sourcePathMatchesKnownGap = (absoluteSourcePath: string, sourcePath: string): boolean => {
	const normalizedAbsoluteSourcePath = absoluteSourcePath.replaceAll('\\', '/')
	return normalizedAbsoluteSourcePath === sourcePath || normalizedAbsoluteSourcePath.endsWith(`/${sourcePath}`)
}

const isKnownSourceMapCoverageGapRuleMatch = (rule: KnownSourceMapCoverageGapLineRule, lines: readonly string[], lineIndex: number): boolean => {
	const line = lines[lineIndex]
	if (line === undefined || !rule.linePattern.test(line)) return false
	const precedingRule = rule.precededBy
	if (precedingRule === undefined) return true
	const startIndex = Math.max(0, lineIndex - precedingRule.maxPreviousLines)
	for (let previousLineIndex = startIndex; previousLineIndex < lineIndex; previousLineIndex++) {
		const previousLine = lines[previousLineIndex]
		if (previousLine !== undefined && precedingRule.linePattern.test(previousLine)) return true
	}
	return false
}

const isKnownSourceMapCoverageGapLine = (absoluteSourcePath: string, lines: readonly string[], lineIndex: number): boolean => {
	const fileGap = coverageLineExclusions.find(gap => sourcePathMatchesKnownGap(absoluteSourcePath, gap.sourcePath))
	if (fileGap === undefined) return false
	return fileGap.lineRules.some(rule => isKnownSourceMapCoverageGapRuleMatch(rule, lines, lineIndex))
}

export const getKnownSourceMapCoverageGapRuleMatchCountsForTest = (absoluteSourcePath: string, source: string): readonly number[] => {
	const fileGap = coverageLineExclusions.find(gap => sourcePathMatchesKnownGap(absoluteSourcePath, gap.sourcePath))
	if (fileGap === undefined) return []
	const lines = stripSolidityComments(source)
	return fileGap.lineRules.map(rule => lines.filter((_, lineIndex) => isKnownSourceMapCoverageGapRuleMatch(rule, lines, lineIndex)).length)
}

// Bytecode coverage reports production executable lines, not every source-map-spanned declaration or harness line.
const isSolidityCoverableLine = (line: string, absoluteSourcePath: string, lines: readonly string[], lineIndex: number): boolean => {
	if (line === '') return false
	if (line === '{' || line === '}' || line === '};' || line === '});' || line === ');' || line === ',' || line === '[' || line === ']') return false
	if (line === 'unchecked {' || line === 'assembly {') return false
	if (isSolidityDeclarationOrSignatureLine(line)) return false
	if (isKnownSourceMapCoverageGapLine(absoluteSourcePath, lines, lineIndex)) return false
	return /\b(if|for|while|require|revert|emit|try|catch|assembly|unchecked|delete|return)\b|[+\-*/%|&^]?=|\+\+|--|\.push\b|\.pop\b|\bnew\b/.test(line) || isSolidityCallStatementLine(line)
}

const coverableLinesByFile = new Map<string, readonly boolean[]>()
const sourceFilesBySourcePath = new Map<string, SourceFileData | undefined>()
const segmentCoverageLinesByProfile = new WeakMap<CoverageProfile, Map<string, SegmentCoverageLines | undefined>>()

const getCoverableLinesForSource = (absoluteSourcePath: string, source: string): readonly boolean[] => {
	const existing = coverableLinesByFile.get(absoluteSourcePath)
	if (existing !== undefined) return existing
	const lines = stripSolidityComments(source)
	const coverableLines = lines.map((line, lineIndex) => isSolidityCoverableLine(line, absoluteSourcePath, lines, lineIndex))
	coverableLinesByFile.set(absoluteSourcePath, coverableLines)
	return coverableLines
}

export const getSolidityCoverableLineNumbersForTest = (absoluteSourcePath: string, source: string): readonly number[] => {
	const lines = stripSolidityComments(source)
	return lines.flatMap((line, lineIndex) => (isSolidityCoverableLine(line, absoluteSourcePath, lines, lineIndex) ? [lineIndex + 1] : []))
}

const readSourceFileBySourcePath = async (rootPath: string, sourcePath: string): Promise<SourceFileData | undefined> => {
	const existing = sourceFilesBySourcePath.get(sourcePath)
	if (sourceFilesBySourcePath.has(sourcePath)) return existing

	const candidates = [path.join(rootPath, sourcePath), path.join(rootPath, 'solidity', sourcePath)]
	for (const candidate of candidates) {
		try {
			const sourceCode = await fs.readFile(candidate, 'utf8')
			const relativeSourcePath = path.relative(rootPath, candidate).split(path.sep).join('/')
			if (relativeSourcePath.startsWith('solidity/contracts/test/') || relativeSourcePath.startsWith('solidity/contracts/trading/test/')) {
				// Harness contracts drive production traces but are intentionally excluded from production coverage totals.
				sourceFilesBySourcePath.set(sourcePath, undefined)
				return undefined
			}
			const sourceFile = {
				absoluteSourcePath: candidate,
				sourceBytes: Buffer.from(sourceCode, 'utf8'),
				lineStartOffsets: computeLineStartOffsets(sourceCode),
				coverableLines: getCoverableLinesForSource(candidate, sourceCode),
			}
			sourceFilesBySourcePath.set(sourcePath, sourceFile)
			return sourceFile
		} catch (error) {
			if (!(error instanceof Error) || !('code' in error) || error.code !== 'ENOENT') throw error
			// Try next candidate.
		}
	}
	sourceFilesBySourcePath.set(sourcePath, undefined)
	return undefined
}

const parseStackAddress = (value: unknown): string | undefined => {
	if (typeof value !== 'string') return undefined
	const normalized = value.startsWith('0x') ? value.slice(2) : value
	const addressHex = normalized.padStart(40, '0').slice(-40)
	return normalizeAddress(addressHex)
}

const parseCallTargetAddress = (step: Record<string, unknown>): string | undefined => {
	const op = parseOpValue(step['op'])
	if (op !== 'CALL' && op !== 'CALLCODE' && op !== 'DELEGATECALL' && op !== 'STATICCALL') return undefined
	const stack = step['stack']
	if (!Array.isArray(stack) || stack.length < 2) return undefined
	return parseStackAddress(stack[stack.length - 2])
}

type ResolvedTrace = {
	readonly steps: ResolvedTraceStep[]
	// Every CREATE or CREATE2 in execution order; `entered` records whether the initcode ran in a child frame.
	readonly creationFrames: readonly CreationFrame[]
}

const resolveTraceSteps = (rawSteps: readonly unknown[], rootCodeAddress?: string): ResolvedTrace => {
	const codeAddressByDepth = new Map<number, string>()
	const pendingCodeAddressByDepth = new Map<number, string>()
	const resolvedSteps: ResolvedTraceStep[] = []
	const creationFrames: { key: string; entered: boolean }[] = []
	const creationFrameIndexByKey = new Map<string, number>()
	let rootDepth: number | undefined

	for (const rawStep of rawSteps) {
		if (!isObjectRecord(rawStep)) continue

		const depth = parseDepthValue(rawStep['depth']) ?? 0
		if (rootDepth === undefined) {
			rootDepth = depth
			if (rootCodeAddress !== undefined) codeAddressByDepth.set(depth, isCreationFrameKey(rootCodeAddress) ? rootCodeAddress : normalizeAddress(rootCodeAddress))
		}
		for (const mappedDepth of [...codeAddressByDepth.keys()]) {
			if (mappedDepth > depth) codeAddressByDepth.delete(mappedDepth)
		}
		for (const mappedDepth of [...pendingCodeAddressByDepth.keys()]) {
			if (mappedDepth > depth) pendingCodeAddressByDepth.delete(mappedDepth)
		}

		const pendingCodeAddress = pendingCodeAddressByDepth.get(depth)
		if (pendingCodeAddress !== undefined) {
			codeAddressByDepth.set(depth, pendingCodeAddress)
			pendingCodeAddressByDepth.delete(depth)
			const creationFrameIndex = creationFrameIndexByKey.get(pendingCodeAddress)
			const creationFrame = creationFrameIndex === undefined ? undefined : creationFrames[creationFrameIndex]
			if (creationFrame !== undefined) creationFrame.entered = true
		}

		const stepAddress = traceStepAddress(rawStep)
		if (stepAddress !== undefined && !codeAddressByDepth.has(depth)) codeAddressByDepth.set(depth, stepAddress)
		const codeAddress = codeAddressByDepth.get(depth) ?? stepAddress
		resolvedSteps.push({
			rawStep,
			...(stepAddress === undefined ? {} : { stepAddress }),
			...(codeAddress === undefined ? {} : { codeAddress }),
		})

		const callTargetAddress = parseCallTargetAddress(rawStep)
		if (callTargetAddress !== undefined) pendingCodeAddressByDepth.set(depth + 1, callTargetAddress)
		if (isCreationOp(rawStep['op'])) {
			const key = creationFrameKey(creationFrames.length)
			creationFrameIndexByKey.set(key, creationFrames.length)
			creationFrames.push({ key, entered: false })
			pendingCodeAddressByDepth.set(depth + 1, key)
		}
	}

	return { steps: resolvedSteps, creationFrames }
}

export const resolveTraceStepAddressesForTest = (rawSteps: readonly unknown[], rootCodeAddress?: string) =>
	resolveTraceSteps(rawSteps, rootCodeAddress).steps.map(step => ({
		codeAddress: step.codeAddress,
		stepAddress: step.stepAddress,
	}))

const collectProfilesForAddresses = async (addresses: readonly string[], request: RpcRequest, profileByBytecode: CoverageProfileMap, addressProfileCache: Map<string, CachedAddressProfiles>, callContext?: CallCoverageContext): Promise<Map<string, CoverageProfile[]>> => {
	const result: Map<string, CoverageProfile[]> = new Map()
	const stateOverrideCodeByAddress = parseStateOverrideCodeByAddress(callContext?.stateOverrides)
	const addressesNeedingCode: Array<{ readonly address: string; readonly cacheKey: string; readonly overrideCode?: string }> = []
	for (const address of addresses) {
		const overrideCode = stateOverrideCodeByAddress.get(address)
		const cacheKey = getAddressProfileCacheKey({
			address,
			blockNumberOrHash: callContext?.blockNumberOrHash,
			...(overrideCode === undefined ? {} : { overrideCode }),
		})
		const cachedProfiles = addressProfileCache.get(cacheKey)
		if (cachedProfiles?.profiles !== undefined && cachedProfiles.profiles.length > 0) {
			result.set(address, cachedProfiles.profiles)
			continue
		}
		addressesNeedingCode.push({ address, cacheKey, ...(overrideCode === undefined ? {} : { overrideCode }) })
	}

	const onChainCodeByAddress = await Promise.all(
		addressesNeedingCode.map(async ({ address, cacheKey, overrideCode }) => ({
			address,
			cacheKey,
			onChainCode:
				overrideCode ??
				(await request({
					method: 'eth_getCode',
					params: [address, callContext?.blockNumberOrHash ?? 'latest'],
				})),
		})),
	)
	for (const { address, cacheKey, onChainCode } of onChainCodeByAddress) {
		if (typeof onChainCode !== 'string') {
			addressProfileCache.set(cacheKey, { normalizedCode: '', profiles: undefined })
			continue
		}
		const normalizedCode = normalizeBytecode(onChainCode)
		const existingProfiles = addressProfileCache.get(cacheKey)
		if (existingProfiles !== undefined && existingProfiles.normalizedCode === normalizedCode) {
			if (existingProfiles.profiles !== undefined && existingProfiles.profiles.length > 0) result.set(address, existingProfiles.profiles)
			continue
		}
		const matchedProfiles = findCompatibleProfilesForBytecode(profileByBytecode, normalizedCode)
		addressProfileCache.set(cacheKey, { normalizedCode, profiles: matchedProfiles })
		if (matchedProfiles !== undefined && matchedProfiles.length > 0) result.set(address, matchedProfiles)
	}
	return result
}

const segmentCoverageKey = (segment: ParsedSourceMapSegment): string => `${segment.sourceIndex}:${segment.sourceOffset}:${segment.sourceLength}`

/**
 * A segment is attributed only to the line where its source range starts. Enclosing ranges such as an `if`
 * statement, a function body, or the contract scope would otherwise credit every line inside them whenever their
 * own instructions run, and lines whose bytecode the optimizer merged into another statement would be counted as
 * executable although no instruction maps to them. A line is executable only when some segment starts on it.
 */
const segmentAttributedLines = (sourceBytes: Buffer, lineStartOffsets: readonly number[], coverableLines: readonly boolean[], sourceOffset: number, sourceLength: number): readonly number[] => {
	const prefix = sourceBytes.toString('utf8', sourceOffset, Math.min(sourceOffset + sourceLength, sourceOffset + 96))
	if (/^(?:(?:abstract\s+)?contract|library|interface)\s+/.test(prefix.trimStart())) return []
	const { startLine } = lineRangeFromSourceOffset(sourceBytes.length, lineStartOffsets, sourceOffset, sourceLength)
	return coverableLines[startLine - 1] === true ? [startLine] : []
}

export const getSegmentAttributedLinesForTest = (source: string, sourceOffset: number, sourceLength: number): readonly number[] => {
	const lines = stripSolidityComments(source)
	const coverableLines = lines.map((line, lineIndex) => isSolidityCoverableLine(line, '', lines, lineIndex))
	return segmentAttributedLines(Buffer.from(source, 'utf8'), computeLineStartOffsets(source), coverableLines, sourceOffset, sourceLength)
}

const getSegmentCoverageLines = async (profile: CoverageProfile, segment: ParsedSourceMapSegment, rootPath: string): Promise<SegmentCoverageLines | undefined> => {
	let segmentCoverageLinesByKey = segmentCoverageLinesByProfile.get(profile)
	if (segmentCoverageLinesByKey === undefined) {
		segmentCoverageLinesByKey = new Map()
		segmentCoverageLinesByProfile.set(profile, segmentCoverageLinesByKey)
	}

	const cacheKey = segmentCoverageKey(segment)
	if (segmentCoverageLinesByKey.has(cacheKey)) return segmentCoverageLinesByKey.get(cacheKey)

	const sourcePath = profile.sourceFileNames[segment.sourceIndex]
	if (sourcePath === undefined) {
		segmentCoverageLinesByKey.set(cacheKey, undefined)
		return undefined
	}

	const sourceFile = await readSourceFileBySourcePath(rootPath, sourcePath)
	if (sourceFile === undefined) {
		segmentCoverageLinesByKey.set(cacheKey, undefined)
		return undefined
	}

	const segmentCoverageLines = { absoluteSourcePath: sourceFile.absoluteSourcePath, lineNumbers: segmentAttributedLines(sourceFile.sourceBytes, sourceFile.lineStartOffsets, sourceFile.coverableLines, segment.sourceOffset, segment.sourceLength) }
	segmentCoverageLinesByKey.set(cacheKey, segmentCoverageLines)
	return segmentCoverageLines
}

const recordLineHitsForProfileSegment = async (profile: CoverageProfile, segment: ParsedSourceMapSegment, hitCount: number, rootPath: string, lineCoverage: Map<string, Map<number, number>>): Promise<void> => {
	const segmentCoverageLines = await getSegmentCoverageLines(profile, segment, rootPath)
	if (segmentCoverageLines === undefined || segmentCoverageLines.lineNumbers.length === 0) return

	let fileCoverage = lineCoverage.get(segmentCoverageLines.absoluteSourcePath)
	if (fileCoverage === undefined) {
		fileCoverage = new Map()
		lineCoverage.set(segmentCoverageLines.absoluteSourcePath, fileCoverage)
	}

	for (const line of segmentCoverageLines.lineNumbers) {
		fileCoverage.set(line, (fileCoverage.get(line) ?? 0) + hitCount)
	}
}

const initializeCoverageLinesForProfileSegment = async (profile: CoverageProfile, segment: ParsedSourceMapSegment, rootPath: string, lineCoverage: Map<string, Map<number, number>>): Promise<void> => {
	const segmentCoverageLines = await getSegmentCoverageLines(profile, segment, rootPath)
	if (segmentCoverageLines === undefined || segmentCoverageLines.lineNumbers.length === 0) return

	let fileCoverage = lineCoverage.get(segmentCoverageLines.absoluteSourcePath)
	if (fileCoverage === undefined) {
		fileCoverage = new Map()
		lineCoverage.set(segmentCoverageLines.absoluteSourcePath, fileCoverage)
	}

	for (const line of segmentCoverageLines.lineNumbers) {
		if (!fileCoverage.has(line)) fileCoverage.set(line, 0)
	}
}

const initializeCoverageLines = async (profileMaps: CoverageProfileMaps, rootPath: string): Promise<void> => {
	const initializedProfiles = new Set<CoverageProfile>()
	for (const profileByBytecode of [profileMaps.creation, profileMaps.deployed]) {
		for (const profiles of profileByBytecode.values()) {
			for (const profile of profiles) {
				if (initializedProfiles.has(profile)) continue
				initializedProfiles.add(profile)
				const initializedSegments = new Set<string>()
				for (const segment of profile.pcToSource.values()) {
					if (segment === undefined) continue
					const key = segmentCoverageKey(segment)
					if (initializedSegments.has(key)) continue
					initializedSegments.add(key)
					await initializeCoverageLinesForProfileSegment(profile, segment, rootPath, lineCoverage)
				}
			}
		}
	}
}

let profileMapsPromise: Promise<CoverageProfileMaps> | undefined
const lineCoverage: Map<string, Map<number, number>> = new Map()
const profileSegmentHitsForTest = new Map<CoverageProfile, Map<string, { segment: ParsedSourceMapSegment; hitCount: number }>>()
const addressProfileCache: Map<string, CachedAddressProfiles> = new Map()
let coverageLinesInitialized = false
let coverageRevision = 0
let writtenCoverageRevision = 0
let activeCoverageWritePromise: Promise<void> | undefined
let scheduledCoverageWrite: ReturnType<typeof setTimeout> | undefined

const writeCoverage = async (): Promise<void> => {
	if (activeCoverageWritePromise !== undefined) return activeCoverageWritePromise
	if (writtenCoverageRevision === coverageRevision) return
	const revisionToWrite = coverageRevision
	activeCoverageWritePromise = (async () => {
		try {
			const config = getSolidityBytecodeCoverageConfig()
			await writeCoverageArtifacts(lineCoverage, config)
			writtenCoverageRevision = Math.max(writtenCoverageRevision, revisionToWrite)
		} finally {
			activeCoverageWritePromise = undefined
		}
	})()
	return activeCoverageWritePromise
}

const scheduleCoverageWrite = (): void => {
	if (scheduledCoverageWrite !== undefined) clearTimeout(scheduledCoverageWrite)
	scheduledCoverageWrite = setTimeout(() => {
		scheduledCoverageWrite = undefined
		void flushSolidityBytecodeCoverageForTest()
	}, 250)
}

export const flushSolidityBytecodeCoverageForTest = async (): Promise<void> => {
	if (scheduledCoverageWrite !== undefined) {
		clearTimeout(scheduledCoverageWrite)
		scheduledCoverageWrite = undefined
	}
	while (activeCoverageWritePromise !== undefined || writtenCoverageRevision !== coverageRevision) {
		const activeWrite = activeCoverageWritePromise
		if (activeWrite !== undefined) {
			await activeWrite
			continue
		}
		await writeCoverage()
	}
}

/** Hits recorded for segments that start on `lineNumber`, including harness sources the report excludes. */
export const getSolidityBytecodeCoverageProfileHitCountForTest = async (sourceSuffix: string, lineNumber: number): Promise<number> => {
	const config = getSolidityBytecodeCoverageConfig()
	let hitCount = 0
	for (const [profile, segmentHits] of profileSegmentHitsForTest) {
		for (const { segment, hitCount: segmentHitCount } of segmentHits.values()) {
			const sourcePath = profile.sourceFileNames[segment.sourceIndex]
			if (sourcePath === undefined || !sourcePath.endsWith(sourceSuffix)) continue
			const candidates = [path.join(config.rootPath, sourcePath), path.join(config.rootPath, 'solidity', sourcePath)]
			for (const candidate of candidates) {
				try {
					const source = await fs.readFile(candidate, 'utf8')
					// Same start-line rule as the report: an enclosing segment's hits do not count for the lines inside it.
					const { startLine } = lineRangeFromSourceOffset(Buffer.byteLength(source), computeLineStartOffsets(source), segment.sourceOffset, segment.sourceLength)
					if (lineNumber === startLine) hitCount += segmentHitCount
					break
				} catch (error) {
					if (!(error instanceof Error) || !('code' in error) || error.code !== 'ENOENT') throw error
				}
			}
		}
	}
	return hitCount
}

export const resetSolidityBytecodeCoverageAddressCache = (): void => {
	addressProfileCache.clear()
}

export const invalidateSolidityBytecodeCoverageAddressCache = (address: string): void => {
	const normalizedAddressPrefix = `${normalizeAddress(address)}|`
	for (const cacheKey of addressProfileCache.keys()) {
		if (cacheKey.startsWith(normalizedAddressPrefix)) addressProfileCache.delete(cacheKey)
	}
}

export const resolveTraceCreationInputsForTest = (rawSteps: readonly unknown[], callTrace: unknown): ReadonlyMap<string, string> => alignCreationInputs(resolveTraceSteps(rawSteps).creationFrames, parseCallTracerCreationInputs(callTrace))

const collectBytecodeCoverageForTrace = async (options: {
	readonly request: RpcRequest
	readonly transaction: RpcTransactionRequest
	readonly structLogs: readonly unknown[]
	readonly requestCallTrace: () => Promise<unknown>
	readonly receipt?: RpcTransactionReceiptData
	readonly blockNumberOrHash?: unknown
	readonly stateOverrides?: unknown
}): Promise<void> => {
	if (!isSolidityBytecodeCoverageEnabled()) return
	if (options.structLogs.length === 0) return

	const config = getSolidityBytecodeCoverageConfig()
	if (profileMapsPromise === undefined) profileMapsPromise = collectProfilesByBytecode(config.artifactsPath)
	const profileMaps = await profileMapsPromise
	if (profileMaps.creation.size === 0 && profileMaps.deployed.size === 0) return
	if (!coverageLinesInitialized) {
		coverageLinesInitialized = true
		await initializeCoverageLines(profileMaps, config.rootPath)
	}

	const txToAddresses = toAddressList(options.transaction.to)
	const receiptToAddresses = toAddressList(options.receipt?.to)
	const receiptContractAddresses = toAddressList(options.receipt?.contractAddress)
	for (const contractAddress of receiptContractAddresses) invalidateSolidityBytecodeCoverageAddressCache(contractAddress)
	const rootCreationCode = txToAddresses.length === 0 && receiptToAddresses.length === 0 && options.transaction.data !== undefined ? normalizeBytecode(options.transaction.data) : undefined
	const rootCodeAddress = txToAddresses[0] ?? receiptToAddresses[0] ?? (rootCreationCode === undefined ? undefined : rootCreationFrameKey)
	const { steps: resolvedSteps, creationFrames } = resolveTraceSteps(options.structLogs, rootCodeAddress)
	const addresses = new Set([...txToAddresses, ...receiptToAddresses])
	for (const step of resolvedSteps) {
		if (step.stepAddress !== undefined) addresses.add(step.stepAddress)
		if (step.codeAddress !== undefined && !isCreationFrameKey(step.codeAddress)) addresses.add(step.codeAddress)
	}

	const profilesByAddress = await collectProfilesForAddresses([...addresses], options.request, profileMaps.deployed, addressProfileCache, {
		blockNumberOrHash: options.blockNumberOrHash,
		stateOverrides: options.stateOverrides,
	})
	const creationCodeByKey = creationFrames.some(frame => frame.entered) ? alignCreationInputs(creationFrames, parseCallTracerCreationInputs(await options.requestCallTrace())) : new Map<string, string>()
	if (rootCreationCode !== undefined) creationCodeByKey.set(rootCreationFrameKey, rootCreationCode)
	for (const [key, creationCode] of creationCodeByKey) {
		const creationProfiles = findProfilesForCreationBytecode(profileMaps.creation, normalizeBytecode(creationCode))
		if (creationProfiles !== undefined && creationProfiles.length > 0) profilesByAddress.set(key, creationProfiles)
	}
	const segmentHitCountsByProfile = new Map<CoverageProfile, Map<string, { segment: ParsedSourceMapSegment; hitCount: number }>>()

	for (const { rawStep, stepAddress, codeAddress } of resolvedSteps) {
		const pc = parsePcValue(rawStep['pc'])
		if (pc === undefined) continue

		const codeAddressProfileSet = codeAddress === undefined ? undefined : profilesByAddress.get(codeAddress)
		const stepAddressProfileSet = stepAddress === undefined ? undefined : profilesByAddress.get(stepAddress)
		const activeProfiles = isCreationFrameKey(codeAddress) ? codeAddressProfileSet : (codeAddressProfileSet ?? stepAddressProfileSet)
		if (activeProfiles === undefined) continue
		for (const profile of activeProfiles) {
			const segment = profile.pcToSource.get(pc)
			if (segment === undefined) continue
			const segmentHits = segmentHitCountsByProfile.get(profile) ?? new Map<string, { segment: ParsedSourceMapSegment; hitCount: number }>()
			const key = segmentCoverageKey(segment)
			const existing = segmentHits.get(key)
			segmentHits.set(key, { segment, hitCount: (existing?.hitCount ?? 0) + 1 })
			if (existing === undefined) segmentHitCountsByProfile.set(profile, segmentHits)
		}
	}
	for (const [profile, segmentHitCounts] of segmentHitCountsByProfile) {
		const accumulatedHits = profileSegmentHitsForTest.get(profile) ?? new Map<string, { segment: ParsedSourceMapSegment; hitCount: number }>()
		for (const [key, { segment, hitCount }] of segmentHitCounts) {
			const existing = accumulatedHits.get(key)
			accumulatedHits.set(key, { segment, hitCount: (existing?.hitCount ?? 0) + hitCount })
		}
		profileSegmentHitsForTest.set(profile, accumulatedHits)
	}

	for (const [profile, segmentHitCounts] of segmentHitCountsByProfile.entries()) {
		for (const { segment, hitCount } of segmentHitCounts.values()) {
			await recordLineHitsForProfileSegment(profile, segment, hitCount, config.rootPath, lineCoverage)
		}
	}
	if (segmentHitCountsByProfile.size > 0) coverageRevision++
	if (segmentHitCountsByProfile.size > 0 && process.env['SOLIDITY_BYTECODE_COVERAGE_FINALIZE'] !== '1') scheduleCoverageWrite()
}

export const collectBytecodeCoverageForTransaction = async (options: { readonly request: RpcRequest; readonly transactionHash: string; readonly transaction: RpcTransactionRequest; readonly receipt?: RpcTransactionReceiptData }): Promise<void> => {
	if (!isSolidityBytecodeCoverageEnabled()) return
	const structLogs = parseTraceSteps(await requestTrace(options.request, options.transactionHash))
	await collectBytecodeCoverageForTrace({ ...options, structLogs, requestCallTrace: async () => await requestTrace(options.request, options.transactionHash, callTracerConfig) })
}

export const collectBytecodeCoverageForCall = async (options: { readonly request: RpcRequest; readonly transaction: RpcTransactionRequest; readonly blockNumberOrHash?: unknown; readonly stateOverrides?: unknown; readonly blockOverrides?: unknown }): Promise<void> => {
	if (!isSolidityBytecodeCoverageEnabled()) return
	const structLogs = parseTraceSteps(await requestTraceCall(options))
	await collectBytecodeCoverageForTrace({ ...options, structLogs, requestCallTrace: async () => await requestTraceCall(options, callTracerConfig) })
}
