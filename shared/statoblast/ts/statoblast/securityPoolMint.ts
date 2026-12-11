import { encodeFunctionData, parseAbi, zeroAddress, type PublicClient, type Address } from '@zoltar/core-shared/evm/ethereum'
import type { SecurityPoolReadClient } from './securityPoolRead.js'
import { decodeAddress, decodeUint } from './securityPoolDecoding.js'

const abi = parseAbi([
	'function createCompleteSet(uint248 universeId,uint256 questionId,uint256 mintAttoEth,address recipient,uint256 minimumShares,uint256 maximumFee)',
	'function addQuestion(uint256 questionId) returns (address)',
	'function factory() view returns (address)',
	'function originUniverseId() view returns (uint248)',
	'function getQuestionLedger(uint256 questionId,uint248 universeId) view returns (address)',
	'function attoEthToAttoShares(uint256 amountAttoEth) view returns (uint256)',
	'function settlement() view returns (address)',
	'function refreshSecurityPoolFees()',
	'function purchaseQuote(uint248 universeId,uint256 questionId,uint256 mintAttoEth) view returns (uint256 fee)',
	'function capitalLedger(uint248 universeId) view returns (address)',
	'function isPriceValid() view returns (bool)',
	'function availableMintCapacity(uint248 universeId) view returns (uint256)',
])
const factoryAbi = parseAbi(['function getQuestionLedger(address securityPool,uint256 questionId,uint248 universeId) view returns (address)'])

/** Complete sets remain question-specific and are funded by collateral alone. */
export function buildSecurityPoolMintRequest(parameters: { trader: Address; securityPool: Address; universeId: bigint; questionId: bigint; recipient: Address; minimumShares: bigint; mintAttoEth: bigint; maximumPurchaseFeeAttoEth: bigint }) {
	const universeId = decodeUint(parameters.universeId, 'Universe ID', 248)
	const questionId = decodeUint(parameters.questionId, 'Question ID')
	const cash = decodeUint(parameters.mintAttoEth, 'Mint collateral')
	if (cash === 0n) throw new Error('Enter a positive collateral amount.')
	const fee = decodeUint(parameters.maximumPurchaseFeeAttoEth, 'Maximum purchase fee')
	const args = [universeId, questionId, cash, decodeAddress(parameters.recipient, 'Recipient'), decodeUint(parameters.minimumShares, 'Minimum shares'), fee] as const
	decodeUint(cash + fee, 'Total collateral')
	return {
		account: decodeAddress(parameters.trader, 'Trader'),
		to: decodeAddress(parameters.securityPool, 'Security pool'),
		value: 0n,
		data: encodeFunctionData({ abi, functionName: 'createCompleteSet', args }),
	}
}

/** @public Register a question without purchasing shares; the pool's admission policy still decides eligibility. */
export function buildSecurityPoolAddQuestionRequest(parameters: { caller: Address; securityPool: Address; questionId: bigint }) {
	return { account: decodeAddress(parameters.caller, 'Caller'), to: decodeAddress(parameters.securityPool, 'Security pool'), value: 0n, data: encodeFunctionData({ abi, functionName: 'addQuestion', args: [decodeUint(parameters.questionId, 'Question ID')] }) }
}

export type SecurityPoolMintQuote = {
	/** Zero until an origin-universe first purchase registers the question. */
	pool: Address
	capitalLedger: Address
	shares: bigint
	purchaseFeeAttoEth: bigint
	maximumPurchaseFeeAttoEth: bigint
	availableCommitmentAttoEth: bigint
	priceValid: boolean
	blockNumber: bigint
}

/** Quotes units and fees at one block. The atomic purchase still checks available mint capacity, excluding queued retirement reductions. */
export async function loadSecurityPoolMintQuote(parameters: { client: SecurityPoolReadClient & Pick<PublicClient, 'multicall'>; multicallAddress: Address; securityPool: Address; universeId: bigint; questionId: bigint; mintAttoEth: bigint; blockNumber?: bigint }): Promise<SecurityPoolMintQuote> {
	const securityPool = decodeAddress(parameters.securityPool, 'Security pool')
	const universeId = decodeUint(parameters.universeId, 'Universe ID', 248)
	const questionId = decodeUint(parameters.questionId, 'Question ID')
	const cash = decodeUint(parameters.mintAttoEth, 'Mint collateral')
	if (cash === 0n) throw new Error('Enter a positive collateral amount.')
	const blockNumber = parameters.blockNumber ?? (await parameters.client.getBlock()).number
	if (blockNumber === undefined) throw new Error('A confirmed block is required for a purchase quote.')
	const read = (target: Address, functionName: string, args: readonly (Address | bigint)[] = []) => parameters.client.readContract({ address: target, abi, functionName, args, blockNumber })
	const [factoryValue, originValue, servicesValue] = await Promise.all([read(securityPool, 'factory'), read(securityPool, 'originUniverseId'), read(securityPool, 'settlement')])
	const services = decodeAddress(servicesValue, 'Pool operations contract')
	const originUniverseId = decodeUint(originValue, 'Origin universe', 248)
	// A question is registered once the factory's registry holds its origin-universe ledger.
	const originLedgerValue = await parameters.client.readContract({ address: decodeAddress(factoryValue, 'Security pool deployment contract'), abi: factoryAbi, functionName: 'getQuestionLedger', args: [securityPool, questionId, originUniverseId], blockNumber })
	const originLedger = decodeAddress(originLedgerValue, 'Question pool', true)
	const registered = originLedger !== zeroAddress
	if (!registered && originUniverseId !== universeId) throw new Error('New questions can only be purchased in the origin universe.')
	const [poolValue, capitalValue, feeQuote] = await Promise.all([registered && universeId !== originUniverseId ? read(securityPool, 'getQuestionLedger', [questionId, universeId]) : originLedger, read(securityPool, 'capitalLedger', [universeId]), read(services, 'purchaseQuote', [universeId, questionId, cash])])
	const fee = decodeUint(feeQuote, 'Purchase fee')
	const pool = decodeAddress(poolValue, 'Question pool', !registered)
	const capitalLedger = decodeAddress(capitalValue, 'Capital contract')
	const [shares, valid, capacity] = await Promise.all([
		registered
			? parameters.client
					.multicall({
						allowFailure: false,
						blockNumber,
						multicallAddress: parameters.multicallAddress,
						contracts: [
							{ address: pool, abi, functionName: 'refreshSecurityPoolFees' },
							{ address: pool, abi, functionName: 'attoEthToAttoShares', args: [cash] },
						],
					})
					.then(results => results[1])
			: cash,
		read(capitalLedger, 'isPriceValid'),
		read(services, 'availableMintCapacity', [universeId]),
	])
	if (typeof valid !== 'boolean') throw new Error('Invalid capital price validity.')
	const available = decodeUint(capacity, 'Available commitment')
	return {
		pool,
		capitalLedger,
		shares: decodeUint(shares, 'Quoted shares'),
		purchaseFeeAttoEth: fee,
		maximumPurchaseFeeAttoEth: decodeUint((fee * 10_100n + 9_999n) / 10_000n, 'Maximum purchase fee'),
		availableCommitmentAttoEth: available,
		priceValid: valid,
		blockNumber,
	}
}
