import { keccak256, hexToBytes } from '@zoltar/core-shared/evm/ethereum'
import type { Hash, Hex } from '@zoltar/core-shared/evm/ethereum'
import type { RuntimeHashProfile, RuntimeHashSet } from '@zoltar/statoblast-shared/deployment/runtimeCodeHashes'
import { createAnvilNodeForConnectionMode } from '../../solidity/ts/testSupport/simulator/anvilNode.ts'
import { createPreparedDeploymentClient, runDeploymentPlan } from './deploy-testnet.mts'
import { createDeploymentPlanSteps, getTradingDeploymentSteps, withDeploymentRuntimeCodeHashes } from './deployment-plan.mts'
import { getUniswapDeployment } from './uniswap-deployment.mts'
import { getDeploymentSteps } from '../../ui/statoblastShared/ts/protocol/deployment.ts'
import { getBootstrapDescendantAddresses } from '../../ui/statoblastShared/ts/protocol/deploymentHelpers.ts'
import { MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE, getGenesisNetworkProfile } from '../../ui/coreShared/ts/wallet/networkProfile.ts'

const statoblastIds = new Set(['escalationGameFactory', 'openOracle', 'sharedPoolPriceFeedImplementation', 'securityPoolFactory', 'questionForker', 'shareTokenFactory'])
const ANVIL_PRIVATE_KEY = '0xac0974bec39a17e36ba4a6b4d238ff944bacb478cbed5efcae784d7bf4f2ff80'

type RuntimePins = Readonly<Record<RuntimeHashProfile, Readonly<Record<'yes' | 'no', RuntimeHashSet>>>>

/** Measure only on fresh isolated chains. Uniswap and Zoltar keep their independent runtime verifiers. */
async function collectOutcome(kind: RuntimeHashProfile, outcome: 'yes' | 'no'): Promise<RuntimeHashSet> {
	const chainIds = { mainnet: 1, sepolia: 11_155_111, deterministic: 31_337 }
	const chainId = chainIds[kind]
	const node = await createAnvilNodeForConnectionMode(
		{ type: 'spawn-isolated', rpcUrl: '', port: 0 },
		{
			chainId,
			context: 'runtime pin generation',
			disableCodeSizeLimit: false,
			gasLimit: 100_000_000n,
			hardfork: 'osaka',
			startTimestamp: 1n,
			zeroFees: false,
		},
	)
	try {
		// Mainnet protocol installation needs no Uniswap deployment; only testnets deploy its pinned inputs.
		const uniswap = await getUniswapDeployment(kind === 'deterministic' ? chainId : 11_155_111)
		const profile = getGenesisNetworkProfile(kind === 'mainnet' ? MAINNET_NETWORK_PROFILE : { ...SEPOLIA_NETWORK_PROFILE, wethAddress: uniswap.addresses.wethAddress }, outcome)
		const client = createPreparedDeploymentClient({ chain: { ...profile.chain, id: chainId }, maxFeePerGas: 100_000_000_000n, maxTotalCost: 35_000_000_000_000_000_000n, privateKey: ANVIL_PRIVATE_KEY, rpcUrl: node.rpcUrl, log: () => {} })
		if (kind === 'mainnet') {
			// The external REP constructor dependency supplies a nonzero supply; it is not a protocol runtime pin.
			await node.anvilWindowEthereum.addStateOverrides({ [profile.genesisRepTokenAddress]: { code: hexToBytes('0x60015f5260205ff3') } })
		}
		const tradingSteps = getTradingDeploymentSteps(profile)
		const tradingIds = new Set(tradingSteps.map(step => step.id))
		const plan = kind === 'mainnet' ? [...getDeploymentSteps(profile), ...tradingSteps] : createDeploymentPlanSteps(profile, uniswap)
		const statoblast: Record<string, Hash> = {}
		const trading: Record<string, Hash> = {}
		await runDeploymentPlan(
			withDeploymentRuntimeCodeHashes(
				plan.map(step => {
					if (!statoblastIds.has(step.id) && !tradingIds.has(step.id)) return step
					const pins = statoblastIds.has(step.id) ? statoblast : trading
					// Measurement is confined to this local plan. Production deployment always reads committed pins.
					return {
						...step,
						verifyRuntimeCode: async (_client: unknown, code: Hex) => {
							pins[step.id] = keccak256(code)
						},
					}
				}),
				profile,
				kind,
			),
			client,
			() => {},
		)
		if (Object.keys(statoblast).length !== statoblastIds.size || Object.keys(trading).length !== tradingIds.size) throw new Error('Runtime pin generation missed a deployment step')
		const descendants: Record<string, Hash> = {}
		for (const [id, address] of Object.entries(getBootstrapDescendantAddresses(profile))) {
			const code = await client.getCode({ address })
			if (code === undefined || code === '0x') throw new Error(`Missing deployed descendant ${kind}/${outcome}/${id}`)
			descendants[id] = keccak256(code)
		}
		return { statoblast, trading, descendants }
	} finally {
		await node.dispose()
	}
}

export async function collectRuntimeCodeHashes(): Promise<RuntimePins> {
	const profile = async (kind: RuntimeHashProfile) => ({ yes: await collectOutcome(kind, 'yes'), no: await collectOutcome(kind, 'no') })
	return { mainnet: await profile('mainnet'), sepolia: await profile('sepolia'), deterministic: await profile('deterministic') }
}

export function assertRuntimeCodeHashesCurrent(expected: string, actual: string) {
	if (expected !== actual) throw new Error('Runtime code hashes are stale. Run bun run generate:runtime-hashes and review the committed changes.')
}
