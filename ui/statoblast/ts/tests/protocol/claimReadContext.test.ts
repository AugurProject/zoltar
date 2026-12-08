import { expect, test } from 'bun:test'
import { getAddress, keccak256, zeroAddress, zeroHash } from '@zoltar/core-shared/evm/ethereum'
import { loadForkCarriedEscalationDeposits } from '@zoltar/ui-statoblast-shared/protocol/reportingCarriedClaims.js'
import { escalationDepositId } from '@zoltar/ui-statoblast-shared/protocol/reportingDepositSearch.js'
import { createReadContractStub } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'

const depositor = getAddress('0x0000000000000000000000000000000000000001')
const game = getAddress('0x0000000000000000000000000000000000000002')
const child = getAddress('0x0000000000000000000000000000000000000003')
const hash = keccak256('0x01')
const replacement = keccak256('0x02')

// The continuation carries from one ordinary source game holding no deposits.
function emptyCarryResponse(address: string, functionName: string) {
	if (functionName === 'sourceGame') return address === child ? game : zeroAddress
	if (functionName === 'getDepositCount') return 0n
	throw new Error(`Unexpected read: ${functionName}`)
}

const load = (client: Parameters<typeof loadForkCarriedEscalationDeposits>[0]) => loadForkCarriedEscalationDeposits(client, child, 'yes', depositor)

test('claim discovery pages the source game and skips deposits the continuation already paid', async () => {
	const deposits = Array.from({ length: 32 }, (_, index) => ({ depositor, amountAttoRep: 10n, cumulativeAmountAttoRep: BigInt(index + 1) * 10n }))
	const starts: bigint[] = []
	const client = {
		getBlockNumber: async () => 1n,
		getBlock: async () => ({ number: 1n, hash }),
		readContract: createReadContractStub(async request => {
			switch (request.functionName) {
				case 'getDepositCount':
					return 32n
				case 'getDeposits': {
					const start = request.args?.[1]
					if (typeof start !== 'bigint') throw new Error('Missing deposit page start')
					expect(request.args?.[2]).toBe(30n)
					starts.push(start)
					return deposits.slice(Number(start), Number(start) + 30)
				}
				case 'isConsumed':
					expect(request.address).toBe(child)
					return request.args?.[0] !== escalationDepositId(game, 'yes', 31n)
				default:
					return emptyCarryResponse(request.address, request.functionName)
			}
		}),
	}
	await expect(load(client)).resolves.toMatchObject([{ originGame: game, depositIndex: 31n, claimIdentity: { escalationGame: child, originGame: game, depositIndex: 31n, cumulativeAmountAttoRep: 320n } }])
	expect(starts).toEqual([0n, 30n])
})

for (const mode of ['stable', 'reorg', 'continuous reorg', 'provider error', 'bad reconstruction after reorg'] as const)
	test(`claim reads bracket one memoized block snapshot (${mode})`, async () => {
		let anchors = 0
		let requests = 0
		let attempts = 0
		const keys = new Set<string>()
		const client = {
			getBlockNumber: async () => BigInt(++attempts),
			getBlock: async ({ blockNumber }: { blockNumber: bigint }) => {
				anchors++
				const changed = (mode === 'continuous reorg' && anchors % 2 === 0) || (['reorg', 'bad reconstruction after reorg'].includes(mode) && anchors === 2)
				return { number: blockNumber, hash: changed ? replacement : hash }
			},
			readContract: createReadContractStub(async parameters => {
				requests++
				expect(parameters.blockNumber).toBe(BigInt(attempts))
				const key = `${parameters.blockNumber}:${parameters.address}:${parameters.functionName}:${String(parameters.args)}`
				expect(keys.has(key)).toBe(false)
				keys.add(key)
				if (mode === 'provider error') throw new Error('RPC disconnected')
				// A lineage that loops back to the continuation is rejected; the reorg retry reads a sound one.
				if (mode === 'bad reconstruction after reorg' && attempts === 1 && parameters.address === child && parameters.functionName === 'sourceGame') return child
				return emptyCarryResponse(parameters.address, parameters.functionName)
			}),
		}
		const result = load(client)
		if (mode === 'continuous reorg' || mode === 'provider error') await expect(result).rejects.toThrow(mode === 'continuous reorg' ? 'changed repeatedly' : 'RPC disconnected')
		else await expect(result).resolves.toEqual([])
		const expectedAttempts = mode === 'stable' || mode === 'provider error' ? 1 : 2
		const expectedRequests = { stable: 3, reorg: 6, 'continuous reorg': 6, 'provider error': 1, 'bad reconstruction after reorg': 4 }[mode]
		expect(requests).toBe(expectedRequests)
		expect(attempts).toBe(expectedAttempts)
		expect(anchors).toBe(expectedAttempts * 2)
	})

for (const hash of [undefined, zeroHash, '0x01'] as const)
	test(`unverifiable anchors stop before contract reads (${hash})`, async () => {
		let reads = 0
		const client = {
			getBlockNumber: async () => 1n,
			getBlock: async () => ({ number: 1n, hash }),
			readContract: createReadContractStub(async () => {
				reads++
				return true
			}),
		}
		await expect(load(client)).rejects.toThrow('Could not confirm the block for this claim.')
		expect(reads).toBe(0)
	})

test('separate claim requests never reuse mutable cached results', async () => {
	let childReads = 0
	const client = {
		getBlockNumber: async () => 1n,
		getBlock: async () => ({ number: 1n, hash }),
		readContract: createReadContractStub(async request => {
			if (request.address === child) childReads++
			return emptyCarryResponse(request.address, request.functionName)
		}),
	}
	await load(client)
	await load(client)
	expect(childReads).toBe(2)
})
