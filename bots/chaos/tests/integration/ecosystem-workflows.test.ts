import { evaluateOperationCatalog } from '../../src/operations/catalog.ts'
import { selectExecutableOperationPlan } from '../../src/runtime/selection.ts'
import { preflightOperationPreview } from '../../src/execution/operation-preview.ts'
import { createManualOperationController } from '../../src/runtime/manual-operations.ts'
import { createSignerOperationGate } from '@zoltar/bot-shared/execution/signer-operation-gate'
import { afterAll, beforeAll, describe, expect, test } from 'bun:test'
import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { join } from 'node:path'
import { createPublicClient, createWalletClient, getAddress, http, parseTransaction, privateKeyToAccount, zeroAddress } from '@zoltar/bot-shared/ethereum'
import type { OperatorSettings } from '../../src/config/settings.ts'
import { recoverPendingTransactions } from '../../src/execution/recovery.ts'
import { TransactionAwaitingRecovery, executeOperationPlan } from '../../src/execution/transaction-executor.ts'
import type { ExecutionEnvironment } from '../../src/execution/execution-context.ts'
import type { EvaluatedOperation, OperationPlan } from '../../src/operations/types.ts'
import { chaosChain, createChaosReadPool, performCanonicalScan, planningOptions } from '../../src/runtime/canonical-scan.ts'
import { executionProfileId } from '../../src/runtime/operator.ts'
import { preflightTransactionSubmissionNetwork } from '../../src/runtime/submission-preflight.ts'
import { loadRuntimeState } from '../../src/state/operator-state.ts'
import { initialDurableState, initialRuntimeState } from '../../src/state/initial-state.ts'
import { ZoltarQuestionData_ZoltarQuestionData, statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger, statoblast_WETH9_WETH9, trading_TwoWayConstantProductFactory_TwoWayConstantProductFactory } from '../../../../solidity/ts/types/contractArtifact.ts'
import { CHAOS_TEST_FINALITY_BLOCKS, CHAOS_TEST_PRIVATE_KEY, ONE_TOKEN, WETH_ADDRESS, createChaosAnvilFixture, type ChaosAnvilFixture, type ChaosRpcProxy } from './anvil-fixture.ts'

const SCAN_SEED = 42
const ANVIL_CLOCK = () => 2_000_000_700_000
const OPERATION_IDS = ['zoltar.question.create-binary', 'open-oracle.weth.wrap', 'trading.pair.create', 'statoblast.capital.deposit'] as const

let fixture: ChaosAnvilFixture | undefined

beforeAll(async () => {
	fixture = await createChaosAnvilFixture()
})

afterAll(async () => {
	await fixture?.dispose()
})

function requiredFixture() {
	if (fixture === undefined) throw new Error('Anvil integration fixture was not initialized')
	return fixture
}

async function temporaryStateFile() {
	const directory = await mkdtemp(join(tmpdir(), 'zoltar-chaos-integration-'))
	return {
		dispose: async () => await rm(directory, { force: true, recursive: true }),
		path: join(directory, 'operator-state.json'),
	}
}

function settingsFor(current: ChaosAnvilFixture, proxy: ChaosRpcProxy, stateFile: string): OperatorSettings {
	return {
		connectivity: {
			publicRpcUrls: [proxy.rpcUrl],
			quorumRpcUrls: [],
			readRpcUrl: proxy.rpcUrl,
			rpcQuorum: 1,
		},
		deployment: {
			multicall3: current.infra.multicall3,
			openOracle: current.infra.openOracle,
			questionData: current.infra.zoltarQuestionData,
			securityPoolFactory: current.infra.securityPoolFactory,
			questionForker: current.infra.questionForker,
			tradingFactory: current.tradingFactory,
			tradingRouter: current.tradingRouter,
			weth: getAddress(WETH_ADDRESS),
			zoltar: current.infra.zoltar,
		},
		discovery: {
			maxPools: 100,
			maxQuestions: 100,
			maxUniverses: 100,
		},
		network: { chainId: 1, explorerUrl: '', maximumBlockIntervalSeconds: 15, name: 'mainnet' },
		networkConfigured: true,
		paused: false,
		privateKey: CHAOS_TEST_PRIVATE_KEY,
		runtime: {
			execute: true,
			pollMilliseconds: 1_000,
			once: false,
			protocolLogBlockSpan: 50_000,
			protocolStartBlock: 0n,
			stateFile,
			ui: false,
			uiHost: '127.0.0.1',
			uiPort: 4_193,
		},
		scheduler: { maximumDelaySeconds: 3_600, minimumDelaySeconds: 60 },
		strategy: {
			allowHighRiskOperations: true,
			allowIrreversibleOperations: false,
			initializeGenesisUniverse: false,
			selectableOperationAllowlist: [
				'open-oracle.deposit',
				'open-oracle.weth.wrap',
				'open-oracle.withdraw',
				'statoblast.complete-set.create',
				'statoblast.complete-set.redeem',
				'statoblast.security-pool.add-question',
				'statoblast.capital.deposit',
				'statoblast.capital.set-commitment',
				'trading.liquidity.add-eth',
				'trading.pair.create',
				'trading.pair.initialize-eth',
				'zoltar.question.create-binary',
				'zoltar.question.create-categorical',
			],
			enabledEcosystems: ['zoltar', 'statoblast', 'open-oracle', 'trading'],
			maximumEthPerOperationAttoEth: ONE_TOKEN / 100n,
			maximumGasCostAttoEth: ONE_TOKEN,
			maximumRepPerOperationAttoRep: 200n * ONE_TOKEN,
			minimumEthReserveAttoEth: ONE_TOKEN,
			minimumRepReserveAttoRep: 100n * ONE_TOKEN,
			workflowValidForBlocks: 256n,
		},
		submission: {
			minimumBundleRelaySuccesses: 1,
			mode: 'public',
			relayUrls: [],
		},
		version: 2,
	}
}

function requiredPlan(evaluations: readonly EvaluatedOperation[], id: string): OperationPlan {
	const matching = evaluations.filter(evaluation => evaluation.definition.id === id)
	expect(matching, `${id} evaluation`).toHaveLength(1)
	const evaluation = matching[0]
	if (evaluation === undefined) throw new Error(`Canonical scan did not include ${id}`)
	expect(evaluation.eligibility, `${id} eligibility`).toEqual({ blockers: [], eligible: true })
	if (evaluation.plan === undefined) throw new Error(`Canonical scan did not produce an executable ${id} plan: ${evaluation.eligibility.blockers.join('; ')}`)
	return evaluation.plan
}

function runtimeContext(settings: OperatorSettings) {
	const account = privateKeyToAccount(CHAOS_TEST_PRIVATE_KEY)
	const pool = createChaosReadPool(settings)
	const state = initialRuntimeState(false, account.address, settings.network.chainId, initialDurableState(settings.network.chainId, false, executionProfileId(settings), account.address))
	const chain = chaosChain(settings)
	const wallet = createWalletClient({ account, chain, transport: pool.transport })
	const environment: ExecutionEnvironment = {
		chain,
		clock: ANVIL_CLOCK,
		finalityBlocks: CHAOS_TEST_FINALITY_BLOCKS,
		pool,
		sender: account.address,
		settings,
		state,
		wallet,
	}
	return { account, chain, environment, pool, state }
}

async function canonicalPlans(context: ReturnType<typeof runtimeContext>) {
	const scan = await canonicalRescan(context)
	return { plans: OPERATION_IDS.map(id => requiredPlan(scan.evaluations, id)), scan }
}

async function canonicalRescan(context: ReturnType<typeof runtimeContext>, previous?: Awaited<ReturnType<typeof performCanonicalScan>>) {
	const scan = await performCanonicalScan(context.environment.settings, context.pool, context.account.address, SCAN_SEED, previous?.index, previous?.topologyCache, { clock: ANVIL_CLOCK })
	expect(scan.indexComplete).toBeTrue()
	expect(scan.carriedDepositsComplete).toBeTrue()
	context.state.evaluations = scan.evaluations
	context.state.inventory = scan.inventory
	context.state.lastScannedBlock = scan.anchor.blockNumber
	context.state.protocolIndex = scan.index
	return scan
}

async function executeCanonicalOperation(context: ReturnType<typeof runtimeContext>, scan: Awaited<ReturnType<typeof performCanonicalScan>>, id: string) {
	const plan = requiredPlan(scan.evaluations, id)
	const workflow = await executeOperationPlan(context.environment, plan)
	expect(workflow.status, `${id} workflow status`).toBe('completed')
	expect(
		workflow.steps.every(step => step.status === 'confirmed'),
		`${id} transaction status`,
	).toBeTrue()
	return { plan, scan: await canonicalRescan(context, scan), workflow }
}

describe('real ecosystem workflows through the production chaos runtime', () => {
	test('pending gas estimates and mined blocks use the same advancing fixture clock', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const client = createPublicClient({ transport: http(current.node.rpcUrl) })
		for (let block = 0; block < 3; block += 1) {
			const latest = await client.getBlock()
			const pending = await current.node.anvilWindowEthereum.requestRaw({ method: 'eth_getBlockByNumber', params: ['pending', false] })
			if (typeof pending !== 'object' || pending === null || !('timestamp' in pending) || typeof pending.timestamp !== 'string') throw new Error('Pending fixture block has no timestamp')
			const pendingTimestamp = BigInt(pending.timestamp)
			expect(pendingTimestamp).toBe(latest.timestamp + 1n)
			await current.node.anvilWindowEthereum.requestRaw({ method: 'evm_mine', params: [] })
			expect((await client.getBlock()).timestamp).toBe(pendingTimestamp)
		}
	})

	test('confirms direct shared-feed report funding through the production receipt validator', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy()
		const relay = current.createPrivateRelay()
		const stateFile = await temporaryStateFile()
		try {
			const settings = settingsFor(current, proxy, stateFile.path)
			settings.strategy.selectableOperationAllowlist = [...settings.strategy.selectableOperationAllowlist, 'statoblast.oracle.request-price']
			settings.strategy.maximumEthPerOperationAttoEth = ONE_TOKEN
			settings.submission = { minimumBundleRelaySuccesses: 1, mode: 'private', relayUrls: [relay.relayUrl] }
			const context = runtimeContext(settings)
			const initial = await canonicalRescan(context)
			const wrap = requiredPlan(evaluateOperationCatalog(initial.snapshot, { ...planningOptions(settings, SCAN_SEED), operationInputs: { amount: ONE_TOKEN.toString() } }), 'open-oracle.weth.wrap')
			expect((await executeOperationPlan(context.environment, wrap)).status).toBe('completed')
			const funded = await canonicalRescan(context, initial)
			const requested = await executeCanonicalOperation(context, funded, 'statoblast.oracle.request-price')
			expect(requested.workflow.steps.find(step => step.id === 'request-price')?.status).toBe('confirmed')
			expect(requested.scan.snapshot.pools.some(pool => pool.pendingReportId !== '0')).toBeTrue()
		} finally {
			relay.dispose()
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('preflights canonical pool deployment before random selection or signing', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy()
		const stateFile = await temporaryStateFile()
		try {
			const context = runtimeContext(settingsFor(current, proxy, stateFile.path))
			const scan = await canonicalRescan(context)
			const created = await executeCanonicalOperation(context, scan, 'zoltar.question.create-binary')
			const deployment = requiredPlan(created.scan.evaluations, 'statoblast.security-pool.add-question')
			const wrap = requiredPlan(created.scan.evaluations, 'open-oracle.weth.wrap')
			const rejected: string[] = []
			const before = proxy.successfulSendRawTransactionParams.length
			const selected = await selectExecutableOperationPlan(
				[deployment, wrap],
				plan => preflightOperationPreview(context.environment, plan),
				(plan, error) => {
					rejected.push(`${plan.definitionId}: ${error.message}`)
				},
				() => 0,
			)
			expect(selected).toBeDefined()
			expect(proxy.successfulSendRawTransactionParams).toHaveLength(before)
			expect(selected).toBe(deployment)
			expect(rejected).toEqual([])
			await executeCanonicalOperation(context, created.scan, 'statoblast.security-pool.add-question')
		} finally {
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('executes a reviewed manual WETH operation once through the production executor', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy()
		const stateFile = await temporaryStateFile()
		try {
			const settings = settingsFor(current, proxy, stateFile.path)
			const context = runtimeContext(settings)
			let previous = await canonicalRescan(context)
			const controller = createManualOperationController({
				preflight: plan => preflightOperationPreview(context.environment, plan),
				configuration: { path: '/unused', rememberSigner: false, revision: 'manual-integration', settings },
				execute: async plan => {
					await executeOperationPlan(context.environment, plan)
				},
				gate: createSignerOperationGate(),
				scan: async () => {
					previous = await canonicalRescan(context, previous)
					return previous
				},
				state: context.state,
			})
			const preview = await controller.handle({ action: 'preview', definitionId: 'open-oracle.weth.wrap', inputs: { seed: { source: 'custom', value: '7' }, maxEthSpendAttoEth: { source: 'custom', value: '100' }, amount: { source: 'custom', value: '73' } } })
			if (typeof preview !== 'object' || preview === null) throw new Error('Manual preview unavailable')
			expect(Reflect.get(preview, 'blockers')).toEqual([])
			const previewId = Reflect.get(preview, 'previewId')
			expect(previewId).toBeString()
			await controller.handle({ action: 'execute', previewId })
			await controller.handle({ action: 'execute', previewId })
			let status: unknown = 'pending'
			for (let attempt = 0; attempt < 600 && status === 'pending'; attempt += 1) {
				await Bun.sleep(100)
				const response = await controller.handle({ action: 'status', previewId })
				if (typeof response !== 'object' || response === null) throw new Error('Manual status unavailable')
				const execution = Reflect.get(response, 'execution')
				if (typeof execution !== 'object' || execution === null) throw new Error('Manual execution unavailable')
				status = Reflect.get(execution, 'status')
			}
			expect(status).toBe('completed')
			expect(proxy.successfulSendRawTransactionParams).toHaveLength(1)
			const workflow = context.state.workflows.find(item => item.operationId === 'open-oracle.weth.wrap')
			expect(workflow?.status).toBe('completed')
			expect(workflow?.steps[0]?.status).toBe('confirmed')
			expect(workflow?.steps[0]?.value).toBe('73')
			expect(workflow?.operationInputs?.['amount']).toBe('73')
			expect(workflow?.inputSources?.['amount']).toBe('custom')
			expect(context.state.pendingTransactions).toEqual([])
		} finally {
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('continues execution and storage carry discovery on pruned RPC history', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy({ prunedLogStartBlock: 1n })
		const stateFile = await temporaryStateFile()
		try {
			const context = runtimeContext(settingsFor(current, proxy, stateFile.path))
			const scan = await performCanonicalScan(context.environment.settings, context.pool, context.account.address, SCAN_SEED, undefined, undefined, { clock: ANVIL_CLOCK })
			expect(scan.index?.availableStartBlock).toBe('1')
			expect(scan.index?.cursor.blockNumber).toBe(scan.anchor.blockNumber.toString())
			expect(scan.indexComplete).toBe(false)
			expect(scan.carriedDepositsComplete).toBe(true)
			expect(scan.canonicalLifecyclePresenceComplete).toBe(false)
			expect(scan.snapshot.warnings.join(' ')).toContain('unavailable for blocks 0 through 0')
			expect(scan.executionReady).toBe(true)
			const resumed = await performCanonicalScan(context.environment.settings, context.pool, context.account.address, SCAN_SEED, scan.index, scan.topologyCache, { clock: ANVIL_CLOCK })
			expect(resumed.index?.availableStartBlock).toBe('1')
			expect(resumed.indexComplete).toBe(false)
			expect(resumed.carriedDepositsComplete).toBe(true)
			expect(proxy.rawTransactions).toEqual([])
		} finally {
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('proves public and authenticated private submission methods without broadcasting a transaction', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy()
		const relay = current.createPrivateRelay()
		const stateFile = await temporaryStateFile()
		try {
			const settings = settingsFor(current, proxy, stateFile.path)
			const publicChecks = await preflightTransactionSubmissionNetwork(settings)
			expect(publicChecks).toMatchObject([{ chainId: 1, kind: 'public-rpc', status: 'healthy' }])
			expect(proxy.successfulSendRawTransactionParams).toEqual([])
			expect(proxy.rawTransactions).toEqual([])

			settings.submission = { minimumBundleRelaySuccesses: 1, mode: 'private', relayUrls: [relay.relayUrl] }
			const privateChecks = await preflightTransactionSubmissionNetwork(settings)
			expect(privateChecks).toMatchObject([{ authenticatedAddress: current.signer, chainId: 1, kind: 'private-relay', status: 'healthy' }])
			expect(relay.rawTransactions).toEqual([])
		} finally {
			relay.dispose()
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('scans and executes Zoltar, OpenOracle, Trading, and Statoblast plans as EIP-1559 transactions', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy()
		const stateFile = await temporaryStateFile()
		try {
			const settings = settingsFor(current, proxy, stateFile.path)
			const context = runtimeContext(settings)
			const { plans, scan } = await canonicalPlans(context)
			const capital = scan.snapshot.securityPoolCapital[0]
			if (capital === undefined) throw new Error('Missing native capital ledger')
			const readClient = createPublicClient({ chain: context.chain, transport: context.pool.transport })
			const wethBefore = await readClient.readContract({ abi: statoblast_WETH9_WETH9.abi, address: getAddress(WETH_ADDRESS), args: [context.account.address], functionName: 'balanceOf' })

			const completed = []
			for (const plan of plans) completed.push(await executeOperationPlan(context.environment, plan))

			const completedSteps = completed.flatMap(workflow => workflow.steps)
			expect(completedSteps).toHaveLength(5)
			expect(completedSteps.every(step => step.status === 'confirmed')).toBeTrue()
			expect(completed.every(workflow => workflow.status === 'completed')).toBeTrue()
			expect(context.state.pendingTransactions).toEqual([])
			expect(proxy.successfulSendRawTransactionParams).toHaveLength(5)
			expect(proxy.rawTransactions).toHaveLength(5)
			for (const rawTransaction of proxy.rawTransactions) {
				expect(rawTransaction.startsWith('0x02')).toBeTrue()
				expect(parseTransaction(rawTransaction).type).toBe('eip1559')
			}

			const [questionCount, wethAfter, pair, vault] = await Promise.all([
				readClient.readContract({ abi: ZoltarQuestionData_ZoltarQuestionData.abi, address: current.infra.zoltarQuestionData, functionName: 'getQuestionCount' }),
				readClient.readContract({ abi: statoblast_WETH9_WETH9.abi, address: getAddress(WETH_ADDRESS), args: [context.account.address], functionName: 'balanceOf' }),
				readClient.readContract({ abi: trading_TwoWayConstantProductFactory_TwoWayConstantProductFactory.abi, address: current.tradingFactory, args: [current.pool], functionName: 'getPair' }),
				readClient.readContract({ abi: statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger.abi, address: capital.capitalLedger, args: [context.account.address], functionName: 'ownerCollateral' }),
			])
			expect(questionCount).toBe(current.baselineQuestionCount + 1n)
			expect(wethAfter).toBeGreaterThan(wethBefore)
			expect(pair).not.toBe(zeroAddress)
			expect(vault[0]).toBeGreaterThan(0n)
		} finally {
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('recovers an included Statoblast deposit after a lost submission acknowledgement without replaying it', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy({ lostAcknowledgementOrdinal: 2 })
		const stateFile = await temporaryStateFile()
		try {
			const settings = settingsFor(current, proxy, stateFile.path)
			const context = runtimeContext(settings)
			const { scan } = await canonicalPlans(context)
			const plan = requiredPlan(scan.evaluations, 'statoblast.capital.deposit')
			expect(plan.steps.map(step => step.id)).toEqual(['approve-capital-rep', 'deposit-capital'])

			await expect(executeOperationPlan(context.environment, plan)).rejects.toBeInstanceOf(TransactionAwaitingRecovery)
			expect(proxy.rawTransactions).toHaveLength(2)
			expect(context.state.pendingTransactions).toHaveLength(1)

			const reloaded = await loadRuntimeState(stateFile.path, false, context.account.address, settings.network.chainId)
			const recoveryEnvironment: ExecutionEnvironment = { ...context.environment, state: reloaded }
			await expect(recoverPendingTransactions(recoveryEnvironment, { resubmit: true })).resolves.toBeTrue()

			expect(proxy.rawTransactions).toHaveLength(2)
			expect(proxy.successfulSendRawTransactionParams).toHaveLength(2)
			expect(reloaded.pendingTransactions).toEqual([])
			expect(reloaded.workflows).toHaveLength(1)
			const workflow = reloaded.workflows[0]
			if (workflow === undefined) throw new Error('Recovered workflow was not persisted')
			expect(workflow.steps.map(step => step.status)).toEqual(['confirmed', 'confirmed'])
			expect(workflow.status).toBe('completed')
		} finally {
			proxy.dispose()
			await stateFile.dispose()
		}
	})

	test('rescans between dependent Zoltar, OpenOracle, Statoblast, and Trading state transitions', async () => {
		const current = requiredFixture()
		await current.restoreBaseline()
		const proxy = current.createRpcProxy()
		const relay = current.createPrivateRelay()
		const stateFile = await temporaryStateFile()
		try {
			const settings = settingsFor(current, proxy, stateFile.path)
			settings.submission = { minimumBundleRelaySuccesses: 1, mode: 'private', relayUrls: [relay.relayUrl] }
			const context = runtimeContext(settings)
			let scan = await canonicalRescan(context)
			const execute = async (id: string) => {
				const result = await executeCanonicalOperation(context, scan, id)
				scan = result.scan
				return result
			}

			await execute('zoltar.question.create-categorical')
			expect(scan.snapshot.questions).toHaveLength(Number(current.baselineQuestionCount) + 1)

			await execute('open-oracle.weth.wrap')
			const deposit = await execute('open-oracle.deposit')
			const creditToken = deposit.plan.metadata['token']
			if (typeof creditToken !== 'string') throw new Error('OpenOracle deposit did not identify its credited token')
			const depositedCredit = scan.snapshot.wallet.tokens.find(token => token.address.toLowerCase() === creditToken.toLowerCase())?.openOracleCredit
			expect(BigInt(depositedCredit ?? '0')).toBeGreaterThan(1n)

			await execute('open-oracle.withdraw')
			const withdrawnCredit = scan.snapshot.wallet.tokens.find(token => token.address.toLowerCase() === creditToken.toLowerCase())?.openOracleCredit
			expect(withdrawnCredit).toBe('1')

			await execute('statoblast.capital.deposit')
			const depositedCapital = scan.snapshot.securityPoolCapital.find(capital => capital.owner.toLowerCase() === context.account.address.toLowerCase())
			if (depositedCapital === undefined) throw new Error('Deposit did not expose owner capital')
			expect(BigInt(depositedCapital.principalAttoRep)).toBeGreaterThan(0n)
			expect(BigInt(depositedCapital.commitmentAttoEth)).toBe(0n)
			await execute('statoblast.capital.set-commitment')
			const purchaseWrap = requiredPlan(evaluateOperationCatalog(scan.snapshot, { ...planningOptions(settings, SCAN_SEED), operationInputs: { amount: (ONE_TOKEN / 100n).toString() } }), 'open-oracle.weth.wrap')
			expect((await executeOperationPlan(context.environment, purchaseWrap)).status).toBe('completed')
			scan = await canonicalRescan(context, scan)
			await execute('statoblast.complete-set.create')
			const mintedShares = scan.snapshot.wallet.shares.find(shares => shares.universeId === '0')
			expect(BigInt(mintedShares?.invalid ?? '0')).toBeGreaterThan(0n)
			expect(BigInt(mintedShares?.yes ?? '0')).toBeGreaterThan(0n)
			expect(BigInt(mintedShares?.no ?? '0')).toBeGreaterThan(0n)

			// Cross a fee-clock second even when the host runs the whole operation within one tick.
			context.environment.beforeBroadcast = async () => {
				const readClient = createPublicClient({ chain: context.chain, transport: context.pool.transport })
				const block = await readClient.getBlock()
				await current.node.anvilWindowEthereum.requestRaw({ method: 'evm_setNextBlockTimestamp', params: [`0x${(block.timestamp + 1n).toString(16)}`] })
			}
			await execute('statoblast.complete-set.redeem')
			context.environment.beforeBroadcast = undefined
			const redeemedShares = scan.snapshot.wallet.shares.find(shares => shares.universeId === '0')
			expect(redeemedShares).toMatchObject({ invalid: '0', no: '0', yes: '0' })

			await execute('trading.pair.create')
			const uninitializedPair = scan.snapshot.pairs.find(pair => pair.pool.toLowerCase() === current.pool.toLowerCase())
			expect(uninitializedPair?.status).toBe(5)

			await execute('trading.pair.initialize-eth')
			const initializedPair = scan.snapshot.pairs.find(pair => pair.pool.toLowerCase() === current.pool.toLowerCase())
			expect(initializedPair?.status).toBe(0)
			expect(BigInt(initializedPair?.totalSupply ?? '0')).toBeGreaterThan(0n)
			expect(BigInt(initializedPair?.walletLiquidity ?? '0')).toBeGreaterThan(0n)

			const liquidityBeforeAdd = BigInt(initializedPair?.walletLiquidity ?? '0')
			await execute('trading.liquidity.add-eth')
			const pairAfterAdd = scan.snapshot.pairs.find(pair => pair.pool.toLowerCase() === current.pool.toLowerCase())
			expect(BigInt(pairAfterAdd?.walletLiquidity ?? '0')).toBeGreaterThan(liquidityBeforeAdd)

			expect(context.state.pendingTransactions).toEqual([])
			expect(proxy.rawTransactions).toEqual([])
			expect(relay.rawTransactions).toHaveLength(15)
			expect(relay.rawTransactions.every(rawTransaction => parseTransaction(rawTransaction).type === 'eip1559')).toBeTrue()
		} finally {
			relay.dispose()
			proxy.dispose()
			await stateFile.dispose()
		}
	})
})
