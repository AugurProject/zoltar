import { expect, test } from 'bun:test'
import { getAddress, parseAbi, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { resetActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { loadStatoblastQuestion } from '@zoltar/ui-statoblast-shared/protocol/questionLedgers.js'
import { createBootstrappedSimulationBackendWithRetry, simulationSetupTimeoutMs } from '@zoltar/ui-core-shared/tests/simulation/testUtils.js'

const abi = parseAbi(['function securityPool() view returns (address)', 'function capitalLedger(uint248 universeId) view returns (address)', 'function totals() view returns (uint256 rep,uint256 commitment,uint256 healthy)'])
for (const [scenario, count] of [
	['security-pool', 1],
	['securitypoolx2', 2],
] as const) {
	test(
		`${scenario} seeds ${count} questions sharing funded security pool capital`,
		async () => {
			const backend = await createBootstrappedSimulationBackendWithRetry(scenario, 1, 'statoblast')
			try {
				const client = backend.createReadClient()
				const seed = backend.seededSecurityPool
				if (seed === undefined) throw new Error('Missing seeded security pool')
				const pools = await Promise.all(seed.questionIds.map(async id => (await loadStatoblastQuestion(client, seed.address, id, 0n)).question))
				expect(pools).toHaveLength(count)
				const capitals = await Promise.all(
					pools.map(async pool => {
						const securityPool = await client.readContract({ address: pool.questionLedgerAddress, abi, functionName: 'securityPool' })
						if (typeof securityPool !== 'string') throw new Error('Missing security pool address')
						return await client.readContract({ address: getAddress(securityPool), abi, functionName: 'capitalLedger', args: [pool.universeId] })
					}),
				)
				expect(new Set(capitals).size).toBe(1)
				const capital = capitals[0]
				if (typeof capital !== 'string' || !capital.startsWith('0x') || capital === zeroAddress) throw new Error('Missing shared security pool capital')
				const totals = await client.readContract({ address: `0x${capital.slice(2)}`, abi, functionName: 'totals' })
				if (!Array.isArray(totals)) throw new Error('Missing capital totals')
				const [rep, commitment] = totals
				expect(rep).toBe(5000n * 10n ** 18n)
				expect(commitment).toBe(10n * 10n ** 18n)
				for (const pool of pools) expect(pool.shareTokenSupplyAttoShares).toBeGreaterThan(0n)
			} finally {
				await backend.dispose()
				resetActiveEnvironmentForTesting()
			}
		},
		simulationSetupTimeoutMs,
	)
}
