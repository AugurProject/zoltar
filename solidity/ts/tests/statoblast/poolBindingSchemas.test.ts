import { describe, expect, test } from 'bun:test'
import { decodeFunctionData, encodeAbiParameters, encodeDeployData, type AbiFunction, type AbiParameter, type AbiValue, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { boundCloneInitCode, buildSecurityPoolDeploymentRequest, capitalCloneBindings } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { test_statoblast_PoolBindingsHarness_PoolBindingsHarness as artifact, statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact } from '../../types/contractArtifact'
import { deployContract } from '../../testSupport/deployContract'
import { useSecurityPoolFixture } from './securityPoolFixture'

function sample(parameter: AbiParameter, sequence: { next: bigint }): AbiValue {
	if (parameter.type === 'tuple') {
		if (parameter.components === undefined) throw new Error('Missing schema components')
		return Object.fromEntries(
			parameter.components.map(component => {
				if (!component.name) throw new Error('Missing schema field name')
				return [component.name, sample(component, sequence)]
			}),
		)
	}
	const value = sequence.next++
	return parameter.type === 'address' ? `0x${value.toString(16).padStart(40, '0')}` : value
}

function fields(parameters: readonly AbiParameter[]): readonly AbiParameter[] {
	return parameters.flatMap(parameter => (parameter.components === undefined ? [parameter] : fields(parameter.components)))
}

const encoders: readonly AbiFunction[] = artifact.abi.filter(entry => entry.type === 'function' && entry.name.startsWith('encode'))

const one: Address = '0x0000000000000000000000000000000000000001'
const two: Address = '0x0000000000000000000000000000000000000002'

describe('pool and capital binding schemas', () => {
	const fixture = useSecurityPoolFixture()
	for (const encoder of encoders) {
		test(`${encoder.name}: every field reader matches the compiler schema and enforces exact length`, async () => {
			const client = fixture.owner()
			const implementation = await deployContract(client, encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}` }))
			const args = encoder.inputs.map(parameter => sample(parameter, { next: 1n }))
			const bindings = encodeAbiParameters(encoder.inputs, args)
			expect(await client.readContract({ abi: [encoder], address: implementation, functionName: encoder.name, args })).toBe(bindings)
			const address = await deployContract(client, boundCloneInitCode(implementation, bindings))
			const pool = encoder.name === 'encodePool'
			const word = (address: Address, index: number) => client.readContract({ abi: artifact.abi, address, functionName: pool ? 'poolWord' : 'capitalWord', args: [index] })
			for (const [index, field] of fields(encoder.inputs).entries()) {
				const raw = bindings.slice(2 + index * 64, 2 + (index + 1) * 64)
				expect(await word(address, index)).toBe(BigInt(`0x${raw}`))
				if (field.type === 'address') expect((await client.readContract({ abi: artifact.abi, address, functionName: pool ? 'poolAddress' : 'capitalAddress', args: [index] })).toLowerCase()).toBe(`0x${raw.slice(24)}`)
			}
			await expect(word(implementation, 0)).rejects.toThrow('Module requires a clone')
			for (const malformed of [bindings.slice(0, -64), `${bindings}${'00'.repeat(32)}`]) {
				const payload: Hex = `0x${malformed.slice(2)}`
				const address = await deployContract(client, boundCloneInitCode(implementation, payload))
				await expect(word(address, 0)).rejects.toThrow('Module requires a clone')
			}
			if (pool) {
				for (const [index, field] of fields(encoder.inputs).entries()) {
					if (field.type === 'uint256') continue
					const dirty: Hex = `0x${bindings.slice(2, 2 + index * 64)}${'ff'.repeat(32)}${bindings.slice(2 + (index + 1) * 64)}`
					const address = await deployContract(client, boundCloneInitCode(implementation, dirty))
					await expect(client.readContract({ abi: artifact.abi, address, functionName: 'readPool' })).rejects.toThrow()
				}
				expect(encodeAbiParameters(encoder.inputs, [await client.readContract({ abi: artifact.abi, address, functionName: 'readPool' })])).toBe(bindings)
			}
		})
	}

	test('shared TypeScript encoders agree with Solidity pool and capital schemas', async () => {
		const client = fixture.owner()
		const address = await deployContract(client, encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}` }))
		const origin = { collateralToken: one, minimumReportCollateral: 100n, universeId: 3n, securityMultiplierBps: 12500n, reportPriorityFeeAttoEthPerGas: 5n }
		const economics = { annualFeeBps: 321n, minimumPurchaseFeeAttoEth: 17n, minimumCommitmentAttoEth: 12345n, minimumOutcomeRate: 1234567890123456n, purchaseFeePeriod: 2n * 86400n, resolutionFeePeriod: 9n * 86400n }
		const request = buildSecurityPoolDeploymentRequest({ owner: one, factory: two, origin, questionAdmissionPolicy: two, economics })
		const decoded = decodeFunctionData({ abi: factoryArtifact.abi, data: request.data })
		if (decoded.functionName !== 'deploySecurityPool') throw new Error('Unexpected deployment request')
		expect(decoded.args[0]).toBe(await client.readContract({ abi: artifact.abi, address, functionName: 'encodePool', args: [{ origin, questionAdmissionPolicy: two, economics }] }))
		const capital = { universeId: 6n, repToken: one, securityPool: two, zoltar: one, securityMultiplierBps: 12500n, minimumCommitmentAttoEth: 8n, lifecycleDelegate: two, settlement: one, forkAuthority: two }
		expect(capitalCloneBindings({ ...capital, settlementAuthority: capital.settlement })).toBe(await client.readContract({ abi: artifact.abi, address, functionName: 'encodeCapital', args: [capital] }))
	})
})
