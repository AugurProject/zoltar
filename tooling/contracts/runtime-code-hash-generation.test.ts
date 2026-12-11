import { expect, test } from 'bun:test'
import { deploymentRuntimeCodeHashes } from '@zoltar/statoblast-shared/deployment/runtimeCodeHashes'
import { collectRuntimeCodeHashes } from './runtime-code-hash-generation.mts'

test('isolated deployments reproduce every committed profile and genesis runtime pin', async () => {
	const actual = await collectRuntimeCodeHashes()
	expect(actual).toEqual(deploymentRuntimeCodeHashes)
	for (const profile of ['mainnet', 'sepolia', 'deterministic'] as const) {
		expect(actual[profile].yes.statoblast['securityPoolFactory']).not.toBe(actual[profile].no.statoblast['securityPoolFactory'])
		expect(actual[profile].yes.trading['tradingRouter']).not.toBe(actual[profile].no.trading['tradingRouter'])
	}
	expect(actual.sepolia.yes.statoblast['sharedPoolPriceFeedImplementation']).not.toBe(actual.deterministic.yes.statoblast['sharedPoolPriceFeedImplementation'])
}, 300_000)
