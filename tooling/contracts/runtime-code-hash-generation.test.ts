import { expect, test } from 'bun:test'
import { deploymentRuntimeCodeHashes } from '@zoltar/statoblast-shared/deployment/runtimeCodeHashes'
import { repositoryRoot } from '../repo/root.mts'

test('isolated deployments reproduce every runtime pin without requiring existing Trading pins', async () => {
	// Keep the missing-pin fixture in a child process so other tests retain the committed pins.
	const child = Bun.spawn(
		[
			process.execPath,
			'-e',
			`
		import { deploymentRuntimeCodeHashes } from '@zoltar/statoblast-shared/deployment/runtimeCodeHashes'
		import { collectRuntimeCodeHashes } from './tooling/contracts/runtime-code-hash-generation.mts'
		import { createCompleteDeploymentPlan, getPinnedTradingDeploymentSteps } from './tooling/contracts/deployment-plan.mts'
		import { getUniswapDeployment } from './tooling/contracts/uniswap-deployment.mts'
		import { MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE } from './ui/coreShared/ts/wallet/networkProfile.ts'
		for (const profile of Object.values(deploymentRuntimeCodeHashes)) {
			for (const pins of Object.values(profile)) Reflect.deleteProperty(pins.trading, 'tradingRouter')
		}
		const uniswap = await getUniswapDeployment(11_155_111)
		for (const build of [
			() => getPinnedTradingDeploymentSteps(MAINNET_NETWORK_PROFILE, 'mainnet'),
			() => createCompleteDeploymentPlan(SEPOLIA_NETWORK_PROFILE, uniswap),
		]) {
			let rejected = false
			try { build() } catch (error) {
				if (!(error instanceof Error) || !error.message.includes('runtime code hash')) throw error
				rejected = true
			}
			if (!rejected) throw new Error('Production deployment accepted a missing Trading pin')
		}
		console.log(JSON.stringify(await collectRuntimeCodeHashes()))
	`,
		],
		{ cwd: repositoryRoot, stdout: 'pipe', stderr: 'pipe' },
	)
	const [exitCode, output, errorOutput] = await Promise.all([child.exited, new Response(child.stdout).text(), new Response(child.stderr).text()])
	if (exitCode !== 0) throw new Error(`Missing-pin generation failed: ${errorOutput}`)
	const actual = JSON.parse(output)
	expect(actual).toEqual(deploymentRuntimeCodeHashes)
	for (const profile of ['mainnet', 'sepolia', 'deterministic'] as const) {
		expect(actual[profile].yes.statoblast['securityPoolFactory']).not.toBe(actual[profile].no.statoblast['securityPoolFactory'])
		expect(actual[profile].yes.trading['tradingRouter']).not.toBe(actual[profile].no.trading['tradingRouter'])
	}
	expect(actual.sepolia.yes.statoblast['sharedPoolPriceFeedImplementation']).not.toBe(actual.deterministic.yes.statoblast['sharedPoolPriceFeedImplementation'])
}, 300_000)
