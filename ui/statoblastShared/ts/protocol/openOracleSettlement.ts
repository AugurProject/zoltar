import { decodeEventLog, zeroAddress, type Address, type TransactionReceipt } from '@zoltar/core-shared/evm/ethereum'
import { hasOpenOracleFlag, OPEN_ORACLE_FLAG_TIME_TYPE, type OpenOracleStatePreimage } from '@zoltar/open-oracle-shared/openOracle/openOracle'
import { sameAddress } from '@zoltar/ui-core-shared/lib/address.js'
import { isIgnorableLogDecodeError } from '@zoltar/ui-core-shared/lib/errors.js'
import type { ReadClient } from '@zoltar/ui-core-shared/types/contracts.js'
import { readOptionalMulticall } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import { statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed, statoblast_factories_SecurityPoolFactory_SecurityPoolFactory } from '../contractArtifact.js'
import type { OpenOraclePriceSettlement } from '../types/contracts.js'
import { getInfraContractAddresses } from './deploymentHelpers.js'

const sharedFeedLinkAbi = [
	{ type: 'function', name: 'securityPoolFactory', stateMutability: 'view', inputs: [], outputs: [{ type: 'address' }] },
	{ type: 'function', name: 'securityPool', stateMutability: 'view', inputs: [], outputs: [{ type: 'address' }] },
	{ type: 'function', name: 'universeId', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint248' }] },
	{ type: 'function', name: 'priceValidityWindowSeconds', stateMutability: 'view', inputs: [], outputs: [{ type: 'uint256' }] },
	{ type: 'function', name: 'reportCallback', stateMutability: 'view', inputs: [], outputs: [{ type: 'address' }] },
] as const
const reportCreatorAbi = [
	{
		type: 'function',
		name: 'storedHelper',
		stateMutability: 'view',
		inputs: [{ type: 'uint256' }],
		outputs: [
			{ name: 'creator', type: 'address' },
			{ name: 'blockTimestamp', type: 'uint48' },
			{ name: 'blockNumber', type: 'uint48' },
		],
	},
] as const

/**
 * A shared feed opens its reports itself, so it is the report's OpenOracle creator. Its settlement
 * callback is the stateless relay its implementation shares, which forwards to that creator.
 */
async function readReportCreator(client: Pick<ReadClient, 'multicall'>, openOracleAddress: Address, reportId: bigint) {
	const helper = (await readOptionalMulticall(client, [{ address: openOracleAddress, abi: reportCreatorAbi, functionName: 'storedHelper', args: [reportId] }])).at(0)
	return helper?.status === 'success' && helper.result[0] !== zeroAddress ? helper.result[0] : undefined
}

// Generic OpenOracle reports have no pool freshness rule. Verify both sides of the callback/pool association.
export async function loadCoordinatorPriceValidUntilTimestamp(client: Pick<ReadClient, 'multicall'>, openOracleAddress: Address, game: OpenOracleStatePreimage['game'], _chainId?: number, reportId?: bigint) {
	if (game.callbackContract === zeroAddress || !hasOpenOracleFlag(game, OPEN_ORACLE_FLAG_TIME_TYPE) || game.reportTimestamp === 0n) return undefined
	const abi = statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed.abi
	if (reportId === undefined) return undefined
	const feed = await readReportCreator(client, openOracleAddress, reportId)
	if (feed === undefined) return undefined
	const [candidate, callback, factory, securityPool, universe, weth, rep, oracle] = await readOptionalMulticall(client, [
		{ address: feed, abi, functionName: 'reportCandidates', args: [reportId] },
		{ address: feed, abi: sharedFeedLinkAbi, functionName: 'reportCallback' },
		{ address: feed, abi: sharedFeedLinkAbi, functionName: 'securityPoolFactory' },
		{ address: feed, abi: sharedFeedLinkAbi, functionName: 'securityPool' },
		{ address: feed, abi: sharedFeedLinkAbi, functionName: 'universeId' },
		{ address: feed, abi, functionName: 'collateralToken' },
		{ address: feed, abi, functionName: 'reputationToken' },
		{ address: feed, abi, functionName: 'openOracle' },
	])
	if (
		candidate.status !== 'success' ||
		candidate.result[0] === zeroAddress ||
		callback.status !== 'success' ||
		!sameAddress(callback.result, game.callbackContract) ||
		oracle.status !== 'success' ||
		!sameAddress(oracle.result, openOracleAddress) ||
		factory.status !== 'success' ||
		!sameAddress(factory.result, getInfraContractAddresses().securityPoolFactory) ||
		securityPool.status !== 'success' ||
		securityPool.result === zeroAddress ||
		universe.status !== 'success' ||
		weth.status !== 'success' ||
		!sameAddress(weth.result, game.token1) ||
		rep.status !== 'success' ||
		!sameAddress(rep.result, game.token2)
	)
		return undefined
	const [registeredFeed, validity] = await readOptionalMulticall(client, [
		{ address: factory.result, abi: statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.abi, functionName: 'sharedPriceFeeds', args: [securityPool.result, universe.result] },
		{ address: feed, abi: sharedFeedLinkAbi, functionName: 'priceValidityWindowSeconds' },
	])
	if (registeredFeed.status !== 'success' || !sameAddress(registeredFeed.result, feed) || validity.status !== 'success') return undefined
	return game.reportTimestamp + game.settlementTime + validity.result
}

/**
 * Resolves the registered shared price feed that opened this report on this OpenOracle with its own settlement relay as callback.
 * That relay returns no data, so settlement needs no return-data allowance for it.
 */
export async function getAuthenticatedReportFeed(client: Pick<ReadClient, 'multicall'>, openOracleAddress: Address, callbackContract: Address, reportId: bigint) {
	if (callbackContract === zeroAddress) return undefined
	const feed = await readReportCreator(client, openOracleAddress, reportId)
	if (feed === undefined) return undefined
	const feedAbi = statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed.abi
	const [candidate, callback, factory, securityPool, universe, feedOracle] = await readOptionalMulticall(client, [
		{ address: feed, abi: feedAbi, functionName: 'reportCandidates', args: [reportId] },
		{ address: feed, abi: sharedFeedLinkAbi, functionName: 'reportCallback' },
		{ address: feed, abi: feedAbi, functionName: 'securityPoolFactory' },
		{ address: feed, abi: feedAbi, functionName: 'securityPool' },
		{ address: feed, abi: feedAbi, functionName: 'universeId' },
		{ address: feed, abi: feedAbi, functionName: 'openOracle' },
	])
	if (
		candidate?.status !== 'success' ||
		candidate.result[0] === zeroAddress ||
		callback?.status !== 'success' ||
		!sameAddress(callback.result, callbackContract) ||
		factory?.status !== 'success' ||
		!sameAddress(factory.result, getInfraContractAddresses().securityPoolFactory) ||
		securityPool?.status !== 'success' ||
		securityPool.result === zeroAddress ||
		universe?.status !== 'success' ||
		feedOracle?.status !== 'success' ||
		!sameAddress(feedOracle.result, openOracleAddress)
	)
		return undefined
	const registeredFeed = (await readOptionalMulticall(client, [{ address: factory.result, abi: statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.abi, functionName: 'sharedPriceFeeds', args: [securityPool.result, universe.result] }])).at(0)
	return registeredFeed?.status === 'success' && sameAddress(registeredFeed.result, feed) ? feed : undefined
}

export async function isFeedAuthenticatedReport(client: Pick<ReadClient, 'multicall'>, openOracleAddress: Address, callbackContract: Address, reportId: bigint) {
	return (await getAuthenticatedReportFeed(client, openOracleAddress, callbackContract, reportId)) !== undefined
}

export function getOpenOraclePriceSettlement(receipt: Partial<Pick<TransactionReceipt, 'logs'>>, priceSource: Address, reportId: bigint): OpenOraclePriceSettlement | undefined {
	let canonicalPriceReported = false
	for (const log of receipt.logs ?? []) {
		if (!sameAddress(log.address, priceSource)) continue
		try {
			const decoded = decodeEventLog({ abi: statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed.abi, data: log.data, topics: log.topics })
			if (decoded.eventName === 'PriceReportRejected' && decoded.args.reportId === reportId) return { status: 'rejected', reason: decoded.args.reason }
			if (decoded.eventName === 'PriceReportDeferred' && decoded.args.reportId === reportId) return { status: 'deferred', maxSettlementBaseFee: decoded.args.maxSettlementBaseFee }
			if (decoded.eventName === 'PriceCandidateAccepted' && decoded.args.reportId === reportId) {
				const { candidatePrice, canonicalPrice, observationTimestamp, canonicalUpdated } = decoded.args
				return { status: 'accepted', candidate: { candidatePrice, canonicalPrice, observationTimestamp, canonicalUpdated } }
			}
			if (decoded.eventName === 'PriceReported' && decoded.args.reportId === reportId) canonicalPriceReported = true
		} catch (error) {
			if (!isIgnorableLogDecodeError(error)) throw error
		}
	}
	return canonicalPriceReported ? { status: 'accepted' } : undefined
}
