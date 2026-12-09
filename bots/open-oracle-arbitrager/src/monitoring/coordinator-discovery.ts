import type { Configuration } from '#config/configuration'
import { canonicalSecurityPoolFactory } from '#config/network'
import { loadCoordinatorPolicies } from '#config/runtime-deployment'
import type { ReadClient } from '#core/operator-types'
import type { CoordinatorGamePolicy } from '#core/game-policy'
import { securityPoolFactoryAbi, sharedPoolPriceFeedAbi } from '@zoltar/bot-shared/contracts/abi'
import { getAddress, isAddress, rpcFailureWithContext, zeroAddress, type Address, type Hex } from '@zoltar/bot-shared/ethereum'
import { settledQuorumValue } from '@zoltar/bot-shared/monitoring/read-quorum'
import { batchRead } from '#core/batch-read'
import { endpointLabel } from '@zoltar/bot-shared/monitoring/connectivity'

type ObservedReport = { reportId: bigint; creator: Address }

type DiscoveryConfiguration = Pick<Configuration, 'collateralTokens' | 'network' | 'openOracle' | 'operatorSettings' | 'execute' | 'connectivity' | 'quorumRpcUrls' | 'rpcQuorum'>

/** Authenticate indexed reports through the canonical security pool/universe feed binding, independent of question count. */
export async function discoverCoordinatorPolicies(clients: readonly ReadClient[], config: DiscoveryConfiguration, blockNumber: bigint, blockHash: Hex, _retainedReportIds: readonly bigint[] = [], observedReports: readonly ObservedReport[] = []) {
	const approved = config.operatorSettings.approvedUniverses
	if (approved.length === 0) return []
	const factory = canonicalSecurityPoolFactory(config.network.name)
	const endpoints = [config.connectivity.readRpcUrl, ...config.quorumRpcUrls]
	return settledQuorumValue(
		'authenticated pool price feeds',
		clients.map(async (client, index) => {
			const endpoint = endpointLabel(endpoints[index] ?? '')
			try {
				const assertBlock = async () => {
					const block = await client.getBlock({ blockNumber })
					if (block.hash?.toLowerCase() !== blockHash.toLowerCase()) throw new Error('Coordinator discovery block differs from the selected canonical block')
				}
				await assertBlock()
				if (config.execute) {
					const code = await client.getCode({ address: factory, blockNumber })
					if (code === undefined || code === '0x') throw new Error('Canonical security pool factory is not deployed')
				}
				const priceFeeds = new Set<Address>()
				const sharedFeeds = new Set<string>()
				// Reports are discoverable before the first question exists. A shared feed
				// creates its own reports, so each observed creator is probed as a feed through
				// allow-failure calls; factory custody is the authority, not the creator's own claims.
				const observedIds = new Map<string, Set<bigint>>()
				const byCreator = new Map<Address, Set<bigint>>()
				for (const report of observedReports) {
					const creator = getAddress(report.creator)
					const ids = byCreator.get(creator) ?? new Set<bigint>()
					ids.add(report.reportId)
					byCreator.set(creator, ids)
				}
				const creators = [...byCreator.keys()]
				const bindings = await batchRead(
					client,
					config.network.multicall3,
					creators.flatMap(address => [
						{ address, abi: sharedPoolPriceFeedAbi, functionName: 'securityPool' },
						{ address, abi: sharedPoolPriceFeedAbi, functionName: 'universeId' },
					]),
					blockNumber,
					{ gas: 100_000n },
				)
				for (const [index, feed] of creators.entries()) {
					const securityPool = bindings[index * 2]
					const universe = bindings[index * 2 + 1]
					if (securityPool?.status !== 'success' || typeof securityPool.result !== 'string' || !isAddress(securityPool.result) || universe?.status !== 'success' || typeof universe.result !== 'bigint' || !approved.includes(universe.result)) continue
					const registered = await client.readContract({ address: factory, abi: securityPoolFactoryAbi, functionName: 'sharedPriceFeeds', args: [getAddress(securityPool.result), universe.result], blockNumber })
					const key = feed.toLowerCase()
					if (registered.toLowerCase() !== key) continue
					observedIds.set(key, new Set(byCreator.get(feed)))
					priceFeeds.add(feed)
					sharedFeeds.add(key)
				}
				const templates = await loadCoordinatorPolicies(client, { collateralTokens: config.collateralTokens, network: config.network, openOracle: config.openOracle, coordinatorAddresses: [...priceFeeds].sort() }, blockNumber)
				const policies: CoordinatorGamePolicy[] = await Promise.all(
					templates.map(async policy => {
						if (!sharedFeeds.has(policy.coordinator.toLowerCase())) return policy
						const pendingId = await client.readContract({ address: policy.coordinator, abi: sharedPoolPriceFeedAbi, functionName: 'pendingReportId', blockNumber })
						const reportCallback = getAddress(await client.readContract({ address: policy.coordinator, abi: sharedPoolPriceFeedAbi, functionName: 'reportCallback', blockNumber }))
						const reportSponsors: Record<string, Address> = {}
						// Only the creator-authenticated ids for this feed belong in its candidate reads.
						// Retained ids are matched to creators by the discovery caller, not probed on every feed.
						const ids = [...new Set([pendingId, ...(observedIds.get(policy.coordinator.toLowerCase()) ?? [])])].filter(id => id !== 0n)
						const candidates = await batchRead(
							client,
							config.network.multicall3,
							ids.map(reportId => ({ address: policy.coordinator, abi: sharedPoolPriceFeedAbi, functionName: 'reportCandidates', args: [reportId] })),
							blockNumber,
						)
						for (const [index, reportId] of ids.entries()) {
							const result = candidates[index]
							if (result?.status !== 'success' || !Array.isArray(result.result) || typeof result.result[0] !== 'string' || !isAddress(result.result[0])) throw new Error('Shared feed candidate read failed')
							const sponsor = getAddress(result.result[0])
							if (sponsor !== zeroAddress) reportSponsors[reportId.toString()] = sponsor
							else if (reportId === pendingId) throw new Error('Shared feed pending report is not a registered candidate')
						}
						return { ...policy, reportCallback, reportSponsors }
					}),
				)
				await assertBlock()
				return { endpoint, value: policies }
			} catch (error) {
				throw rpcFailureWithContext(error, endpoint, 'coordinator discovery')
			}
		}),
		config.execute ? config.rpcQuorum : 1,
	)
}
