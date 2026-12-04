import { isPlainRecord } from '@zoltar/core-shared/validation/guards'
import type { Deployment } from './unreachable-deployments.mts'

type ConstructorInput = { type: string }
type CompiledContract = { file: string; name: string; bytecode: string; inputs: readonly ConstructorInput[] }

/**
 * The integer and boolean constructor arguments in ABI-encoded data. Each static argument fills one head word; a dynamic
 * one fills its word with an offset and is not decoded, and a static tuple or fixed array, which spans several words,
 * ends decoding.
 */
export function decodeConstructorValues(encoded: string, inputs: readonly ConstructorInput[]): (bigint | boolean | undefined)[] {
	const values: (bigint | boolean | undefined)[] = []
	let word = 0
	for (const { type } of inputs) {
		if (/^tuple|\[\d+\]$/.test(type)) break
		const hex = encoded.slice(word * 64, word * 64 + 64)
		word += 1
		const integer = /^(u?)int(\d*)$/.exec(type)
		if (hex.length !== 64) values.push(undefined)
		else if (type === 'bool') values.push(BigInt(`0x${hex}`) !== 0n)
		else if (integer === null) values.push(undefined)
		else {
			const raw = BigInt(`0x${hex}`)
			const bits = BigInt(integer[2] === '' || integer[2] === undefined ? 256 : Number(integer[2]))
			values.push(integer[1] === 'u' || raw < 2n ** (bits - 1n) ? raw : raw - 2n ** 256n)
		}
	}
	return values
}

/**
 * Finds which contract an outside deployment creates: its data is the creation code, optionally after a 32-byte CREATE2
 * salt, followed by the constructor arguments. A factory's creation code embeds the code of what it creates, so the
 * longest creation code that starts the data wins.
 */
export function matchDeployment(data: string, contracts: readonly CompiledContract[]): { contract: CompiledContract; arguments: string } | undefined {
	const body = data.startsWith('0x') ? data.slice(2) : data
	let best: { contract: CompiledContract; arguments: string } | undefined
	for (const contract of contracts) {
		if (contract.bytecode === '' || (best !== undefined && best.contract.bytecode.length >= contract.bytecode.length)) continue
		for (const start of [0, 64]) {
			if (body.startsWith(contract.bytecode, start)) best = { contract, arguments: body.slice(start + contract.bytecode.length) }
		}
	}
	return best
}

/** The compiled contracts of the scanned sources, from the generated artifact module, keyed like `dir_File_Contract`. */
async function loadCompiledContracts(contracts: readonly { file: string; name: string }[]): Promise<CompiledContract[]> {
	const artifacts: Record<string, unknown> = await import('../../solidity/ts/types/contractArtifact.ts')
	return contracts.flatMap(({ file, name }) => {
		const key = `${file
			.replace(/^solidity\/contracts\//, '')
			.replace(/\.sol$/, '')
			.replaceAll('/', '_')}_${name}`
		const artifact = artifacts[key]
		const evm = isPlainRecord(artifact) ? artifact['evm'] : undefined
		const bytecode = isPlainRecord(evm) && isPlainRecord(evm['bytecode']) ? evm['bytecode']['object'] : undefined
		const abi = isPlainRecord(artifact) && Array.isArray(artifact['abi']) ? artifact['abi'] : []
		const constructorEntry = abi.find(entry => isPlainRecord(entry) && entry['type'] === 'constructor')
		const inputs = isPlainRecord(constructorEntry) && Array.isArray(constructorEntry['inputs']) ? constructorEntry['inputs'].flatMap(input => (isPlainRecord(input) && typeof input['type'] === 'string' ? [{ type: input['type'] }] : [])) : []
		return typeof bytecode === 'string' ? [{ file, name, bytecode, inputs }] : []
	})
}

/**
 * Runs each step of the Sepolia and mainnet Zoltar and Statoblast deployment plans, for both genesis outcomes, against a
 * client that records the transaction it is asked to send instead of sending it, and decodes the constructor arguments of
 * each contract the repository compiles. Steps that read the chain before sending, such as installing the CREATE2
 * deployers, deploy nothing of ours and are skipped. Trading roots are left out: the trading app deploys them with a fee
 * its user chooses, so the plan's fee is not the only one.
 */
export async function captureDeployments(contracts: readonly { file: string; name: string }[]): Promise<Map<string, Deployment[]>> {
	const { getDeploymentSteps } = await import('../../ui/statoblastShared/ts/protocol/deployment.ts')
	const { getDeploymentSteps: getZoltarDeploymentSteps } = await import('../../ui/zoltarShared/ts/protocol/deployment.ts')
	const { getGenesisNetworkProfile, MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE } = await import('../../ui/coreShared/ts/wallet/networkProfile.ts')
	const compiled = await loadCompiledContracts(contracts)
	const deployments = new Map<string, Deployment[]>()
	const seen = new Set<string>()
	const recorded = new Error('recorded instead of sent')
	for (const network of [SEPOLIA_NETWORK_PROFILE, MAINNET_NETWORK_PROFILE]) {
		for (const outcome of ['yes', 'no'] as const) {
			const profile = getGenesisNetworkProfile(network, outcome)
			const steps = [...getDeploymentSteps(profile), ...getZoltarDeploymentSteps(profile)]
			for (const step of steps) {
				let sent: unknown
				const recorder = new Proxy(
					{},
					{
						get: (_target, property) => {
							if (property !== 'sendTransaction') return undefined
							return async (transaction: unknown) => {
								sent = isPlainRecord(transaction) ? transaction['data'] : undefined
								throw recorded
							}
						},
					},
				)
				try {
					await Reflect.apply(step.deploy, undefined, [recorder])
				} catch (error) {
					// The recorder implements only `sendTransaction`; a step that needs more fails before sending and is skipped.
					if (error !== recorded) continue
				}
				const match = typeof sent === 'string' ? matchDeployment(sent, compiled) : undefined
				if (match === undefined) continue
				const key = `${match.contract.file}:${match.contract.name}`
				const label = `${network.id} ${outcome}`
				// The Zoltar steps appear in both plans; one contract deployed twice the same way is one deployment.
				const identity = `${key}|${label}|${match.arguments}`
				if (seen.has(identity)) continue
				seen.add(identity)
				deployments.set(key, [...(deployments.get(key) ?? []), { label, values: decodeConstructorValues(match.arguments, match.contract.inputs) }])
			}
		}
	}
	return deployments
}
