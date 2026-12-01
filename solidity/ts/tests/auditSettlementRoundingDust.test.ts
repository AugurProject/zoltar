import { beforeAll, describe, expect, test } from 'bun:test'
import { decodeEventLog, encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as artifact } from '../types/contractArtifact'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { createBookWithFees, createChildBookWithSourceFees } from './statoblast/settlementBookFees'

const scale = 1_000_000_000n
const book = 1n
const hour = 3_600
// MINIMUM_LIVE_OUTCOME_SUPPLY: a question that can still mint keeps zero or at least this many shares.
const minimumSupply = 1_000_000n

describe('Statoblast: settlement rounding dust (#1827)', () => {
	const node = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	const target = () => ({ abi: artifact.abi, address })
	const mint = async (question: bigint, cash: bigint, timestamp = hour) => {
		const request = { ...target(), functionName: 'mintWithRecoveryRep' as const, args: [book, question, cash, timestamp] as const }
		const { result } = await client.simulateContract(request)
		await writeContractAndWait(client, () => client.writeContract(request))
		return result[0]
	}
	const redeem = async (question: bigint, shares: bigint) => {
		const request = { ...target(), functionName: 'redeem' as const, args: [book, question, shares, hour] as const }
		const { result } = await client.simulateContract(request)
		await writeContractAndWait(client, () => client.writeContract(request))
		return result[0]
	}
	const question = async (questionId: bigint) => (await client.readContract({ ...target(), functionName: 'scaledQuestion', args: [book, questionId] }))[0]
	const totals = async () => await client.readContract({ ...target(), functionName: 'totals', args: [book] })
	const units = async () => await client.readContract({ ...target(), functionName: 'scaledUnits', args: [book] })
	// One hour of a fee stream leaves each share's value non-integral, so later burns round.
	const seed = async (cash: bigint) => {
		await mint(1n, cash, 0)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [book, 1n, 123_456_789n, hour, 0] }))
		await node.getAnvilWindowEthereum().advanceTime(BigInt(hour))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'checkpointFees', args: [book, hour] }))
	}

	beforeAll(async () => {
		await setupTestAccounts(node.getAnvilWindowEthereum())
		client = createWriteClient(node.getAnvilWindowEthereum(), TEST_ADDRESSES[0])
		const receipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}`, args: [client.account.address, 1n, 1n, minimumSupply] }) }) })
		if (receipt.contractAddress === undefined) throw new Error('Settlement book missing')
		address = receipt.contractAddress
		await createBookWithFees(client, address, 0)
		await node.setBaselineSnapshot()
	})

	test('a first buyer cannot inflate a dust-only book until purchases fail', async () => {
		await seed(1_000_000_000n)
		let previous = 1n
		for (let cycle = 0n; cycle < 45n; cycle++) {
			const questionId = 100n + cycle
			const shares = await mint(questionId, minimumSupply + 3n + (cycle % 5n))
			await redeem(questionId, shares - minimumSupply)
			await redeem(previous, (await question(previous)).outcomeSupplyAttoShares)
			const remaining = await question(questionId)
			expect(remaining.outcomeSupplyAttoShares).toBe(minimumSupply)
			expect(remaining.feePrincipalAttoEth).toBeGreaterThan(0n)
			previous = questionId
		}
		// The book holds one minimum-supply question. Its cash per unit stays at the one-to-one start, within one carried raw cash unit.
		const [cash] = await totals()
		expect(cash * scale).toBeLessThanOrEqual(2n * (await units()) + scale)
		for (const [questionId, amounts] of [
			[previous, [3n, 999n, 10n ** 9n, 10n ** 18n]],
			[999n, [minimumSupply, 10n ** 9n, 10n ** 18n]],
		] as const) {
			for (const amount of amounts) {
				expect(await client.readContract({ ...target(), functionName: 'quoteMint', args: [book, questionId, amount] })).toBeGreaterThan(0n)
				expect(await client.readContract({ ...target(), functionName: 'quoteMintPrincipal', args: [book, questionId, amount] })).toBeGreaterThan(0n)
			}
		}
	})

	test('repeated finality on a dust-only book cannot compound the cash per unit', async () => {
		const write = async (request: Parameters<WriteClient['writeContract']>[0]) => await writeContractAndWait(client, () => client.writeContract(request))
		await mint(1n, minimumSupply + 2n, 0)
		await mint(2n, minimumSupply + 1n, 0)
		// A few fee units leave the first question's value non-integral, so each finality rounds.
		await write({ ...target(), functionName: 'replaceFeeStream', args: [book, 1n, 7n, 1, 0] })
		await node.getAnvilWindowEthereum().advanceTime(100n)
		let now = 10
		await write({ ...target(), functionName: 'checkpointFees', args: [book, now] })
		// Each cycle finalizes the older question, leaving one live minimum-supply question, then opens a new question.
		for (let questionId = 1n; questionId <= 30n; questionId++) {
			await write({ ...target(), functionName: 'scheduleFinality', args: [book, questionId, now, now] })
			await node.getAnvilWindowEthereum().advanceTime(10n)
			now += 5
			await write({ ...target(), functionName: 'finalizeQuestion', args: [book, questionId, now] })
			await mint(questionId + 2n, minimumSupply + 1n, now)
		}
		const [cash] = await totals()
		expect(cash * scale).toBeLessThanOrEqual(2n * (await units()) + scale)
		for (let probe = 0n; probe < 50n; probe++) {
			const amount = 10n ** 15n + probe * 7_919n
			expect(await client.readContract({ ...target(), functionName: 'quoteMint', args: [book, 999n, amount] })).toBe(amount)
		}
	})

	test('partial redemptions carry their rounding dust to fees instead of the remaining holders', async () => {
		await seed(2_000_000n)
		await mint(2n, 1_000_000n)
		const shares = (await question(2n)).outcomeSupplyAttoShares
		const [, , feesBefore] = await totals()
		const [quotedBefore] = await client.readContract({ ...target(), functionName: 'quoteRedemption', args: [book, 2n, shares] })
		let paid = 0n
		for (let burn = 0; burn < 20; burn++) paid += await redeem(1n, 7n)
		const [quotedAfter] = await client.readContract({ ...target(), functionName: 'quoteRedemption', args: [book, 2n, shares] })
		expect(quotedAfter).toBe(quotedBefore)
		const [, , feesAfter] = await totals()
		// Each 7-share burn is worth just under 7 raw units; the dropped fractions become fee escrow.
		expect(paid).toBe(20n * 6n)
		expect(feesAfter - feesBefore).toBeGreaterThan(0n)
	})

	test('every raw unit of dust moved to fee escrow is reported as accrued fees', async () => {
		await seed(2_000_000n)
		const [, , feesBefore] = await totals()
		let reported = 0n
		for (let burn = 0; burn < 20; burn++) {
			const hash = await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'redeem', args: [book, 1n, 7n, hour] }))
			const receipt = await client.getTransactionReceipt({ hash })
			for (const log of receipt.logs) {
				const event = decodeEventLog({ abi: artifact.abi, topics: log.topics, data: log.data })
				if (event.eventName !== 'AggregateFeesAccrued') continue
				expect(event.args.bookId).toBe(book)
				expect(BigInt(event.args.securityPoolTimestamp)).toBe(BigInt(hour))
				reported += event.args.cashAttoEth
			}
		}
		const [, , feesAfter] = await totals()
		expect(feesAfter - feesBefore).toBeGreaterThan(0n)
		// No time passes, so dust is the only source of new fee escrow; an indexer summing the event sees all of it.
		expect(reported).toBe(feesAfter - feesBefore)
	})

	test('a partial burn rounds the remaining fee principal up', async () => {
		await seed(1_000_000n)
		// The child snapshots the source's raw cash over its units, so carried fee dust moves its index off one.
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'sealForFork', args: [book, hour] }))
		const childCash = await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [book] })
		await createChildBookWithSourceFees(client, address, book, childCash, 0n)
		const child = 2n
		const childQuestion = async () => (await client.readContract({ ...target(), functionName: 'scaledQuestion', args: [child, 2n] }))[0]
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'mintWithRecoveryRep', args: [child, 2n, minimumSupply + 1_000n, hour] }))
		const before = await childQuestion()
		expect((before.feePrincipalAttoEth * minimumSupply) % before.outcomeSupplyAttoShares).not.toBe(0n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'redeem', args: [child, 2n, before.outcomeSupplyAttoShares - minimumSupply, hour] }))
		const after = await childQuestion()
		expect(after.feePrincipalAttoEth).toBe((before.feePrincipalAttoEth * minimumSupply + before.outcomeSupplyAttoShares - 1n) / before.outcomeSupplyAttoShares)
	})
})
