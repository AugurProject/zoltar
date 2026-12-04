import { expect, test } from 'bun:test'
import { captureDeployments, decodeConstructorValues, matchDeployment } from './unreachable-deployment-plan.mts'

const word = (value: bigint) => (value < 0n ? 2n ** 256n + value : value).toString(16).padStart(64, '0')

test('integer and boolean constructor arguments decode from their head words, and other types are left undecoded', () => {
	const encoded = [word(30n), word(-2n), word(1n), word(0xabcn), word(0x80n)].join('')
	expect(decodeConstructorValues(encoded, [{ type: 'uint256' }, { type: 'int8' }, { type: 'bool' }, { type: 'address' }, { type: 'string' }])).toEqual([30n, -2n, true, undefined, undefined])
	// A static tuple spans several words, so the arguments after it cannot be located by position.
	expect(decodeConstructorValues([word(1n), word(2n), word(3n)].join(''), [{ type: 'uint256' }, { type: 'tuple' }, { type: 'uint256' }])).toEqual([1n])
	expect(decodeConstructorValues(word(1n), [{ type: 'uint256' }, { type: 'uint256' }])).toEqual([1n, undefined])
})

test('deployment data matches the longest creation code it starts with, after an optional CREATE2 salt', () => {
	const child = { file: 'A.sol', name: 'Child', bytecode: 'aa', inputs: [] }
	const factory = { file: 'A.sol', name: 'Factory', bytecode: 'aabb', inputs: [] }
	expect(matchDeployment(`0xaabb${word(7n)}`, [child, factory])).toEqual({ contract: factory, arguments: word(7n) })
	expect(matchDeployment(`0x${word(0n)}aa${word(7n)}`, [child, factory])).toEqual({ contract: child, arguments: word(7n) })
	// Creation code embedded later in the data, such as a factory's copy of what it creates, is not a match.
	expect(matchDeployment(`0xccaa${word(7n)}`, [child, factory])).toBeUndefined()
})

test('the captured plans record each Zoltar deployment and leave out trading roots, whose fee the trading app lets its user choose', async () => {
	const zoltar = { file: 'solidity/contracts/Zoltar.sol', name: 'Zoltar' }
	const factory = { file: 'solidity/contracts/trading/TwoWayConstantProductFactory.sol', name: 'TwoWayConstantProductFactory' }
	const deployments = await captureDeployments([zoltar, factory])
	expect(deployments.has(`${factory.file}:${factory.name}`)).toBe(false)
	const recorded = deployments.get(`${zoltar.file}:${zoltar.name}`) ?? []
	expect(recorded.map(deployment => deployment.label)).toEqual(['sepolia yes', 'sepolia no', 'mainnet yes', 'mainnet no'])
	// Addresses are never folded; the fork divisors are protocol configuration.
	for (const deployment of recorded) expect(deployment.values).toEqual([undefined, undefined, 20n, 5n])
})
