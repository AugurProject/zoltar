import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, encodeDeployData, encodeFunctionData, type AbiFunction, type AbiValue, type AbiParameter, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { boundCloneInitCode, capitalCloneBindings, feeStreamsCloneBindings, repairAuctionCloneBindings } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { test_statoblast_TypedBindingsHarness_TypedBindingsHarness as artifact } from '../types/contractArtifact'
import { questionLedgerCloneBindings } from '../testSupport/evm/questionLedgerAddressDerivation'
import { deployContract } from '../testSupport/deployContract'
import { useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// Derive named values and the decoder ABI from the compiler, independently of
// the shared TypeScript encoders. Every field gets a distinct nonzero value.
function sample(parameter: AbiParameter, sequence: { next: bigint }): AbiValue {
	if (parameter.type === 'tuple') {
		if (parameter.components === undefined) throw new Error('Tuple binding schema is missing components')
		return Object.fromEntries(
			parameter.components.map(component => {
				if (component.name === undefined || component.name === '') throw new Error('Binding field is missing its name')
				return [component.name, sample(component, sequence)]
			}),
		)
	}
	const value = sequence.next++
	return parameter.type === 'address' ? `0x${value.toString(16).padStart(40, '0')}` : value
}

function scalarFields(parameters: readonly AbiParameter[]): readonly AbiParameter[] {
	return parameters.flatMap(parameter => {
		if (parameter.type !== 'tuple') return [parameter]
		if (parameter.components === undefined) throw new Error('Tuple binding schema is missing components')
		return scalarFields(parameter.components)
	})
}

const encoders: readonly AbiFunction[] = artifact.abi.filter(entry => entry.type === 'function' && entry.name.startsWith('encode'))
const one: Address = '0x0000000000000000000000000000000000000001'
const two: Address = '0x0000000000000000000000000000000000000002'
const three: Address = '0x0000000000000000000000000000000000000003'
const four: Address = '0x0000000000000000000000000000000000000004'
const five: Address = '0x0000000000000000000000000000000000000005'
const six: Address = '0x0000000000000000000000000000000000000006'
const seven: Address = '0x0000000000000000000000000000000000000007'

describe('typed immutable clone bindings', () => {
	const fixture = useSecurityPoolFixture()
	for (const encoder of encoders) {
		test(`${encoder.name}: Solidity encoding and clone reads use the same named schema`, async () => {
			const client = fixture.owner()
			const implementation = await deployContract(client, encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}` }))
			const config = encoder.inputs.map(parameter => sample(parameter, { next: 1n }))
			const bindings = encodeAbiParameters(encoder.inputs, config)
			expect(await client.readContract({ abi: [encoder], address: implementation, functionName: encoder.name, args: config })).toBe(bindings)
			const reader: AbiFunction = { type: 'function', name: encoder.name.replace('encode', 'read'), stateMutability: 'view', inputs: [], outputs: encoder.inputs }
			const clone = await deployContract(client, boundCloneInitCode(implementation, bindings))
			// Comparing raw ABI output also covers narrow integer types without
			// depending on the client's number/bigint decoding convention.
			const read = (address: Address) => client.call({ to: address, data: encodeFunctionData({ abi: [reader], functionName: reader.name }) })
			expect((await read(clone)).data).toBe(bindings)
			await expect(read(implementation)).rejects.toThrow('Module requires a clone')
			const fields = scalarFields(encoder.inputs)
			expect(bindings.length).toBe(2 + fields.length * 64)
			for (const [index, field] of fields.entries()) {
				if (field.type === 'uint256') continue
				// Noncanonical address padding and values beyond a narrow uint's
				// range must fail decoding rather than silently truncate.
				const dirty: Hex = `0x${bindings.slice(2, 2 + index * 64)}${'ff'.repeat(32)}${bindings.slice(2 + (index + 1) * 64)}`
				const wrong = await deployContract(client, boundCloneInitCode(implementation, dirty))
				await expect(read(wrong)).rejects.toThrow()
			}

			for (const malformed of [bindings.slice(0, -64), `${bindings}${'00'.repeat(32)}`]) {
				const payload: Hex = `0x${malformed.slice(2)}`
				const wrong = await deployContract(client, boundCloneInitCode(implementation, payload))
				await expect(read(wrong)).rejects.toThrow('Module requires a clone')
			}
		})
	}

	test('shared TypeScript encoders agree with the canonical Solidity schemas', async () => {
		const client = fixture.owner()
		const address = await deployContract(client, encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}` }))
		const capital = { universeId: 6n, repToken: one, securityPool: two, zoltar: three, securityMultiplierBps: 7n, minimumCommitmentAttoEth: 8n, lifecycleDelegate: four, repairAuctionDelegate: five, settlement: six, forkAuthority: seven }
		expect(capitalCloneBindings({ ...capital, settlementAuthority: capital.settlement })).toBe(await client.readContract({ abi: artifact.abi, address, functionName: 'encodeSecurityPoolCapital', args: [capital] }))
		const ledger = { securityPool: one, parent: two, shareToken: three, priceFeed: four, repToken: five, universeId: 6n, questionId: 7n, statoblastSecurityMultiplierBps: 8n }
		expect(questionLedgerCloneBindings(ledger)).toBe(await client.readContract({ abi: artifact.abi, address, functionName: 'encodeQuestionLedger', args: [ledger] }))
		const streams = { capitalLedger: one, purchaseFeePeriod: 2, resolutionFeePeriod: 3 }
		expect(feeStreamsCloneBindings(streams)).toBe(await client.readContract({ abi: artifact.abi, address, functionName: 'encodeSecurityPoolCapitalFeeStreams', args: [streams] }))
		const auction = { forkAuthority: one, securityPool: two, universeId: 3n, closesAt: 4n, inventoryAttoRep: 5n, shortfallAttoEth: 6n, capitalLedger: three, collateralToken: four, minimumCommitmentAttoEth: 7n, securityMultiplierBps: 12_500n }
		expect(repairAuctionCloneBindings(auction)).toBe(await client.readContract({ abi: artifact.abi, address, functionName: 'encodeSecurityPoolRepairAuction', args: [{ ...auction, capital: auction.capitalLedger, minimumLotAttoEth: auction.minimumCommitmentAttoEth, repGrid: 5n }] }))
	})
})
