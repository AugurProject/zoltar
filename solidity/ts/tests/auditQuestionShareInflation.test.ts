import { beforeAll, describe, expect, test } from 'bun:test'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as artifact } from '../types/contractArtifact'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../testSupport/simulator/utils/utilities'
import { createBookWithFees, createChildBookWithSourceFees } from './statoblast/settlementBookFees'

const root = 1n
const child = 2n
const hour = 3_600

describe('Statoblast: question share value inflation (#1832)', () => {
	const node = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	const target = () => ({ abi: artifact.abi, address })
	const write = async (request: Parameters<WriteClient['writeContract']>[0]) => await writeContractAndWait(client, () => client.writeContract(request))
	const mint = async (book: bigint, question: bigint, cash: bigint, timestamp = hour) => {
		const request = { ...target(), functionName: 'mintWithRecoveryRep' as const, args: [book, question, cash, 0n, timestamp] as const }
		const { result } = await client.simulateContract(request)
		await writeContractAndWait(client, () => client.writeContract(request))
		return result
	}
	const redeem = async (book: bigint, question: bigint, shares: bigint) => await write({ ...target(), functionName: 'redeem', args: [book, question, shares, hour] })
	const question = async (book: bigint, questionId: bigint) => (await client.readContract({ ...target(), functionName: 'question', args: [book, questionId] }))[0]
	const quoteMint = async (book: bigint, questionId: bigint, cash: bigint) => await client.readContract({ ...target(), functionName: 'quoteMint', args: [book, questionId, cash] })
	const redemptionValue = async (book: bigint, questionId: bigint, shares: bigint) => (await client.readContract({ ...target(), functionName: 'quoteRedemption', args: [book, questionId, shares] }))[0]
	const totals = async (book: bigint) => await client.readContract({ ...target(), functionName: 'totals', args: [book] })
	// A fee stream leaves the root's raw cash over its units non-integral. A fork child snapshots that
	// ratio as its funding target, so the child's cash per unit is off one and share prices round.
	const forkChild = async (cash: bigint) => {
		await mint(root, 1n, cash, 0)
		await write({ ...target(), functionName: 'replaceFeeStream', args: [root, 1n, 123_456_789n, hour, 0] })
		await node.getAnvilWindowEthereum().advanceTime(BigInt(hour))
		await write({ ...target(), functionName: 'checkpointFees', args: [root, hour] })
		await write({ ...target(), functionName: 'sealForFork', args: [root, hour] })
		const childCash = await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [root] })
		await createChildBookWithSourceFees(client, address, root, childCash, 0n)
	}
	// The issue's bootstrap: the first buyer keeps a single share, which holds the rounded-up units.
	const bootstrap = async (questionId: bigint) => {
		await mint(child, questionId, 1_000_000n)
		await redeem(child, questionId, 1_000_000n - 1n)
	}
	// The largest purchase that still mints exactly one share: just under two shares' value.
	const largestSingleShareCash = async (questionId: bigint) => {
		let low = 1n
		let high = 2n
		while ((await quoteMint(child, questionId, high)) < 2n) high *= 2n
		while (high - low > 1n) {
			const middle = (low + high) / 2n
			if ((await quoteMint(child, questionId, middle)) < 2n) low = middle
			else high = middle
		}
		return low
	}
	// Buy just under two shares for one share, then redeem one: the issue's ratchet.
	const pump = async (questionId: bigint, cycles: number) => {
		for (let cycle = 0; cycle < cycles; cycle++) {
			const cash = await largestSingleShareCash(questionId)
			expect(await mint(child, questionId, cash)).toBe(1n)
			await redeem(child, questionId, 1n)
		}
	}

	beforeAll(async () => {
		await setupTestAccounts(node.getAnvilWindowEthereum())
		client = createWriteClient(node.getAnvilWindowEthereum(), TEST_ADDRESSES[0])
		const receipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}`, args: [client.account.address, 1n, 1n] }) }) })
		if (receipt.contractAddress === undefined) throw new Error('Settlement book missing')
		address = receipt.contractAddress
		await createBookWithFees(client, address, 0)
		await node.setBaselineSnapshot()
	})

	test('the sole holder of a fresh question cannot ratchet one share above its funded value', async () => {
		await forkChild(1_000_000_000n)
		await bootstrap(2n)
		const start = await redemptionValue(child, 2n, 1n)
		await pump(2n, 30)
		// Unfixed, each cycle raised the share's value about 1.5x.
		expect(await redemptionValue(child, 2n, 1n)).toBeLessThanOrEqual(start + 1n)
		// Small purchases still mint, and a large one gets shares in proportion to its cash.
		expect(await quoteMint(child, 2n, 3n)).toBeGreaterThan(0n)
		expect(await quoteMint(child, 2n, 10n ** 18n)).toBeGreaterThan(10n ** 18n / 2n)
	})

	test('fee principal keeps tracking cash in a question the attacker tried to pump', async () => {
		await forkChild(1_000_000_000n)
		await bootstrap(2n)
		await pump(2n, 30)
		const deposit = 10n ** 18n
		await mint(child, 2n, deposit)
		// Unfixed, the pumped question carried a tiny principal for a full ether of open interest.
		expect((await question(child, 2n)).feePrincipalAttoEth).toBeGreaterThanOrEqual((deposit * 99n) / 100n)
	})

	test('the paid-for fraction of an attoshare that is not minted goes to fee escrow, not the incumbent holder', async () => {
		await forkChild(1_000_000_000n)
		await bootstrap(2n)
		const valueBefore = await redemptionValue(child, 2n, 1n)
		const [, , feesBefore] = await totals(child)
		const cash = await largestSingleShareCash(2n)
		expect(cash).toBeGreaterThan(valueBefore)
		expect(await mint(child, 2n, cash)).toBe(1n)
		// Both shares together are still worth two of the shares that existed before the purchase.
		expect(await redemptionValue(child, 2n, 2n)).toBeLessThanOrEqual(2n * valueBefore + 1n)
		const [, , feesAfter] = await totals(child)
		expect(feesAfter - feesBefore).toBeGreaterThan(0n)
		expect(feesAfter - feesBefore).toBeLessThanOrEqual(valueBefore + 1n)
	})

	test('a single-question book carries the excess to fees without underflowing its cash', async () => {
		await forkChild(1_000_000_000n)
		// Leave the child with only this question's single share.
		await redeem(child, 1n, (await question(child, 1n)).outcomeSupplyAttoShares)
		await mint(child, 2n, 3n)
		await redeem(child, 2n, 2n)
		const start = await redemptionValue(child, 2n, 1n)
		await pump(2n, 5)
		const [cash] = await totals(child)
		expect(await redemptionValue(child, 2n, 1n)).toBeLessThanOrEqual(start + 1n)
		expect(await redemptionValue(child, 2n, 1n)).toBeLessThanOrEqual(cash)
	})
})
