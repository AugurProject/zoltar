import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as artifact } from '../types/contractArtifact'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { createBookWithFees } from './statoblast/settlementBookFees'

// #1832 and #1834: the sole holder of a question can exit to one attoshare and then mint one share
// at a time, because minting rounds shares down. Each round adds up to one share's value to the
// remaining share. A root book's cash index stays at exactly one (#1827), so a share stays worth at
// most one raw unit there, but a fork child's index starts slightly above one, so a child question's
// share value can be pumped. Two fixes are covered here:
// - Fee principal: a purchase adds at least its own claim weight, so a pumped question still charges
//   new money its full holding fee and resolution premium.
// - Supply floor: while a question can mint, its supply is zero or at least the minimum live supply,
//   which bounds both the share-value pump and the child recovery REP ratchet.

const START = 1_000
const T = START + 3_600
const ATTO_ETH_PER_ETH = 10n ** 18n
const MINIMUM_LIVE_SUPPLY = 1_000_000n
const ROOT = 1n
const CHILD = 2n
const recoveryAttoRep = 10n ** 18n

describe('Statoblast: settlement share pump (#1832, #1834)', () => {
	const node = useIsolatedAnvilNode()
	let client: WriteClient
	// Deployed without a meaningful supply floor, to show the pump and the fee-principal fix alone.
	let unflooredAddress: Address
	// Deployed with the production supply floor.
	let flooredAddress: Address

	const deploy = async (minimumLiveSupply: bigint) => {
		const receipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}`, args: [client.account.address, 1_000n, 86_400n, minimumLiveSupply] }) }) })
		if (receipt.contractAddress === undefined) throw new Error('Settlement book missing')
		return receipt.contractAddress
	}

	const bookAt = (address: Address) => {
		const target = { abi: artifact.abi, address }
		const write = async (request: Parameters<WriteClient['writeContract']>[0]) => await writeContractAndWait(client, () => client.writeContract(request))
		const mint = async (book: bigint, question: bigint, cash: bigint, timestamp = T) => {
			const request = { ...target, functionName: 'mintWithRecoveryRep' as const, args: [book, question, cash, timestamp] as const }
			const { result } = await client.simulateContract(request)
			await write(request)
			return result[0]
		}
		const redeem = async (book: bigint, question: bigint, shares: bigint) => {
			const request = { ...target, functionName: 'redeem' as const, args: [book, question, shares, T] as const }
			await client.simulateContract(request)
			await write(request)
		}
		const scaled = async (book: bigint, question: bigint) => (await client.readContract({ ...target, functionName: 'scaledQuestion', args: [book, question] }))[0]
		const quoteMint = async (book: bigint, question: bigint, cash: bigint) => await client.readContract({ ...target, functionName: 'quoteMint', args: [book, question, cash] })
		const quotePrincipal = async (book: bigint, question: bigint, cash: bigint) => await client.readContract({ ...target, functionName: 'quoteMintPrincipal', args: [book, question, cash] })
		const quoteRep = async (book: bigint, question: bigint, cash: bigint) => await client.readContract({ ...target, functionName: 'quoteMintRecoveryRep', args: [book, question, cash] })
		const shareValue = async (book: bigint, question: bigint, shares: bigint) => (await client.readContract({ ...target, functionName: 'quoteRedemption', args: [book, question, shares] }))[0]
		// The most cash that still mints exactly one share, which leaves the most value with the incumbents.
		const largestOneShare = async (book: bigint, question: bigint) => {
			const sharesFor = async (cash: bigint) => await quoteMint(book, question, cash).catch(() => 0n)
			let low = 1n
			let high = 4n * ((await shareValue(book, question, 1n)) + 2n)
			while (low < high) {
				const middle = (low + high + 1n) / 2n
				const shares = await sharesFor(middle)
				if (shares <= 1n) low = middle
				else high = middle - 1n
			}
			return (await sharesFor(low)) === 1n ? low : undefined
		}
		// The least cash that mints one share, which keeps the share value and only moves recovery REP.
		const smallestOneShare = async (book: bigint, question: bigint) => {
			let low = 1n
			let high = 4n * ((await shareValue(book, question, 1n)) + 2n)
			while (low < high) {
				const middle = (low + high) / 2n
				if ((await quoteMint(book, question, middle).catch(() => 0n)) >= 1n) high = middle
				else low = middle + 1n
			}
			return (await quoteMint(book, question, low).catch(() => 0n)) === 1n ? low : undefined
		}
		// Mint one share, then redeem one share; returns the completed rounds.
		const cycle = async (book: bigint, question: bigint, rounds: number, oneShare: (book: bigint, question: bigint) => Promise<bigint | undefined>) => {
			let completed = 0
			for (let round = 0; round < rounds; round++) {
				const cash = await oneShare(book, question)
				if (cash === undefined) continue
				await mint(book, question, cash)
				await redeem(book, question, 1n)
				completed++
			}
			return completed
		}
		// A root book whose fee carry makes the sealed-source index differ from one, then a funded child.
		const forkWithCarry = async (dustQuestion: bigint | undefined) => {
			await createBookWithFees(client, address, START)
			await mint(ROOT, 2n, ATTO_ETH_PER_ETH, START)
			const feeTime = await client.readContract({ ...target, functionName: 'feeTimestamp', args: [ROOT] })
			await write({ ...target, functionName: 'replaceFeeStream', args: [ROOT, 2n, 3_170_979_198n, Number(feeTime) + 30 * 86_400, START] })
			await write({ ...target, functionName: 'checkpointFees', args: [ROOT, T] })
			await redeem(ROOT, 2n, 333_333_333_333_333_333n)
			await write({ ...target, functionName: 'replaceFeeStream', args: [ROOT, 2n, 0n, 0, T] })
			if (dustQuestion !== undefined) await mint(ROOT, dustQuestion, MINIMUM_LIVE_SUPPLY)
			await write({ ...target, functionName: 'sealForFork', args: [ROOT, T] })
			const required = await client.readContract({ ...target, functionName: 'requiredForkCash', args: [ROOT] })
			await write({ ...target, functionName: 'createChildBook', args: [ROOT, required, recoveryAttoRep] })
		}
		// Pumping pays the most cash per share, so each round adds value to the remaining shares.
		const pump = async (book: bigint, question: bigint, rounds: number) => await cycle(book, question, rounds, largestOneShare)
		// Ratcheting pays the least, so each round only rounds the recovery REP per share up.
		const ratchet = async (book: bigint, question: bigint, rounds: number) => await cycle(book, question, rounds, smallestOneShare)
		return { target, write, mint, redeem, scaled, quoteMint, quotePrincipal, quoteRep, shareValue, pump, ratchet, forkWithCarry }
	}

	beforeAll(async () => {
		await setupTestAccounts(node.getAnvilWindowEthereum())
		client = createWriteClient(node.getAnvilWindowEthereum(), TEST_ADDRESSES[0])
		await node.getAnvilWindowEthereum().advanceTime(BigInt(T))
		unflooredAddress = await deploy(1n)
		flooredAddress = await deploy(MINIMUM_LIVE_SUPPLY)
		await node.setBaselineSnapshot()
	})

	test('a root book cannot be pumped even without the supply floor', async () => {
		const book = bookAt(unflooredAddress)
		await createBookWithFees(client, unflooredAddress, START)
		const shares = await book.mint(ROOT, 7n, MINIMUM_LIVE_SUPPLY)
		await book.redeem(ROOT, 7n, shares - 1n)
		expect(await book.pump(ROOT, 7n, 25)).toBe(25)
		// The root index is exactly one, so the last share is still worth one raw unit and entry stays one to one.
		expect(await book.shareValue(ROOT, 7n, 1n)).toBeLessThanOrEqual(1n)
		expect(await book.quoteMint(ROOT, 7n, 10n ** 15n)).toBe(10n ** 15n)
	})

	test('a purchase into a pumped child question pays its full fee principal', async () => {
		const book = bookAt(unflooredAddress)
		await book.forkWithCarry(undefined)
		const pumped = 7n
		const ordinary = 8n
		const shares = await book.mint(CHILD, pumped, MINIMUM_LIVE_SUPPLY)
		await book.redeem(CHILD, pumped, shares - 1n)
		await book.pump(CHILD, pumped, 25)
		// Without the supply floor the child question's last share is worth far more than one raw unit.
		expect(await book.shareValue(CHILD, pumped, 1n)).toBeGreaterThan(1_000n)
		await book.mint(CHILD, ordinary, ATTO_ETH_PER_ETH)

		const before = await book.scaled(CHILD, pumped)
		const quoted = await book.quotePrincipal(CHILD, pumped, ATTO_ETH_PER_ETH)
		// Proportional principal for the pumped question would be about 1 ETH divided by the share value.
		expect(quoted).toBeGreaterThanOrEqual(ATTO_ETH_PER_ETH - 1n)
		expect(quoted).toBeLessThanOrEqual(ATTO_ETH_PER_ETH)
		// New money in a pumped question pays the same fee basis as in an ordinary one.
		const ordinaryQuote = await book.quotePrincipal(CHILD, ordinary, ATTO_ETH_PER_ETH)
		expect(quoted - ordinaryQuote).toBeLessThanOrEqual(1n)
		expect(ordinaryQuote - quoted).toBeLessThanOrEqual(1n)

		await book.mint(CHILD, pumped, ATTO_ETH_PER_ETH)
		const after = await book.scaled(CHILD, pumped)
		// The minted principal is at least the minted claim weight, so principal never falls below units.
		expect(after.feePrincipalAttoEth - before.feePrincipalAttoEth).toBe(after.units - before.units)
		expect(after.feePrincipalAttoEth).toBeGreaterThanOrEqual(after.units)
	})

	test('the supply floor rejects sub-floor openings and partial exits while the question can mint', async () => {
		const book = bookAt(flooredAddress)
		await createBookWithFees(client, flooredAddress, START)
		await expect(book.quoteMint(ROOT, 7n, MINIMUM_LIVE_SUPPLY - 1n)).rejects.toThrow('Outcome supply below minimum')
		await expect(book.quotePrincipal(ROOT, 7n, MINIMUM_LIVE_SUPPLY - 1n)).rejects.toThrow('Outcome supply below minimum')
		await expect(book.mint(ROOT, 7n, MINIMUM_LIVE_SUPPLY - 1n)).rejects.toThrow('Outcome supply below minimum')
		const shares = await book.mint(ROOT, 7n, 2n * MINIMUM_LIVE_SUPPLY)
		await expect(book.redeem(ROOT, 7n, shares - 1n)).rejects.toThrow('Outcome supply below minimum')
		await expect(book.redeem(ROOT, 7n, shares - MINIMUM_LIVE_SUPPLY + 1n)).rejects.toThrow('Outcome supply below minimum')
		await book.redeem(ROOT, 7n, shares - MINIMUM_LIVE_SUPPLY)
		// Small purchases into a question already at the floor stay open.
		expect(await book.mint(ROOT, 7n, 3n)).toBe(3n)
		await book.redeem(ROOT, 7n, 3n)
		// A full exit is always allowed.
		await book.redeem(ROOT, 7n, MINIMUM_LIVE_SUPPLY)
		expect((await book.scaled(ROOT, 7n)).outcomeSupplyAttoShares).toBe(0n)
	})

	test('redemptions after finality is scheduled may leave less than the floor', async () => {
		const book = bookAt(flooredAddress)
		await createBookWithFees(client, flooredAddress, START)
		const shares = await book.mint(ROOT, 7n, 2n * MINIMUM_LIVE_SUPPLY)
		await book.write({ ...book.target, functionName: 'scheduleFinality', args: [ROOT, 7n, T + 86_400, T] })
		await expect(book.quoteMint(ROOT, 7n, ATTO_ETH_PER_ETH)).rejects.toThrow('Settlement mint closed')
		await book.redeem(ROOT, 7n, shares - 2n)
		expect((await book.scaled(ROOT, 7n)).outcomeSupplyAttoShares).toBe(2n)
		// Cancelling finality reopens the question, but never to mints priced against the sub-floor remainder.
		await book.write({ ...book.target, functionName: 'scheduleFinality', args: [ROOT, 7n, 0, T] })
		await expect(book.quoteMint(ROOT, 7n, ATTO_ETH_PER_ETH)).rejects.toThrow('Outcome supply below minimum')
		await expect(book.mint(ROOT, 7n, ATTO_ETH_PER_ETH)).rejects.toThrow('Outcome supply below minimum')
		// Holders of the sub-floor remainder can still exit one at a time.
		await book.redeem(ROOT, 7n, 1n)
		await book.redeem(ROOT, 7n, 1n)
		// Once empty, the question opens again.
		expect(await book.quoteMint(ROOT, 7n, MINIMUM_LIVE_SUPPLY)).toBe(MINIMUM_LIVE_SUPPLY)
	})

	test('the supply floor bounds the child share pump', async () => {
		const dust = 6n
		const rounds = 30
		const book = bookAt(flooredAddress)
		await book.forkWithCarry(dust)
		// The sole holder cannot exit an inherited question below the floor.
		await expect(book.redeem(CHILD, dust, MINIMUM_LIVE_SUPPLY - 1n)).rejects.toThrow('Outcome supply below minimum')
		const before = await book.shareValue(CHILD, dust, MINIMUM_LIVE_SUPPLY)
		expect(await book.pump(CHILD, dust, rounds)).toBe(rounds)
		// Each round moves under two shares' value, now spread over at least the floor of shares.
		expect((await book.shareValue(CHILD, dust, MINIMUM_LIVE_SUPPLY)) - before).toBeLessThanOrEqual(2n * BigInt(rounds))
		expect(await book.shareValue(CHILD, dust, 1n)).toBeLessThanOrEqual(1n)
		// A full exit still works.
		await book.redeem(CHILD, dust, (await book.scaled(CHILD, dust)).outcomeSupplyAttoShares)
	})

	test('the supply floor bounds the child recovery REP ratchet', async () => {
		const dust = 6n
		const rounds = 30
		const floored = bookAt(flooredAddress)
		await floored.forkWithCarry(dust)
		const flooredRep = await floored.quoteRep(CHILD, dust, ATTO_ETH_PER_ETH)
		expect(await floored.ratchet(CHILD, dust, rounds)).toBe(rounds)
		expect((await floored.quoteRep(CHILD, dust, ATTO_ETH_PER_ETH)) * 10_000n).toBeLessThanOrEqual(flooredRep * 10_001n)

		// The same rounds against a single remaining share raise the REP needed per ETH several times over.
		const unfloored = bookAt(unflooredAddress)
		await unfloored.forkWithCarry(dust)
		await unfloored.redeem(CHILD, dust, MINIMUM_LIVE_SUPPLY - 1n)
		const unflooredRep = await unfloored.quoteRep(CHILD, dust, ATTO_ETH_PER_ETH)
		expect(await unfloored.ratchet(CHILD, dust, rounds)).toBe(rounds)
		expect(await unfloored.quoteRep(CHILD, dust, ATTO_ETH_PER_ETH)).toBeGreaterThan(5n * unflooredRep)
	})
})
