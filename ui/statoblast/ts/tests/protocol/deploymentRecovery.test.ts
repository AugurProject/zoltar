import { getZoltarContractAddresses } from '@zoltar/ui-zoltar-shared/protocol/zoltarDeploymentHelpers.js'
import { expect, test } from 'bun:test'
import { createPublicClient, custom, encodeAbiParameters, encodeFunctionData, getCreate2Address, getCreateAddress, keccak256, parseAbi, parseAbiParameters, RpcError, type Hash, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { securityPoolModuleList } from '@zoltar/statoblast-shared/deployment/deploymentAddresses'
import { createMockReadClient } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { testDouble } from '@zoltar/ui-core-shared/tests/testUtils/testDouble.js'
import type { ReadClient } from '@zoltar/ui-core-shared/wallet/chainBackend.js'
import { installActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { createFakeBackend } from '@zoltar/ui-core-shared/tests/testUtils/fakeBackend.js'
import * as recovery from '@zoltar/ui-statoblast-shared/protocol/deploymentRecovery.js'
import { getInfraContractAddresses } from '@zoltar/ui-statoblast-shared/protocol/deploymentHelpers.js'
import { boundCloneInitCode } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { statoblast_securityPool_admission_SecurityPoolHorizonAdmissionPolicy_SecurityPoolHorizonAdmissionPolicy as horizonRules } from '@zoltar/ui-statoblast-shared/contractArtifact.js'

const owner = '0x4000000000000000000000000000000000000004'
const nonce = 9n
const head = 50n
const blockHash: Hash = `0x${'11'.repeat(32)}`
const block = (number: bigint) => testDouble<Awaited<ReturnType<ReadClient['getBlock']>>>({ number, hash: blockHash })
const unsupported = () => new RpcError('Unsupported block tag', { code: -32602 })

test('reads an exact storage word at the requested block', async () => {
	const slot: Hash = `0x${'00'.repeat(31)}07`
	const value: Hash = `0x${'00'.repeat(31)}08`
	const client = createPublicClient({
		transport: custom({
			request: async ({ method, params }) => {
				expect(method).toBe('eth_getStorageAt')
				expect(params).toEqual([owner, '0x7', '0x32'])
				return value
			},
		}),
	})
	expect(await client.getStorageAt({ address: owner, slot, blockNumber: head })).toBe(value)
})

for (const supportsSafe of [true, false]) {
	test(`recovers rules using ${supportsSafe ? 'safe' : 'a confirmed block'} when finalized is unavailable`, async () => {
		const calls: string[] = []
		const confirmed = supportsSafe ? head : head - 12n
		const client = {
			getBlock: async ({ blockNumber, blockTag } = {}) => {
				calls.push(blockNumber?.toString() ?? blockTag ?? 'latest')
				if (blockTag === 'finalized' || (blockTag === 'safe' && !supportsSafe)) throw unsupported()
				return block(blockNumber ?? head)
			},
			getTransactionCount: async ({ blockNumber }) => {
				expect(blockNumber).toBe(confirmed)
				return nonce + 1n
			},
			...createMockReadClient(async request => (request.functionName === 'questionData' ? getZoltarContractAddresses().zoltarQuestionData : 86400n)),
			getCode: async ({ address, blockNumber }) => {
				expect(address).toBe(getCreateAddress({ from: owner, nonce }))
				expect(blockNumber).toBe(confirmed)
				return `0x${horizonRules.evm.deployedBytecode.object}`
			},
		} satisfies Partial<ReadClient>
		expect(await recovery.recoverQuestionRules(testDouble<ReadClient>(client), owner, nonce, 'horizon', 0n, [], 86400n)).toEqual({ rules: getCreateAddress({ from: owner, nonce }) })
		expect(calls).toEqual(supportsSafe ? ['finalized', 'safe', `${head}`] : ['finalized', 'safe', 'latest', `${confirmed}`, `${confirmed}`])
	})
}

const unavailableFinalityResponses = [
	{ label: 'geth errors with context', response: (tag: string) => new RpcError(`eth_getBlockByNumber: ${tag} block not found in canonical chain`, { code: -32000 }) },
	{ label: 'plain provider errors', response: (tag: string) => new Error(`RPC upstream: ${tag} block not found`) },
	{ label: 'provider errors supplied as text', response: (tag: string) => `RPC upstream: ${tag} block not found` },
	{ label: 'null finality blocks', response: () => null },
]

for (const { label, response } of unavailableFinalityResponses) {
	test(`falls back through both finality tags for ${label}`, async () => {
		const calls: string[] = []
		const client = testDouble<ReadClient>({
			getBlock: async ({ blockNumber, blockTag }: { blockNumber?: bigint; blockTag?: string } = {}) => {
				calls.push(blockNumber?.toString() ?? blockTag ?? 'latest')
				if (blockTag === 'finalized' || blockTag === 'safe') {
					const result = response(blockTag)
					if (result !== null) throw result
					return result
				}
				return block(blockNumber ?? head)
			},
			getTransactionCount: async () => nonce + 1n,
			...createMockReadClient(async request => (request.functionName === 'questionData' ? getZoltarContractAddresses().zoltarQuestionData : 86400n)),
			getCode: async () => `0x${horizonRules.evm.deployedBytecode.object}`,
		})
		expect(await recovery.recoverQuestionRules(client, owner, nonce, 'horizon', 0n, [], 86400n)).toEqual({ rules: getCreateAddress({ from: owner, nonce }) })
		expect(calls).toEqual(['finalized', 'safe', 'latest', '38', '38'])
	})
}

test('hashless rules recovery adopts a matching contract from a later confirmed nonce', async () => {
	const checked: string[] = []
	const expected = getCreateAddress({ from: owner, nonce: nonce + 2n })
	const client = testDouble<ReadClient>({
		getBlock: async () => block(head),
		getTransactionCount: async () => nonce + 3n,
		...createMockReadClient(async request => (request.functionName === 'questionData' ? getZoltarContractAddresses().zoltarQuestionData : 86400n)),
		getCode: async ({ address }: { address: string }) => {
			checked.push(address)
			return address === expected ? `0x${horizonRules.evm.deployedBytecode.object}` : '0x'
		},
	})
	expect(await recovery.recoverQuestionRules(client, owner, nonce, 'horizon', 0n, [], 86400n, true)).toEqual({ rules: expected })
	expect(checked).toEqual([0n, 1n, 2n].map(offset => getCreateAddress({ from: owner, nonce: nonce + offset })))
})

test('hashless rules recovery is bounded and tells the caller when the scan is incomplete', async () => {
	const checked: string[] = []
	const client = testDouble<ReadClient>({
		getBlock: async () => block(head),
		getTransactionCount: async () => nonce + 18n,
		...createMockReadClient(async request => (request.functionName === 'questionData' ? getZoltarContractAddresses().zoltarQuestionData : 86400n)),
		getCode: async ({ address }: { address: string }) => {
			checked.push(address)
			return '0x'
		},
	})
	expect(await recovery.recoverQuestionRules(client, owner, nonce, 'horizon', 0n, [], 86400n, true)).toEqual({ rules: undefined, scanLimitReached: true })
	expect(checked).toEqual(Array.from({ length: 16 }, (_, offset) => getCreateAddress({ from: owner, nonce: nonce + BigInt(offset) })))
})

const factorySource = 'contracts/statoblast/factories/SecurityPoolFactory.sol'
const factoryAbi = parseAbi(['function deploySecurityPool(bytes configuration) returns (address)'])
const saltParameters = parseAbiParameters('address, uint256')

type CompiledContract = { abi: readonly { type: string; inputs?: readonly { name: string; components?: readonly unknown[] }[] }[]; storageLayout: { storage: readonly { label: string; slot: string; type: string; offset: number }[] } }
type CompiledContracts = { contracts: Record<string, { SecurityPoolFactory?: CompiledContract; SecurityPool?: CompiledContract }> }
const readCompiledContracts = async (): Promise<CompiledContracts> => Bun.file(new URL('../../../../../solidity/artifacts/Contracts.json', import.meta.url)).json()

test('recovery reads the creator counter slot from the compiled SecurityPoolFactory layout', async () => {
	const layout = (await readCompiledContracts()).contracts[factorySource]?.SecurityPoolFactory?.storageLayout.storage.find(field => field.label === 'securityPoolCreationCount')
	if (layout === undefined) throw new Error('Missing SecurityPoolFactory creator counter in compiled storage layout')
	expect(layout).toMatchObject({ type: 't_mapping(t_address,t_uint256)', offset: 0 })
	const restore = installActiveEnvironmentForTesting(createFakeBackend())
	try {
		const slots: Hash[] = []
		const client = testDouble<ReadClient>({
			getStorageAt: async ({ slot }: { slot: Hash }) => {
				slots.push(slot)
				return encodeAbiParameters([{ type: 'uint256' }], [3n])
			},
		})
		expect(await recovery.readSecurityPoolCreationCount(client, owner)).toBe(3n)
		expect(slots).toEqual([keccak256(encodeAbiParameters(saltParameters, [owner, BigInt(layout.slot)]))])
	} finally {
		restore()
	}
})

test('the factory pins one address per compiled SecurityPool module', async () => {
	const poolConstructor = (await readCompiledContracts()).contracts['contracts/statoblast/securityPool/SecurityPool.sol']?.SecurityPool?.abi.find(entry => entry.type === 'constructor')
	const modules = poolConstructor?.inputs?.find(input => input.name === 'deployment')?.components
	if (modules === undefined) throw new Error('Missing SecurityPool constructor modules in compiled ABI')
	expect(securityPoolModuleList(getInfraContractAddresses())).toHaveLength(modules.length)
})

for (const { initialCount, missingRead, failure } of [
	{ initialCount: undefined, missingRead: 'nonce', failure: new RpcError('missing trie node at requested block', { code: -32000 }) },
	{ initialCount: 0n, missingRead: 'counter', failure: new RpcError('state at block #46 is pruned', { code: -32000 }) },
	{ initialCount: undefined, missingRead: 'nonce', failure: new Error('No state available for block') },
	{ initialCount: 0n, missingRead: 'counter', failure: new Error('header not found') },
	{ initialCount: undefined, missingRead: 'nonce', failure: new Error('RPC failed') },
]) {
	test(`classifies legacy or wide-range recovery failure reading historical ${missingRead}: ${failure.message}`, async () => {
		const restore = installActiveEnvironmentForTesting(createFakeBackend())
		try {
			const request = {
				to: getInfraContractAddresses().securityPoolFactory,
				data: encodeFunctionData({ abi: factoryAbi, functionName: 'deploySecurityPool', args: ['0x'] }),
			}
			const client = testDouble<ReadClient>({
				getBlock: async () => block(head),
				getTransactionCount: async ({ blockNumber }: { blockNumber: bigint }) => {
					if (blockNumber < head && missingRead === 'nonce') throw failure
					return blockNumber < 47n ? nonce : nonce + 1n
				},
				getStorageAt: async ({ blockNumber }: { blockNumber: bigint }) => {
					if (blockNumber < head && missingRead === 'counter') throw failure
					return encodeAbiParameters([{ type: 'uint256' }], [65n])
				},
			})
			const result = recovery.recoverSecurityPoolDeployment(client, owner, nonce, request, initialCount)
			await expect(result).rejects.toMatchObject({ name: 'DeploymentHistoryUnavailableError', cause: failure })
		} finally {
			restore()
		}
	})
}

for (const outcome of ['pending', 'no pool', 'unchanged counter', 'pool', 'legacy pool', 'reorg'] as const) {
	test(`checks deployment recovery with ${outcome} from the confirmed nonce and factory state`, async () => {
		const restore = installActiveEnvironmentForTesting(createFakeBackend())
		try {
			const layout = (await readCompiledContracts()).contracts[factorySource]?.SecurityPoolFactory?.storageLayout.storage.find(field => field.label === 'securityPoolCreationCount')
			if (layout === undefined) throw new Error('Missing SecurityPoolFactory creator counter in compiled storage layout')
			expect(layout).toMatchObject({ type: 't_mapping(t_address,t_uint256)', offset: 0 })
			const addresses = getInfraContractAddresses()
			const configuration: Hex = `0x${'00'.repeat(12 * 32)}`
			const request = { to: addresses.securityPoolFactory, data: encodeFunctionData({ abi: factoryAbi, functionName: 'deploySecurityPool', args: [configuration] }) }
			// Every pool is a clone of the implementation the factory's constructor created, binding its configuration.
			const bytecode = boundCloneInitCode(getCreateAddress({ from: addresses.securityPoolFactory, nonce: 2n }), configuration)
			const candidate = getCreate2Address({ from: request.to, salt: keccak256(encodeAbiParameters(saltParameters, [owner, 7n])), bytecode })
			const slots: (bigint | undefined)[] = []
			const probes: unknown[] = []
			const client = testDouble<ReadClient>({
				getBlock: async ({ blockNumber }: { blockNumber?: bigint } = {}) => (blockNumber !== undefined && outcome === 'reorg' ? { ...block(blockNumber), hash: `0x${'22'.repeat(32)}` } : block(blockNumber ?? head)),
				getTransactionCount: async ({ blockNumber }: { blockNumber: bigint }) => (outcome === 'pending' || blockNumber < 47n ? nonce : nonce + 1n),
				getStorageAt: async ({ address, slot, blockNumber }: { address: string; slot: Hash; blockNumber?: bigint }) => {
					expect(address).toBe(request.to)
					expect(slot).toBe(keccak256(encodeAbiParameters(saltParameters, [owner, BigInt(layout.slot)])))
					slots.push(blockNumber)
					return encodeAbiParameters([{ type: 'uint256' }], [blockNumber === 46n || outcome === 'unchanged counter' ? 7n : 8n])
				},
				readContract: async ({ address, functionName, args, blockNumber }: { address: string; functionName: string; args: readonly string[]; blockNumber: bigint }) => {
					expect(address).toBe(request.to)
					expect(functionName).toBe('isSecurityPool')
					expect(blockNumber).toBe(head)
					probes.push(args[0])
					return outcome !== 'no pool' && args[0] === candidate
				},
			})
			const result = await recovery.recoverSecurityPoolDeployment(client, owner, nonce, request, outcome === 'legacy pool' ? undefined : 7n)
			const recoveredPool = outcome === 'no pool' || outcome === 'unchanged counter' ? undefined : candidate
			const slotsWhenSpent = outcome === 'legacy pool' ? [46n, 47n] : [head]
			expect(result).toEqual(outcome === 'pending' || outcome === 'reorg' ? undefined : { pool: recoveredPool })
			expect(probes).toEqual(outcome === 'pending' || outcome === 'unchanged counter' ? [] : [candidate])
			expect(slots).toEqual(outcome === 'pending' ? [] : slotsWhenSpent)
		} finally {
			restore()
		}
	})
}

test('rules recovery requires the selected horizon and canonical question registry', async () => {
	const client = testDouble<ReadClient>({
		getCode: async () => `0x${horizonRules.evm.deployedBytecode.object}`,
		...createMockReadClient(async request => (request.functionName === 'questionData' ? getZoltarContractAddresses().zoltarQuestionData : 86400n)),
	})
	expect(await recovery.matchesQuestionRules(client, owner, 'horizon', 0n, [], 86400n)).toBe(true)
	expect(await recovery.matchesQuestionRules(client, owner, 'horizon', 0n, [], 172800n)).toBe(false)
	const wrongRegistry = { ...client, ...createMockReadClient(async () => owner) }
	expect(await recovery.matchesQuestionRules(wrongRegistry, owner, 'horizon', 0n, [], 86400n)).toBe(false)
})
