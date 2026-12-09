import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, getCreate2Address, keccak256, parseAbiParameters, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { createStatoblastInitCodes } from './initCodes.js'
import { mapSecurityPoolModules, SECURITY_POOL_MODULE_IDS, securityPoolModuleList } from './deploymentAddresses.js'

const proxy: Address = '0x0000000000000000000000000000000000000001'
const zoltar: Address = '0x0000000000000000000000000000000000000002'
const questionData: Address = '0x0000000000000000000000000000000000000003'
const weth: Address = '0x0000000000000000000000000000000000000004'
const zeroSalt: Hex = `0x${'00'.repeat(32)}`
const artifact = (id: number, inputs = '') => ({ abi: [{ type: 'constructor' as const, stateMutability: 'nonpayable' as const, inputs: parseAbiParameters(inputs) }], evm: { bytecode: { object: `60${id.toString(16).padStart(2, '0')}6000` } } })
const artifacts = {
	escalationGameDepositDelegate: artifact(2),
	escalationGameFactory: artifact(3, 'address'),
	multicall3: artifact(4),
	openOracle: artifact(5),
	sharedPoolPriceFeed: artifact(6),
	securityPoolFactory: artifact(9, 'address,address,address,address,address,address,address,bytes32,address[11]'),
	securityPool: artifact(26),
	questionForker: artifact(10, 'address'),
	shareTokenFactory: artifact(15, 'address'),
	securityPoolModules: mapSecurityPoolModules(id => artifact(30 + SECURITY_POOL_MODULE_IDS.indexOf(id))),
}
const builders = createStatoblastInitCodes(artifacts, { proxyDeployerAddress: proxy, zeroSalt })
const constructorArgs = (code: Hex) => `0x${code.slice(10)}` as const

describe('shared capital infrastructure init codes', () => {
	test('the combined native forker binds the protocol directly', () => {
		const code = builders.getQuestionForkerByteCode(zoltar)
		expect(constructorArgs(code)).toBe(encodeAbiParameters(parseAbiParameters('address'), [zoltar]))
		const addresses = builders.createInfraContractAddresses(weth, { getZoltarAddress: () => zoltar, getZoltarQuestionDataAddress: () => questionData })()
		expect(addresses.questionForker).toBe(getCreate2Address({ bytecode: code, from: proxy, salt: zeroSalt }))
	})

	test('only the settlement book implementation takes a constructor parameter and all module addresses are distinct', () => {
		const addresses = builders.createInfraContractAddresses(weth, { getZoltarAddress: () => zoltar, getZoltarQuestionDataAddress: () => questionData })()
		for (const id of SECURITY_POOL_MODULE_IDS) {
			const code = builders.getSecurityPoolModuleByteCode(id)
			expect(constructorArgs(code)).toBe(id === 'securityPoolSettlementBookImplementation' ? encodeAbiParameters(parseAbiParameters('uint48'), [86_400]) : '0x')
			expect(addresses[id]).toBe(getCreate2Address({ bytecode: code, from: proxy, salt: zeroSalt }))
		}
		expect(new Set(SECURITY_POOL_MODULE_IDS.map(id => addresses[id])).size).toBe(11)
	})

	test('the factory pins the security pool creation code hash and the module implementations in security pool constructor order', () => {
		const addresses = builders.createInfraContractAddresses(weth, { getZoltarAddress: () => zoltar, getZoltarQuestionDataAddress: () => questionData })()
		const factoryCode = builders.getSecurityPoolFactoryByteCode(addresses)
		expect(constructorArgs(factoryCode)).toBe(
			encodeAbiParameters(parseAbiParameters('address,address,address,address,address,address,address,bytes32,address[11]'), [
				addresses.questionForker,
				addresses.zoltarQuestionData,
				addresses.escalationGameFactory,
				addresses.openOracle,
				addresses.zoltar,
				addresses.shareTokenFactory,
				addresses.sharedPoolPriceFeedImplementation,
				keccak256(builders.getSecurityPoolCreationCode()),
				securityPoolModuleList(addresses),
			]),
		)
		expect(addresses.securityPoolFactory).toBe(getCreate2Address({ bytecode: factoryCode, from: proxy, salt: zeroSalt }))
	})

	test('the one shared price feed implementation binds WETH and OpenOracle ahead of the oracle settlement parameters', () => {
		const addresses = builders.createInfraContractAddresses(weth, { getZoltarAddress: () => zoltar, getZoltarQuestionDataAddress: () => questionData })()
		const code = builders.getSharedPoolPriceFeedImplementationByteCode(weth, addresses.openOracle)
		expect(code.startsWith('0x60066000')).toBe(true)
		expect(`0x${code.slice(10, 10 + 128)}`).toBe(encodeAbiParameters(parseAbiParameters('address,address'), [weth, addresses.openOracle]))
		expect(addresses.sharedPoolPriceFeedImplementation).toBe(getCreate2Address({ bytecode: code, from: proxy, salt: zeroSalt }))
	})
})
