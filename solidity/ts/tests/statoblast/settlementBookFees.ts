import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as artifact } from '../../types/contractArtifact'
import type { AnvilWindowEthereum } from '../../testSupport/simulator/AnvilWindowEthereum'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'

// Settlement books start with fee accrual disabled. These helpers recreate the
// enabled-by-default books that the direct book tests were written against.

const setFeeAccrual = async (client: WriteClient, address: Address, bookId: bigint, enabled: boolean, securityPoolTimestamp: number) => {
	await writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'setFeeAccrualEnabled', args: [bookId, enabled, securityPoolTimestamp] }))
}

/** Creates a root book and enables its fee accrual at `securityPoolTimestamp`. */
export const createBookWithFees = async (client: WriteClient, address: Address, securityPoolTimestamp: number) => {
	await writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'createBook', args: [securityPoolTimestamp] }))
	const bookId = await client.readContract({ abi: artifact.abi, address, functionName: 'lastBookId' })
	await setFeeAccrual(client, address, bookId, true, securityPoolTimestamp)
	return bookId
}

/** Creates a child book whose fee accrual matches its source's and returns the creation transaction hash. */
export const createChildBookWithSourceFees = async (client: WriteClient, address: Address, sourceBookId: bigint, cashAttoEth: bigint, recoveryAttoRep: bigint) => {
	const source = await client.readContract({ abi: artifact.abi, address, functionName: 'books', args: [sourceBookId] })
	const hash = await writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'createChildBook', args: [sourceBookId, cashAttoEth, recoveryAttoRep] }))
	const bookId = await client.readContract({ abi: artifact.abi, address, functionName: 'lastBookId' })
	// The `books` getter returns the security pool timestamp at index 6 and `feesEnabled` at index 10.
	const sourceFeesEnabled = source[10]
	if (sourceFeesEnabled) await setFeeAccrual(client, address, bookId, true, Number(source[6]))
	return hash
}

const SEEDED_FEE_SECONDS = 3_600

/**
 * Funds `questionId` in `rootBookId` at time zero, then runs one hour of a fee stream on it, so the book's raw
 * cash over its units is non-integral. The book clock ends at one hour.
 */
export const seedRootWithFeeDust = async (client: WriteClient, address: Address, ethereum: AnvilWindowEthereum, rootBookId: bigint, questionId: bigint, cashAttoEth: bigint) => {
	const write = async (request: Parameters<WriteClient['writeContract']>[0]) => await writeContractAndWait(client, () => client.writeContract(request))
	await write({ abi: artifact.abi, address, functionName: 'mintWithRecoveryRep', args: [rootBookId, questionId, cashAttoEth, 0] })
	await write({ abi: artifact.abi, address, functionName: 'replaceFeeStream', args: [rootBookId, questionId, 123_456_789n, SEEDED_FEE_SECONDS, 0] })
	await ethereum.advanceTime(BigInt(SEEDED_FEE_SECONDS))
	await write({ abi: artifact.abi, address, functionName: 'checkpointFees', args: [rootBookId, SEEDED_FEE_SECONDS] })
}

/**
 * Seeds the root as {@link seedRootWithFeeDust} does, seals it and funds a child book. The child snapshots the
 * root's non-integral cash per unit as its funding target, so its index is off one and attoshare prices round.
 */
export const forkChildFromSeededRoot = async (client: WriteClient, address: Address, ethereum: AnvilWindowEthereum, rootBookId: bigint, cashAttoEth: bigint) => {
	await seedRootWithFeeDust(client, address, ethereum, rootBookId, 1n, cashAttoEth)
	await writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'sealForFork', args: [rootBookId, SEEDED_FEE_SECONDS] }))
	const childCash = await client.readContract({ abi: artifact.abi, address, functionName: 'requiredForkCash', args: [rootBookId] })
	await createChildBookWithSourceFees(client, address, rootBookId, childCash, 0n)
}

/** The largest purchase that still mints exactly one attoshare into a question with supply: just under two attoshares' value. */
export const largestSingleShareCash = async (client: WriteClient, address: Address, bookId: bigint, questionId: bigint) => {
	const quoteMint = async (cash: bigint) => await client.readContract({ abi: artifact.abi, address, functionName: 'quoteMint', args: [bookId, questionId, cash] })
	let low = 1n
	let high = 2n
	while ((await quoteMint(high)) < 2n) high *= 2n
	while (high - low > 1n) {
		const middle = (low + high) / 2n
		if ((await quoteMint(middle)) < 2n) low = middle
		else high = middle
	}
	return low
}
