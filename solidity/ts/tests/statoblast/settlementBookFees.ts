import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as artifact } from '../../types/contractArtifact'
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
