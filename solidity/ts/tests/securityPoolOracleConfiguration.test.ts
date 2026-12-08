import { describe, test } from 'bun:test'
import { encodeDeployData, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { deployContract } from '../testSupport/deployContract'
import assert from '../testSupport/simulator/utils/assert'
import { addressString } from '../testSupport/simulator/utils/bigint'
import { GENESIS_REPUTATION_TOKEN, WETH_ADDRESS } from '../testSupport/simulator/utils/constants'
import { getInfraContractAddresses } from '../testSupport/simulator/utils/contracts/deployStatoblast'
import { statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact, statoblast_SecurityPool_SecurityPool as securityPoolArtifact } from '../types/contractArtifact'
import { boundCloneInitCode, priceFeedCloneBindings } from '../testSupport/boundClones'
import { useSecurityPoolFixture } from './statoblast/securityPoolFixture'
import {
	DEFAULT_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS,
	MAX_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS,
	ORACLE_DISPUTE_DELAY,
	ORACLE_ESCALATION_HALT_MULTIPLIER_BPS,
	ORACLE_FEE_PERCENTAGE,
	ORACLE_MAX_SETTLEMENT_BASE_FEE_MULTIPLIER_BPS,
	ORACLE_MULTIPLIER,
	ORACLE_PROTOCOL_FEE,
	ORACLE_SETTLEMENT_TIME,
	ORACLE_TARGET_PRICE_ERROR_FOR_DISPUTE,
} from '@zoltar/statoblast-shared/initialReport/oracleInitialReport'
/** The shared price feed implementation's constructor: WETH, OpenOracle, then the oracle settlement parameters. */
type FeedImplementationConstructorArgs = [Address, Address, bigint, number, number, number, number, number, Address, bigint, bigint]

async function deployFeedImplementation(client: ReturnType<ReturnType<typeof useSecurityPoolFixture>['owner']>, args: FeedImplementationConstructorArgs) {
	return await deployContract(client, encodeDeployData({ abi: feedArtifact.abi, bytecode: `0x${feedArtifact.evm.bytecode.object}`, args }))
}

describe('Security pool oracle configuration guards', () => {
	const fixture = useSecurityPoolFixture()
	const getFeedImplementationArgs = (): FeedImplementationConstructorArgs => [
		WETH_ADDRESS,
		getInfraContractAddresses().openOracle,
		ORACLE_TARGET_PRICE_ERROR_FOR_DISPUTE,
		ORACLE_SETTLEMENT_TIME,
		ORACLE_DISPUTE_DELAY,
		ORACLE_PROTOCOL_FEE,
		ORACLE_FEE_PERCENTAGE,
		ORACLE_MULTIPLIER,
		zeroAddress,
		ORACLE_ESCALATION_HALT_MULTIPLIER_BPS,
		ORACLE_MAX_SETTLEMENT_BASE_FEE_MULTIPLIER_BPS,
	]

	test('the shared implementation reports the OpenOracle priority fee limit, and a feed at that limit keeps its bounty within OpenOracle limits', async () => {
		const client = fixture.owner()
		const implementation = getInfraContractAddresses().sharedPoolPriceFeedImplementation
		assert.strictEqual(await client.readContract({ abi: feedArtifact.abi, address: implementation, functionName: 'maximumReportPriorityFeeAttoEthPerGas' }), MAX_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS)
		// A security pool rejects any higher priority fee at deployment, so this is the costliest feed configuration.
		const securityPool = await fixture.deploySecurityPool(undefined, undefined, { reportPriorityFeeAttoEthPerGas: MAX_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS })
		const feed = await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		assert.strictEqual(await client.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'initialReportPriorityFeeAttoEthPerGas' }), MAX_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS)
		assert.ok((await client.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })) <= (1n << 96n) - 1n)
	})

	test('the implementation constructor rejects active timing and risk parameters that cannot produce safe reports', async () => {
		const cases: readonly { change: (args: FeedImplementationConstructorArgs) => void; message: RegExp }[] = [
			{
				change: args => {
					args[2] = 10_000_000n
				},
				message: /target price error must be below/i,
			},
			{
				change: args => {
					args[2] = 10_000_001n
				},
				message: /target price error must be below/i,
			},
			{
				change: args => {
					args[3] = args[4]
				},
				message: /Settlement time must exceed dispute delay/,
			},
			{
				change: args => {
					args[4] = args[3] + 1
				},
				message: /Settlement time must exceed dispute delay/,
			},
			{
				change: args => {
					args[5] = 490_000
					args[6] = 10_000
				},
				message: /oracle fees must be below/i,
			},
			{
				change: args => {
					args[7] = 99
				},
				message: /dispute multiplier must be at least/i,
			},
			{
				change: args => {
					args[9] = 0n
				},
				message: /escalation multiplier zero/i,
			},
			{
				change: args => {
					args[10] = 9999n
				},
				message: /max settlement base fee multiplier/i,
			},
		]
		for (const entry of cases) {
			const args = getFeedImplementationArgs()
			entry.change(args)
			await assert.rejects(deployFeedImplementation(fixture.owner(), args), entry.message)
		}
		const minimumArgs = getFeedImplementationArgs()
		minimumArgs[7] = 100
		const implementation = await deployFeedImplementation(fixture.owner(), minimumArgs)
		assert.strictEqual(await fixture.owner().readContract({ abi: feedArtifact.abi, address: implementation, functionName: 'multiplier' }), 100n)
	})

	test('shared feeds retain a positive collateral floor even with zero base fee (#595)', async () => {
		const client = fixture.owner()
		const args = getFeedImplementationArgs()
		args[2] = 1_000_000n
		const implementation = await deployFeedImplementation(client, args)
		const factory = getInfraContractAddresses().securityPoolFactory
		for (const priority of [DEFAULT_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS, MAX_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS]) {
			// The feed reads its priority fee and report collateral floor from its security pool.
			const securityPool = await fixture.deploySecurityPool(undefined, undefined, { reportPriorityFeeAttoEthPerGas: priority })
			const feed = await deployContract(client, boundCloneInitCode(implementation, priceFeedCloneBindings({ securityPoolFactory: factory, securityPool, universeId: fixture.base.genesisUniverse, repToken: addressString(GENESIS_REPUTATION_TOKEN) })))
			for (const baseFee of [0n, 30n * 10n ** 9n]) {
				await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: [`0x${baseFee.toString(16)}`] })
				await fixture.base.mockWindow.request({ method: 'evm_mine', params: [] })
				assert.strictEqual((await client.getBlock()).baseFeePerGas, baseFee)
				const minimum = await client.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEth' })
				assert.strictEqual(minimum, await client.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumReportCollateral' }))
				assert.strictEqual(await client.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'timeType' }), true)
				assert.strictEqual(await client.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'trackDisputes' }), true)
				assert.ok(minimum > 1n)
				assert.ok(minimum <= (1n << 128n) - 1n)
			}
			await fixture.base.mockWindow.setNextBlockBaseFeePerGasToZero()
		}
	})
})
