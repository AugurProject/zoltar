import { describe, expect, test } from 'bun:test'
import { createPublicClient, custom, encodeAbiParameters, decodeFunctionData, parseAbi, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { buildSecurityPoolMintRequest, loadSecurityPoolMintQuote, type SecurityPoolReadClient } from './securityPool.js'

const trader: Address = '0x0000000000000000000000000000000000000001'
const securityPool: Address = '0x0000000000000000000000000000000000000002'
const pool: Address = '0x0000000000000000000000000000000000000003'
const capitalLedger: Address = '0x0000000000000000000000000000000000000004'
const abi = parseAbi(['function createCompleteSet(uint248 universeId,uint256 questionId,uint256 mintAttoEth,address recipient,uint256 minimumShares,uint256 maximumFee)'])

describe('shared capital complete-set purchases', () => {
	test('binds universe, question, outcome minimum and an explicit fee budget', () => {
		const request = buildSecurityPoolMintRequest({ trader, securityPool, universeId: 7n, questionId: 13n, mintAttoEth: 100n, recipient: trader, minimumShares: 99n, maximumPurchaseFeeAttoEth: 2n })
		expect(request).toMatchObject({ account: trader, to: securityPool, value: 0n })
		expect(decodeFunctionData({ abi, data: request.data })).toEqual({ functionName: 'createCompleteSet', args: [7n, 13n, 100n, trader, 99n, 2n] })
		expect(() => buildSecurityPoolMintRequest({ trader, securityPool, universeId: 2n ** 248n, questionId: 13n, mintAttoEth: 100n, recipient: trader, minimumShares: 99n, maximumPurchaseFeeAttoEth: 2n })).toThrow('Universe ID is out of range.')
	})

	test('quotes attainable shares after the holding-fee checkpoint (#1733)', async () => {
		const calls: string[] = []
		const responses: Record<string, unknown> = { factory: trader, originUniverseId: 7n, getQuestionLedger: pool, settlement: capitalLedger, capitalLedger, purchaseQuote: 20n, availableMintCapacity: 200n, isPriceValid: true }
		const client = {
			multicall: createPublicClient({
				transport: custom({
					request: async () =>
						encodeAbiParameters(
							[{ type: 'tuple[]', components: [{ type: 'bool' }, { type: 'bytes' }] }],
							[
								[
									[true, '0x'],
									[true, encodeAbiParameters([{ type: 'uint256' }], [101n])],
								],
							],
						),
				}),
			}).multicall,
			getChainId: async () => 1,
			getBlock: async () => ({ number: 45n, timestamp: 100n }),
			readContract: async (parameters: Parameters<SecurityPoolReadClient['readContract']>[0]) => {
				calls.push(parameters.functionName)
				expect(parameters.blockNumber).toBe(45n)
				return responses[parameters.functionName]
			},
		}
		expect(await loadSecurityPoolMintQuote({ client, multicallAddress: trader, securityPool, universeId: 7n, questionId: 13n, mintAttoEth: 100n })).toEqual({
			pool,
			capitalLedger,
			shares: 101n,
			purchaseFeeAttoEth: 20n,
			maximumPurchaseFeeAttoEth: 21n,
			availableCommitmentAttoEth: 200n,
			priceValid: true,
			blockNumber: 45n,
		})
		expect(calls).toHaveLength(8)
	})
})

test('quotes an unregistered origin question without reading a nonexistent pool', async () => {
	const calls: string[] = []
	const client = {
		multicall: createPublicClient({
			transport: custom({
				request: async () => {
					throw new Error('Unregistered quote must not checkpoint')
				},
			}),
		}).multicall,
		getChainId: async () => 1,
		getBlock: async () => ({ number: 45n, timestamp: 100n }),
		readContract: async (parameters: Parameters<SecurityPoolReadClient['readContract']>[0]) => {
			calls.push(parameters.functionName)
			const responses: Record<string, unknown> = { factory: trader, originUniverseId: 7n, settlement: capitalLedger, capitalLedger, purchaseQuote: 20n, availableMintCapacity: 200n, isPriceValid: true }
			// Only the factory's registry lookup may ask for a ledger, and it has none for this question.
			if (parameters.functionName === 'getQuestionLedger' && parameters.address === trader) return zeroAddress
			if (!(parameters.functionName in responses)) throw new Error(`Unexpected read ${parameters.functionName}`)
			return responses[parameters.functionName]
		},
	}
	const quote = await loadSecurityPoolMintQuote({ client, multicallAddress: trader, securityPool, universeId: 7n, questionId: 13n, mintAttoEth: 100n })
	expect(quote).toMatchObject({ pool: zeroAddress, shares: 100n, purchaseFeeAttoEth: 20n, availableCommitmentAttoEth: 200n })
	expect(calls.filter(name => name === 'getQuestionLedger')).toHaveLength(1)
	expect(calls).not.toContain('attoEthToAttoShares')
	await expect(loadSecurityPoolMintQuote({ client, multicallAddress: trader, securityPool, universeId: 8n, questionId: 13n, mintAttoEth: 100n })).rejects.toThrow('origin universe')
})
