import { expect, spyOn, test } from 'bun:test'
import { decodeFunctionResult, encodeAbiParameters, getAddress, keccak256, stringToHex, toHex, type Address, type Log } from '../../src/ethereum.ts'
import { indexBlock } from '../../src/indexer/ingestion-operations.ts'
import { discoveredReceiptReplay } from '../support/replay-receipt-block.ts'

test('a security pool deployment indexes the origin BookCreated its setup transaction emitted before the factory event', async () => {
	const { database, indexer, hash, tx, header, position } = discoveredReceiptReplay()
	const address = (value: bigint) => getAddress(toHex(value, { size: 20 }))
	const [pool, settlement, book, sender, factory, services, controller, reporters, capital, index, streams] = [1n, 2n, 3n, 4n, 5n, 6n, 7n, 8n, 9n, 10n, 11n].map(address)
	if (pool === undefined || settlement === undefined || book === undefined || sender === undefined || factory === undefined || capital === undefined) throw new Error('Fixture addresses missing')
	const topic = (signature: string) => keccak256(stringToHex(signature))
	const word = (value: string) => encodeAbiParameters([{ type: 'address' }], [getAddress(value)])
	const deployed: Log = { ...position, address: factory, logIndex: 1n, topics: [topic('SecurityPoolDeployed(address,address)'), word(pool), word(sender)], data: '0x' }
	const created: Log = {
		...position,
		address: book,
		logIndex: 0n,
		topics: [topic('BookCreated(uint64,uint64,uint256,uint256)'), toHex(1n, { size: 32 }), toHex(0n, { size: 32 })],
		data: encodeAbiParameters([{ type: 'uint256' }, { type: 'uint256' }], [0n, 0n]),
	}
	// Every module back-reference names the pool, except the book (its settlement) and the capital custody (its ledger).
	const values: Readonly<Record<string, Address | bigint | undefined>> = { factory, services, forkController: controller, settlement, reporters, ledger: book, originUniverseId: 0n, universeId: 0n, commitmentIndex: index, feeStreams: streams }
	const read = (target: Address, functionName: string): Address | bigint | undefined => {
		if (functionName === 'securityPool') return target === book ? settlement : pool
		if (functionName === 'capitalLedger') return capital
		return values[functionName]
	}
	const mocks = [
		spyOn(indexer.providers.client, 'getTransaction').mockResolvedValue({ hash: tx, blockHash: hash, blockNumber: 10n, transactionIndex: 0n, from: sender, to: factory, gas: 1_000_000n, nonce: 0n, value: 0n, input: '0x' }),
		spyOn(indexer.providers.client, 'getTransactionReceipt').mockResolvedValue({ transactionHash: tx, blockHash: hash, blockNumber: 10n, transactionIndex: 0n, from: sender, to: factory, gasUsed: 1_000_000n, cumulativeGasUsed: 1_000_000n, status: 'success', logs: [created, deployed] }),
		spyOn(indexer.providers.client, 'readContract').mockImplementation(async request => {
			const value = read(getAddress(request.address), request.functionName)
			if (value === undefined) throw new Error(`Unexpected setup read ${request.functionName}`)
			const data = typeof value === 'bigint' ? encodeAbiParameters([{ type: 'uint256' }], [value]) : encodeAbiParameters([{ type: 'address' }], [value])
			return decodeFunctionResult({ abi: request.abi, functionName: request.functionName, data })
		}),
	]
	try {
		const result = await indexBlock(
			indexer,
			10n,
			10n,
			new Map([[factory.toLowerCase(), { address: factory, kind: 'securityPoolFactory', label: 'Security Pool Factory', provenance: 'manifest' }]]),
			new Map(),
			header.parentHash,
			header,
			[deployed],
			async addresses => (addresses.includes(book) ? [created] : []),
			async () => header,
		)
		expect(result.contracts.get(pool.toLowerCase())).toMatchObject({ kind: 'securityPool', discoveryBlock: 10n })
		expect(result.contracts.get(capital.toLowerCase())).toMatchObject({ kind: 'securityPoolCapitalLedger', discoveryBlock: 10n })
		expect(result.contracts.get(book.toLowerCase())).toMatchObject({ kind: 'securityPoolSettlementBook', discoveryBlock: 10n })
		expect(result.block.logs.find(log => log.address === book)?.decoded.name).toBe('BookCreated')
	} finally {
		for (const mock of mocks) mock.mockRestore()
		await database.close()
	}
})
