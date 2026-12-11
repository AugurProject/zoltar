import { simulateSettlement } from '../../protocol/settlementSimulation.js'
import { encodeAbiParameters, getAddress, keccak256 } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
} from '@zoltar/ui-statoblast-shared/contractArtifact.js'
/// <reference types='bun-types' />

import { afterAll, beforeAll, describe, expect, test } from 'bun:test'
import { act } from 'preact/test-utils'
import { installActiveEnvironmentForTesting, resetActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { getRegisteredSimulationScenarios, getSimulationScenarioLabel } from '@zoltar/ui-core-shared/simulation/scenarios.js'
import { activateSimulationBackendProfile, createBootstrappedSimulationBackendWithRetry, simulationSetupTimeoutMs, simulationWaitOptions, type SimulationBackend } from '@zoltar/ui-core-shared/tests/simulation/testUtils.js'
import { installDomEnvironment } from '@zoltar/ui-core-shared/tests/testUtils/domEnvironment.js'
import { waitFor } from '@zoltar/ui-core-shared/tests/testUtils/queries.js'
import { renderIntoDocument } from '@zoltar/ui-core-shared/tests/testUtils/renderIntoDocument.js'
import { LiveSettlementControls } from '../../features/LiveSettlementControls.js'
import { DEFAULT_TRADE_SETTINGS } from '../../lib/tradeSettings.js'
import { loadForkMigrationContext } from '../../protocol/forks.js'
import { createTradingWalletClient, discoverLiveUniverseMarketPage, loadLiveBalances, submitFreshSettlement } from '../../protocol/live.js'
import { FORKED_TRADING_SIMULATION_SCENARIO, registerTradingSimulationScenario } from '../../simulation/index.js'
import { buttonByLabel } from '../support/dom.js'
import { passthroughWorkflowPanelProps } from '../support/liveWorkflowPanelProps.js'
import { simulationDeploymentConfiguration } from '../support/simulationDeploymentConfiguration.js'

function operationButton(label: string) {
	const match = Array.from(document.querySelectorAll('[aria-label="Settlement operation"] button')).find(button => button.textContent?.trim() === label)
	if (!(match instanceof HTMLButtonElement)) throw new Error(`Missing ${label} operation`)
	return match
}

describe(`${FORKED_TRADING_SIMULATION_SCENARIO} simulation scenario`, () => {
	let backend: SimulationBackend

	beforeAll(async () => {
		backend = await createBootstrappedSimulationBackendWithRetry(FORKED_TRADING_SIMULATION_SCENARIO, 1, 'trading')
		await backend.setTransactionDelayMilliseconds(0)
		await backend.setQueryDelayMilliseconds(0)
	}, simulationSetupTimeoutMs)

	afterAll(async () => {
		if (backend !== undefined) await backend.dispose()
		resetActiveEnvironmentForTesting()
	}, 30_000)

	test('is registered for the Trading scenario picker', () => {
		registerTradingSimulationScenario()
		expect(getRegisteredSimulationScenarios()).toContain(FORKED_TRADING_SIMULATION_SCENARIO)
		expect(getSimulationScenarioLabel(FORKED_TRADING_SIMULATION_SCENARIO)).toBe('Trading after a fork')
	})

	test('forks the funded market universe while the wallet keeps its parent-universe shares and a branch has a child pool', async () => {
		activateSimulationBackendProfile(backend)
		const client = backend.createReadClient()
		const { markets } = await discoverLiveUniverseMarketPage(client, simulationDeploymentConfiguration(backend), 0n)
		const market = markets[0]
		if (market === undefined || market.loadError !== undefined) throw new Error('Forked scenario market is missing')
		expect(market.universeForkTime).toBeGreaterThan(0n)
		expect(market.pair).toBeDefined()
		const account = backend.accounts[0]
		if (account === undefined) throw new Error('Simulation wallet is missing')
		const provider = backend.getProvider()
		if (provider === undefined) throw new Error('Missing simulation provider')
		const balances = await loadLiveBalances(client, market, account)
		for (const balance of [balances.yes, balances.no, balances.invalid, balances.lp]) expect(balance).toBeGreaterThan(0n)
		const context = await loadForkMigrationContext(client, market)
		expect(context.kind).toBe('categorical')
		expect(context.question).toMatchObject({ title: 'Will this resolve? (security pool question 1)', marketType: 'binary', outcomeLabels: ['Yes', 'No'], outcomesComplete: true })
		expect(context.question.createdAt).toBeGreaterThan(0n)
		expect(context.question.endTime).toBeGreaterThan(0n)
		expect(context.availableTargets.map(target => target.label)).toEqual(['Invalid', 'Yes', 'No'])
		expect(context.availableTargets.find(target => target.label === 'Yes')?.canonicalPool).toBeDefined()
	}, 60_000)

	// The limit leaves each of the test's four simulation waits room to report on its own, plus the transactions between them.
	test(
		'enables Fork migration behind the full-balance acknowledgment and migrates the shares on chain',
		async () => {
			activateSimulationBackendProfile(backend)
			const dom = installDomEnvironment('http://localhost/#/market?simulate=1&simScenario=trading-forked')
			const restore = installActiveEnvironmentForTesting(backend, backend)
			const configuration = simulationDeploymentConfiguration(backend)
			const client = backend.createReadClient()
			const { markets } = await discoverLiveUniverseMarketPage(client, configuration, 0n)
			const market = markets[0]
			const account = backend.accounts[0]
			if (market === undefined || account === undefined) throw new Error('Forked scenario market or wallet is missing')
			const provider = backend.getProvider()
			if (provider === undefined) throw new Error('Missing simulation provider')
			const balances = await loadLiveBalances(client, market, account)
			let refreshes = 0
			const rendered = await renderIntoDocument(
				<LiveSettlementControls
					{...passthroughWorkflowPanelProps}
					nowSeconds={100n}
					configuration={configuration}
					market={market}
					balances={balances}
					balanceState='ready'
					account={account}
					walletClient={createTradingWalletClient(provider, account)}
					settings={DEFAULT_TRADE_SETTINGS}
					refresh={async () => {
						refreshes += 1
					}}
				/>,
			)
			try {
				expect(operationButton('Migrate').disabled).toBe(false)
				expect(operationButton('Migrate').getAttribute('aria-pressed')).toBe('true')
				expect(operationButton('Redeem sets').disabled).toBe(true)
				await waitFor(() => expect(document.body.textContent).toContain('Will this resolve?'), simulationWaitOptions)
				expect(document.body.textContent).toContain('Fork question')
				expect(document.body.textContent).toContain('Binary')
				expect(document.body.textContent).toContain('Created')
				expect(document.body.textContent).toContain('End time')
				const yesTarget = Array.from(document.querySelectorAll('button')).find(candidate => candidate.textContent?.includes('Yes') === true && candidate.closest('[aria-label="Settlement operation"]') === null && candidate.closest('.enum-dropdown') === null)
				if (!(yesTarget instanceof HTMLButtonElement)) throw new Error('Missing Yes fork target')
				await act(() => yesTarget.click())
				await waitFor(() => expect(document.body.textContent).toContain('Migrates your entire balance'), simulationWaitOptions)
				const acknowledgment = document.querySelector('.trade-impact-acknowledge input[type="checkbox"]')
				if (!(acknowledgment instanceof HTMLInputElement)) throw new Error('Missing migration acknowledgment')
				expect(acknowledgment.checked).toBe(false)
				expect(acknowledgment.closest('label')?.textContent).toContain('tops up each selected child universe to ')
				expect(acknowledgment.closest('label')?.textContent).toContain('subtracting shares already migrated there, and keeps the original shares in the parent universe, permanently locking my Yes transfers')
				expect(buttonByLabel('Migrate to 1 child universe').disabled).toBe(true)
				await act(() => acknowledgment.click())
				// The action also waits for the migration quote, which can land just after the acknowledgment.
				await waitFor(() => expect(buttonByLabel('Migrate to 1 child universe').disabled).toBe(false), simulationWaitOptions)
				await act(() => buttonByLabel('Migrate to 1 child universe').click())
				await waitFor(() => expect(document.body.textContent).toContain('Migrate to 1 child universe confirmed.'), simulationWaitOptions)
				expect(refreshes).toBeGreaterThan(0)
				// A completed target can remain in a batch when another wallet view migrated it first.
				// Prepare No with its own shares, then repeat Yes alongside a new Yes-share destination.
				const writer = createTradingWalletClient(provider, account)
				const migrate = async (sourceOutcome: 'YES' | 'NO', targetOutcomeIndexes: readonly bigint[]) => {
					const quote = await simulateSettlement(writer, configuration, market, account, 'migrate-shares', { sourceOutcome, targetOutcomeIndexes })
					const hash = await submitFreshSettlement(writer, configuration, account, quote, async write => await write())
					expect((await writer.waitForTransactionReceipt({ hash })).status).toBe('success')
				}
				// The scenario activates only the Yes branch. Migrating into a child universe without a pool
				// requires its fork branch to be active (#1565), so start and activate the No branch first.
				const factory = await client.readContract({ abi: poolArtifact.abi, address: market.pool, functionName: 'securityPoolFactory' })
				const portfolio = await client.readContract({ abi: factoryArtifact.abi, address: getAddress(factory), functionName: 'securityPoolOf', args: [market.pool] })
				const coordinator = getAddress(await client.readContract({ abi: securityPoolArtifact.abi, address: getAddress(portfolio), functionName: 'forkController' }))
				const noUniverse = BigInt(keccak256(encodeAbiParameters([{ type: 'uint248' }, { type: 'uint256' }], [market.universeId, 2n]))) & ((1n << 248n) - 1n)
				for (const [functionName, args] of [
					['startBranch', [market.universeId, 2n]],
					['finalizeBranch', [noUniverse]],
				] as const) {
					const hash = await writer.writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName, args, account })
					expect((await writer.waitForTransactionReceipt({ hash })).status).toBe('success')
				}
				await migrate('NO', [2n])
				await migrate('YES', [1n, 2n])
				const migrated = await loadForkMigrationContext(client, market, account)
				for (const outcomeIndex of [1n, 2n]) expect(migrated.availableTargets.find(target => target.outcomeIndex === outcomeIndex)?.migrated.yes).toBe(balances.yes)
			} finally {
				await rendered.cleanup()
				restore()
				dom.cleanup()
			}
		},
		4 * simulationWaitOptions.timeout + 60_000,
	)
})
