import { encodeFunctionData, decodeFunctionResult, keccak256, parseAbi, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { isObjectRecord } from '@zoltar/core-shared/validation/guards'
import { statoblast_factories_SecurityPoolFactory_SecurityPoolFactory, statoblast_securityPool_SecurityPool_SecurityPool } from '../../types/contractArtifact'
import { verifyRuntimeIdentity } from '../../../../bots/shared/src/monitoring/runtime-identity'
import { requireAddress } from './manifest'

const abi = parseAbi(['function zoltar() view returns (address)', 'function securityPoolImplementation() view returns (address)'])

type CompiledRuntime = { object: string; immutableReferences?: unknown }

function verifyCompiledRuntime(code: unknown, runtime: CompiledRuntime, label: string) {
	if (typeof code !== 'string' || !/^0x(?:[0-9a-fA-F]{2})+$/.test(code)) throw new Error(`${label} runtime is missing`)
	const references: Record<string, { start: number; length: number }[]> = {}
	if (!isObjectRecord(runtime.immutableReferences)) throw new Error(`${label} compiler immutable references are missing`)
	for (const [id, entries] of Object.entries(runtime.immutableReferences)) {
		if (!Array.isArray(entries)) throw new Error(`Invalid ${label} immutable references`)
		references[id] = entries.map(entry => {
			if (!isObjectRecord(entry) || typeof entry['start'] !== 'number' || typeof entry['length'] !== 'number') throw new Error(`Invalid ${label} immutable reference`)
			return { start: entry['start'], length: entry['length'] }
		})
	}
	verifyRuntimeIdentity(code as Hex, { runtimeCodeHash: keccak256(`0x${runtime.object}`), runtimeCodeLength: runtime.object.length / 2, immutableReferences: references }, label)
}

async function callFactory(rpc: (method: string, params: readonly unknown[]) => Promise<unknown>, factory: string, functionName: 'zoltar' | 'securityPoolImplementation') {
	const value = await rpc('eth_call', [{ to: factory, data: encodeFunctionData({ abi, functionName }) }, 'latest'])
	if (typeof value !== 'string' || !/^0x[0-9a-fA-F]+$/.test(value)) throw new Error('Invalid factory generation response')
	const actual = decodeFunctionResult({ abi, functionName, data: value as Hex })
	if (typeof actual !== 'string') throw new Error('Invalid factory generation response')
	return actual
}

/** Authenticate compiler runtime and the factory's protocol generation before deploying Trading. */
export async function requireCoreFactoryRuntime(manifest: unknown, code: unknown, factory: string, rpc: (method: string, params: readonly unknown[]) => Promise<unknown>) {
	verifyCompiledRuntime(code, statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.evm.deployedBytecode, 'SecurityPoolFactory')
	if (!isObjectRecord(manifest)) throw new Error('Core manifest is missing')
	const steps = manifest['deploymentSteps']
	const step = Array.isArray(steps) ? steps.find(item => isObjectRecord(item) && item['id'] === 'zoltar') : undefined
	const contracts = manifest['contracts']
	const contract = isObjectRecord(contracts) ? (contracts['Zoltar'] ?? contracts['zoltar']) : undefined
	let protocolAddress = isObjectRecord(contract) ? contract['address'] : (contract ?? manifest['zoltar'])
	if (isObjectRecord(step)) protocolAddress = step['address']
	const protocol = requireAddress(protocolAddress, 'Core manifest Zoltar')
	if ((await callFactory(rpc, factory, 'zoltar')).toLowerCase() !== protocol.toLowerCase()) throw new Error('SecurityPoolFactory belongs to another protocol generation')
	// The factory's constructor created the security pool implementation every pool clones; its runtime pins the generation.
	const implementation = await callFactory(rpc, factory, 'securityPoolImplementation')
	verifyCompiledRuntime(await rpc('eth_getCode', [implementation, 'latest']), statoblast_securityPool_SecurityPool_SecurityPool.evm.deployedBytecode, 'SecurityPool implementation')
}
