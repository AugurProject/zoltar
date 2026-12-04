import { auctionFixture, readyChildFixture } from '../support/security-pool-fixtures.ts'
import { describe, expect, test } from 'bun:test'
import { decodeFunctionData, encodeAbiParameters } from '@zoltar/bot-shared/ethereum'
import { sharedPoolPriceFeedAbi, erc1155Abi, genesisReputationTokenAbi, escalationGameAbi } from '@zoltar/bot-shared/contracts/abi'
import { stepReceiptEvidenceDisposition } from '../../src/execution/receipt-validation.ts'
import { CARRY_STORAGE_MAXIMUM_WITHDRAWALS } from '../../src/monitoring/carry-proof-storage.ts'
import { canonicalLifecyclePresence, CHAOS_OPERATION_CATALOG, evaluateOperationCatalog, reevaluateOperationContinuation } from '../../src/operations/catalog.ts'
import { eligibleOperationPlans, urgentOperationPlans } from '../support/operation-plans.ts'
import { validForkOutcomeRoutes } from '../../src/operations/fork-outcomes.ts'
import type { OperationPlan } from '../../src/operations/types.ts'
import { address, hash, snapshotFixture } from './fixture.ts'

const permissiveOptions = {
	allowHighRisk: true,
	allowIrreversibleOperations: true,
	immutableTopologyCapacity: {
		maxPools: 100,
		maxQuestions: 100,
		maxUniverses: 100,
		maximumAggregateItems: 10_000,
	},
	maximumBlockIntervalSeconds: 15,
	maxEthSpendAttoEth: (10n ** 15n).toString(),
	maxRepSpendAttoRep: (10n ** 15n).toString(),
	minimumEthReserveAttoEth: (10n ** 16n).toString(),
	minimumRepReserveAttoRep: (10n ** 18n).toString(),
	seed: 0x1234_5678,
} as const

describe('chaos operation catalog', () => {
	test('has stable unique identifiers and covers every ecosystem', () => {
		const ids = CHAOS_OPERATION_CATALOG.map(operation => operation.id)
		expect(new Set(ids).size).toBe(ids.length)
		expect(ids.length).toBeGreaterThanOrEqual(60)
		expect(new Set(CHAOS_OPERATION_CATALOG.map(operation => operation.ecosystem))).toEqual(new Set(['zoltar', 'statoblast', 'open-oracle', 'trading']))
		for (const definition of CHAOS_OPERATION_CATALOG) {
			expect(definition.discoveryInputs.length).toBeGreaterThan(0)
			expect(definition.description.length).toBeGreaterThan(20)
			if (definition.classification === 'lifecycle-obligation') {
				expect(definition.buildLifecyclePlans, definition.id).toBeFunction()
				expect(definition.enumerateLifecycleObstructingPresence, definition.id).toBeFunction()
				expect(definition.enumerateLifecyclePresence, definition.id).toBeFunction()
			}
		}
	})

	test('evaluates anchored candidates into JSON-safe calldata plans', () => {
		const evaluated = evaluateOperationCatalog(snapshotFixture(), permissiveOptions)
		const plans = evaluated.flatMap(operation => (operation.plan === undefined ? [] : [operation.plan]))
		expect(plans.map(plan => plan.definitionId)).toContain('statoblast.escalation.deposit-wallet-rep')
		expect(plans.length).toBeGreaterThan(10)
		for (const plan of plans) {
			expect(plan.createdAtBlock).toBe('100')
			expect(plan.steps.length).toBeGreaterThan(0)
			for (const step of plan.steps) {
				expect(step.data.startsWith('0x')).toBe(true)
				expect(step.evidence.length).toBeGreaterThan(0)
				expect(
					step.evidence.some(evidence => evidence.kind !== 'receipt-success'),
					`${plan.definitionId}:${step.id}`,
				).toBe(true)
				for (const debit of step.walletAssetDebits) {
					expect(BigInt(debit.amount)).toBeGreaterThan(0n)
					if (debit.kind === 'native') {
						if (step.value === undefined) throw new Error(`${plan.definitionId}:${step.id} declares native debit without value`)
						expect(debit.amount).toBe(step.value)
					}
				}
			}
		}
		expect(() => JSON.stringify(evaluated)).not.toThrow()
	})

	test('is deterministic for a seed and changes bounded random plans for another seed', () => {
		const snapshot = snapshotFixture()
		const first = eligibleOperationPlans(snapshot, permissiveOptions)
		const repeated = eligibleOperationPlans(snapshot, permissiveOptions)
		const changed = eligibleOperationPlans(snapshot, { ...permissiveOptions, seed: permissiveOptions.seed + 1 })
		expect(repeated).toEqual(first)
		expect(changed).not.toEqual(first)
	})

	test('enumerates every durable report and auction identity independently of selection seed', () => {
		const snapshot = snapshotFixture()
		const report = {
			currentAmount1: '1000',
			currentAmount2: '1000',
			currentReporter: address(31),
			disputeAfterTimestamp: '2',
			disputeBeforeTimestamp: '3',
			disputeDelay: '1',
			escalationHalt: '100000',
			flags: 7,
			game: { callbackContract: address(0), callbackGasLimit: 0, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
			helper: { blockNumber: '1', blockTimestamp: '1', creator: snapshot.wallet.address },
			multiplier: 140,
			openOracle: snapshot.deployments.openOracle,
			reportId: '1',
			reportTimestamp: '1',
			settlementTime: '2',
			settlementTimestamp: '0',
			stateHash: hash(41),
			token1: snapshot.deployments.weth,
			token2: snapshot.pools[0]?.repToken ?? address(12),
		}
		snapshot.reports = [report, { ...report, reportId: '2', stateHash: hash(42) }]
		snapshot.auctions = [41, 42].map(index => ({
			...auctionFixture(),
			address: address(index),
			bids: [],
			endTime: '1',
			finalized: true,
			refundableBidIds: ['1'],
			pool: snapshot.pools[0]?.address ?? address(11),
		}))
		const identities = (seed: number) =>
			urgentOperationPlans(snapshot, { ...permissiveOptions, seed })
				.filter(plan => plan.definitionId === 'open-oracle.settle' || plan.definitionId === 'statoblast.auction.settle-bids')
				.map(plan => `${plan.definitionId}:${plan.metadata['reportId'] ?? plan.metadata['auction']}`)
				.sort()
		const expected = ['open-oracle.settle:1', 'open-oracle.settle:2', `statoblast.auction.settle-bids:${address(41)}`, `statoblast.auction.settle-bids:${address(42)}`].sort()
		expect(identities(1)).toEqual(expected)
		expect(identities(0xffff_fffe)).toEqual(expected)
		const auctionPlanIds = (seed: number) =>
			urgentOperationPlans(snapshot, { ...permissiveOptions, seed })
				.filter(plan => plan.definitionId === 'statoblast.auction.settle-bids')
				.map(plan => [String(plan.metadata['auction']), plan.id] as const)
				.sort(([left], [right]) => left.localeCompare(right))
		const firstAuctionIds = auctionPlanIds(1)
		expect(firstAuctionIds).toHaveLength(2)
		expect(new Set(firstAuctionIds.map(([, planId]) => planId)).size).toBe(2)
		expect(auctionPlanIds(0xffff_fffe)).toEqual(firstAuctionIds)

		const secondReport = urgentOperationPlans(snapshot, { ...permissiveOptions, seed: 1 }).find(plan => plan.definitionId === 'open-oracle.settle' && plan.metadata['reportId'] === '2')
		if (secondReport === undefined) throw new Error('Expected the second report lifecycle instance')
		snapshot.reports = snapshot.reports.filter(candidate => candidate.reportId !== '1')
		expect(reevaluateOperationContinuation(snapshot, secondReport, permissiveOptions).plan?.metadata['reportId']).toBe('2')
	})

	test('enumerates lifecycle candidates with linear indexed work', () => {
		const snapshot = snapshotFixture()
		const base = {
			currentAmount1: '1000',
			currentAmount2: '1000',
			currentReporter: address(31),
			disputeDelay: '1',
			escalationHalt: '100000',
			flags: 7,
			game: { callbackContract: address(0), callbackGasLimit: 0, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
			helper: { blockNumber: '1', blockTimestamp: '1', creator: snapshot.wallet.address },
			multiplier: 140,
			openOracle: snapshot.deployments.openOracle,
			reportTimestamp: '1',
			settlementTime: '2',
			settlementTimestamp: '0',
			token1: snapshot.deployments.weth,
			token2: snapshot.pools[0]?.repToken ?? address(12),
		}
		let indexedReads = 0
		const reports = Array.from({ length: 1000 }, (_, index) => ({ ...base, reportId: (index + 1).toString(), stateHash: hash(index + 1) }))
		snapshot.reports = new Proxy(reports, {
			get(target, property, receiver) {
				if (typeof property === 'string' && /^\d+$/.test(property)) indexedReads += 1
				return Reflect.get(target, property, receiver)
			},
		})
		const definition = CHAOS_OPERATION_CATALOG.find(candidate => candidate.id === 'open-oracle.settle')
		if (definition?.buildLifecyclePlans === undefined) throw new Error('Settle enumerator missing')
		const plans = definition.buildLifecyclePlans(snapshot, permissiveOptions)
		expect(plans).toHaveLength(1000)
		expect(indexedReads).toBeLessThanOrEqual(1000)
	})

	test('keeps disputes out of lifecycle presence when policy or funding blocks random work', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		pool.pendingReportId = '42'
		pool.reportEscrows = { '42': address(87) }
		snapshot.reports = [
			{
				currentAmount1: '1000',
				currentAmount2: '1000',
				currentReporter: pool.coordinator,
				disputeDelay: '60',
				escalationHalt: '100000',
				flags: 7,
				game: { callbackContract: address(87), callbackGasLimit: 500000, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
				helper: { blockNumber: '99', blockTimestamp: '1999999500', creator: address(87) },
				multiplier: 140,
				openOracle: snapshot.deployments.openOracle,
				reportId: '42',
				reportTimestamp: '1999999500',
				settlementTime: '2500',
				settlementTimestamp: '0',
				stateHash: hash(42),
				token1: snapshot.deployments.weth,
				token2: pool.repToken,
			},
		]
		for (const token of snapshot.wallet.tokens) token.balance = '0'
		const restrictive = { ...permissiveOptions, allowHighRisk: false, allowIrreversibleOperations: false, maxEthSpendAttoEth: 0n.toString(), maxRepSpendAttoRep: 0n.toString() }
		expect(urgentOperationPlans(snapshot, restrictive).find(plan => plan.definitionId === 'open-oracle.dispute')).toBeUndefined()
		expect(canonicalLifecyclePresence(snapshot, restrictive).some(presence => presence.definitionId === 'open-oracle.dispute')).toBe(false)
	})

	test('excludes untrusted and excessive-callback reports from lifecycle presence', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		pool.pendingReportId = '42'
		pool.reportEscrows = { '42': address(87) }
		const candidate = {
			currentAmount1: '1000',
			currentAmount2: '1000',
			currentReporter: pool.coordinator,
			disputeDelay: '1',
			escalationHalt: '100000',
			flags: 7,
			game: { callbackContract: address(87), callbackGasLimit: 8_000_001, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
			helper: { blockNumber: '1', blockTimestamp: '1', creator: address(87) },
			multiplier: 140,
			openOracle: snapshot.deployments.openOracle,
			reportId: '42',
			reportTimestamp: '1',
			settlementTime: '2',
			settlementTimestamp: '0',
			stateHash: hash(42),
			token1: snapshot.deployments.weth,
			token2: pool.repToken,
		}
		snapshot.reports = [candidate]
		expect(canonicalLifecyclePresence(snapshot, permissiveOptions).some(presence => presence.definitionId.startsWith('open-oracle.'))).toBe(false)
		candidate.game.callbackGasLimit = 8_000_000
		expect(canonicalLifecyclePresence(snapshot, permissiveOptions)).toContainEqual({ blocksNovelty: true, definitionId: 'open-oracle.settle', ecosystem: 'open-oracle', metadata: { deadlineBlock: '0', reportId: '42', selfDispute: false, stateHash: hash(42) } })
		candidate.token2 = address(99)
		expect(canonicalLifecyclePresence(snapshot, permissiveOptions).some(presence => presence.definitionId.startsWith('open-oracle.'))).toBe(false)
	})

	test('does not create another signer report while one remains unresolved', () => {
		const snapshot = snapshotFixture()
		const rep = snapshot.universes[0]?.repToken
		if (rep === undefined) throw new Error('REP fixture missing')
		snapshot.reports = [
			{
				currentAmount1: '1000',
				currentAmount2: '1000',
				currentReporter: snapshot.wallet.address,
				disputeDelay: '1',
				escalationHalt: '100000',
				flags: 7,
				game: { callbackContract: address(0), callbackGasLimit: 0, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
				helper: { blockNumber: '100', blockTimestamp: '2000000000', creator: snapshot.wallet.address },
				multiplier: 140,
				openOracle: snapshot.deployments.openOracle,
				reportId: '9',
				reportTimestamp: '2000000000',
				settlementTime: '900',
				settlementTimestamp: '0',
				stateHash: hash(9),
				token1: snapshot.deployments.weth,
				token2: rep,
			},
		]
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(plan => plan.definitionId === 'open-oracle.report')).toBeUndefined()
	})

	test('persists the planning seed and rebuilds a durable workflow with that seed', () => {
		const snapshot = snapshotFixture()
		const plan = eligibleOperationPlans(snapshot, permissiveOptions)[0]
		if (plan === undefined) throw new Error('Expected at least one eligible plan')
		expect(plan.planningSeed).toBe(permissiveOptions.seed)
		const rebuilt = reevaluateOperationContinuation(snapshot, plan, {
			allowHighRisk: permissiveOptions.allowHighRisk,
			allowIrreversibleOperations: permissiveOptions.allowIrreversibleOperations,
			immutableTopologyCapacity: permissiveOptions.immutableTopologyCapacity,
			maximumBlockIntervalSeconds: permissiveOptions.maximumBlockIntervalSeconds,
			maxEthSpendAttoEth: permissiveOptions.maxEthSpendAttoEth,
			maxRepSpendAttoRep: permissiveOptions.maxRepSpendAttoRep,
			minimumEthReserveAttoEth: permissiveOptions.minimumEthReserveAttoEth,
			minimumRepReserveAttoRep: permissiveOptions.minimumRepReserveAttoRep,
		})
		expect(rebuilt.plan).toEqual(plan)
	})

	test('an unforked child universe is fork-eligible immediately and skips child REP approvals', () => {
		const snapshot = snapshotFixture()
		const universe = snapshot.universes[0]
		if (universe === undefined) throw new Error('Missing universe fixture')
		universe.id = '7'
		universe.parentUniverseId = '0'
		universe.forkingOutcomeIndex = '1'
		universe.forkThresholdAttoRep = '1000'
		const fork = CHAOS_OPERATION_CATALOG.find(operation => operation.id === 'zoltar.universe.fork')
		if (fork === undefined) throw new Error('Missing fork operation')
		const plan = fork.buildPlan(snapshot, permissiveOptions)
		expect(plan?.steps.map(step => step.id)).toEqual(['fork-universe'])
		if (plan === undefined) throw new Error('Missing child fork plan')
		const continuation = fork.buildContinuationPlan?.(snapshot, permissiveOptions, { previousPlan: { ...plan, planningSeed: permissiveOptions.seed }, confirmedStepIds: [] })
		expect(continuation?.steps.map(step => step.id)).toEqual(['fork-universe'])
		universe.forkTime = snapshot.anchor.timestamp
		expect(fork.buildContinuationPlan?.(snapshot, permissiveOptions, { previousPlan: { ...plan, planningSeed: permissiveOptions.seed }, confirmedStepIds: [] })).toBeUndefined()
	})

	test('continues the exact selectable instance after candidate removal and prerequisite confirmation', () => {
		const snapshot = snapshotFixture()
		const universe = snapshot.universes[0]
		const firstQuestion = snapshot.questions[0]
		const rep = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === universe?.repToken.toLowerCase())
		if (universe === undefined || firstQuestion === undefined || rep === undefined) throw new Error('Zoltar fork fixture missing')
		universe.forkThresholdAttoRep = '1000'
		snapshot.questions.push({ ...firstQuestion, id: '78' })
		const options = { ...permissiveOptions, maxRepSpendAttoRep: 1_000_000n.toString() }
		let plan: OperationPlan | undefined
		for (let block = 100; block < 132; block += 1) {
			snapshot.anchor = { ...snapshot.anchor, blockHash: hash(block), blockNumber: block.toString() }
			const candidate = eligibleOperationPlans(snapshot, options).find(value => value.definitionId === 'zoltar.universe.fork' && value.metadata['questionId'] === '78')
			if (candidate !== undefined) {
				plan = candidate
				break
			}
		}
		if (plan === undefined) throw new Error('Could not select the second fork candidate')
		expect(plan.steps).toHaveLength(2)
		snapshot.questions = snapshot.questions.filter(question => question.id !== firstQuestion.id)
		rep.allowances[snapshot.deployments.zoltar] = universe.forkThresholdAttoRep
		const continuationBlock = Number(BigInt(snapshot.anchor.blockNumber) + 100n)
		snapshot.anchor = { ...snapshot.anchor, blockHash: hash(continuationBlock), blockNumber: continuationBlock.toString(), timestamp: (BigInt(snapshot.anchor.timestamp) + 1n).toString() }
		const rebuilt = reevaluateOperationContinuation(
			snapshot,
			plan,
			{
				allowHighRisk: options.allowHighRisk,
				allowIrreversibleOperations: options.allowIrreversibleOperations,
				maximumBlockIntervalSeconds: options.maximumBlockIntervalSeconds,
				maxEthSpendAttoEth: options.maxEthSpendAttoEth,
				maxRepSpendAttoRep: options.maxRepSpendAttoRep,
				minimumEthReserveAttoEth: options.minimumEthReserveAttoEth,
				minimumRepReserveAttoRep: options.minimumRepReserveAttoRep,
			},
			{ confirmedStepIds: ['approve-rep'] },
		)
		expect(rebuilt.plan?.metadata).toEqual(plan.metadata)
		expect(rebuilt.plan?.steps).toHaveLength(1)
		expect(rebuilt.plan?.createdAtBlock).toBe(continuationBlock.toString())
	})

	test('continues the exact OpenOracle dispute report after an approval and candidate reordering', () => {
		const snapshot = snapshotFixture()
		const firstPool = snapshot.pools[0]
		if (firstPool === undefined) throw new Error('OpenOracle dispute fixture is missing its first pool')
		firstPool.pendingReportId = '41'
		firstPool.reportEscrows = { '41': address(87) }
		const secondCoordinator = address(91)
		snapshot.pools.push({ ...firstPool, address: address(90), coordinator: secondCoordinator, priceFeed: address(81), pendingReportId: '42', reportEscrows: { '42': address(88) } })
		const report = {
			currentAmount1: '1000',
			currentAmount2: '1000',
			currentReporter: address(31),
			disputeDelay: '60',
			escalationHalt: '100000',
			flags: 7,
			game: { callbackContract: address(87), callbackGasLimit: 500000, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
			helper: { blockNumber: '99', blockTimestamp: '1999999880', creator: address(87) },
			multiplier: 140,
			openOracle: snapshot.deployments.openOracle,
			reportId: '41',
			reportTimestamp: '1999999880',
			settlementTime: '480',
			settlementTimestamp: '0',
			stateHash: hash(41),
			token1: snapshot.deployments.weth,
			token2: firstPool.repToken,
		}
		snapshot.reports = [report]
		const options = { ...permissiveOptions, seed: 1 }
		const original = eligibleOperationPlans(snapshot, options).find(plan => plan.definitionId === 'open-oracle.dispute')
		if (original === undefined) throw new Error('Expected an OpenOracle dispute plan')
		const confirmedApproval = original.steps[0]
		if (confirmedApproval === undefined || !confirmedApproval.id.startsWith('approve-')) throw new Error('Expected a dispute approval prerequisite')
		const allowanceEvidence = confirmedApproval.evidence.find(evidence => evidence.kind === 'storage-postcondition' && evidence.functionName === 'allowance')
		if (allowanceEvidence?.kind !== 'storage-postcondition' || typeof allowanceEvidence.expected !== 'string') throw new Error('Expected approval allowance evidence')
		const approvedToken = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === confirmedApproval.to.toLowerCase())
		if (approvedToken === undefined) throw new Error('Expected approved token inventory')
		approvedToken.allowances[snapshot.deployments.openOracle] = allowanceEvidence.expected

		const competingReport = {
			...report,
			game: { ...report.game, callbackContract: address(88) },
			helper: { ...report.helper, creator: address(88) },
			reportId: '42',
			stateHash: hash(42),
		}
		snapshot.reports = [competingReport, report]
		const rebuilt = reevaluateOperationContinuation(snapshot, original, options)
		expect(rebuilt.plan?.metadata).toMatchObject({ reportId: '41', stateHash: hash(41) })
		expect(rebuilt.plan?.steps.some(step => step.id === confirmedApproval.id)).toBe(false)

		report.stateHash = hash(43)
		expect(reevaluateOperationContinuation(snapshot, original, options).plan).toBeUndefined()
	})

	test('continues the exact trading swap direction after approval and opposite inventory appears', () => {
		const snapshot = snapshotFixture()
		const pair = snapshot.pairs[0]
		const question = snapshot.questions[0]
		const shares = snapshot.wallet.shares[0]
		if (pair === undefined || question === undefined || shares === undefined) throw new Error('Trading swap fixture is incomplete')
		question.endTime = (BigInt(snapshot.anchor.timestamp) + 3_600n).toString()
		shares.no = '0'
		const options = { ...permissiveOptions, seed: 2 }
		const original = eligibleOperationPlans(snapshot, options).find(plan => plan.definitionId === 'trading.swap.exact-input')
		if (original === undefined) throw new Error('Expected an exact-input swap plan')
		expect(original.metadata).toMatchObject({ direction: 'YES-to-NO', pair: pair.address })
		const confirmedApproval = original.steps[0]
		if (confirmedApproval === undefined || !confirmedApproval.id.startsWith('approve-shares-')) throw new Error('Expected a share approval prerequisite')
		shares.isApprovedForAll[pair.address] = true
		shares.no = shares.yes

		const rebuilt = reevaluateOperationContinuation(snapshot, original, options)
		expect(rebuilt.plan?.metadata).toMatchObject({ direction: 'YES-to-NO', pair: pair.address })
		expect(rebuilt.plan?.steps.some(step => step.id === confirmedApproval.id)).toBe(false)

		shares.yes = '0'
		expect(reevaluateOperationContinuation(snapshot, original, options).plan).toBeUndefined()
	})

	test('continues the exact approval-free position-exit route after opposite inventory appears', () => {
		const snapshot = snapshotFixture()
		const pair = snapshot.pairs[0]
		const pool = snapshot.pools[0]
		const question = snapshot.questions[0]
		const shares = snapshot.wallet.shares[0]
		if (pair === undefined || pool === undefined || question === undefined || shares === undefined) throw new Error('Position-exit fixture is incomplete')
		pool.shareTokenSupplyAttoShares = (10n ** 18n).toString()
		question.endTime = (BigInt(snapshot.anchor.timestamp) + 3_600n).toString()
		shares.no = '0'
		const options = { ...permissiveOptions, seed: 1 }
		const original = eligibleOperationPlans(snapshot, options).find(plan => plan.definitionId === 'trading.position.exit')
		if (original === undefined) throw new Error('Expected a position-exit plan')
		const originalAction = original.steps.at(-1)
		if (originalAction === undefined || original.steps.length !== 1) throw new Error('Expected one approval-free position-exit action')
		expect(decodeFunctionData({ abi: erc1155Abi, data: originalAction.data }).args[2]).toEqual([0n, 1n])
		shares.no = shares.yes

		const rebuilt = reevaluateOperationContinuation(snapshot, original, options)
		const rebuiltAction = rebuilt.plan?.steps.at(-1)
		if (rebuiltAction === undefined) throw new Error('Expected an exact position-exit continuation')
		expect(decodeFunctionData({ abi: erc1155Abi, data: rebuiltAction.data }).args[2]).toEqual([0n, 1n])
		expect(rebuilt.plan?.metadata).toMatchObject({ longOutcome: 1, pair: pair.address })

		shares.yes = '0'
		expect(reevaluateOperationContinuation(snapshot, original, options).plan).toBeUndefined()
	})

	test('gates high-risk and irreversible definitions independently', () => {
		const evaluated = evaluateOperationCatalog(snapshotFixture(), { maximumBlockIntervalSeconds: 15, seed: 1 })
		expect(evaluated.find(operation => operation.definition.id === 'open-oracle.report')?.eligibility.blockers).toContain('High-risk operations are disabled')
		expect(evaluated.find(operation => operation.definition.id === 'zoltar.universe.fork')?.eligibility.blockers).toContain('Irreversible operations are disabled')
	})

	test('binds OpenOracle credit withdrawal to a decrement-capable private next block', () => {
		const snapshot = snapshotFixture()
		const token = snapshot.wallet.tokens[0]
		if (token === undefined) throw new Error('Fixture token missing')
		token.openOracleCredit = '1001'
		const plan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.withdraw')
		const evidence = plan?.steps[0]?.evidence[0]
		expect(evidence?.kind).toBe('storage-postcondition')
		if (evidence?.kind !== 'storage-postcondition') throw new Error('Expected storage postcondition')
		expect(evidence.abi).toContain('tokenHolder')
		expect(evidence.args).toEqual([snapshot.wallet.address, token.address])
		expect(evidence.expected).toBe('1')
		expect(evidence.relation).toBe('at-least')
		expect(plan?.lastValidBlockNumber).toBe('101')
		expect(plan?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ emitter: token.address, equals: '1000', field: 'value', indexed: { from: snapshot.deployments.openOracle, to: snapshot.wallet.address }, kind: 'decoded-event-field', signature: 'Transfer(address,address,uint256)' }))
		expect(plan?.steps[0]?.preflightCalls).toEqual([
			expect.objectContaining({
				caller: snapshot.wallet.address,
				expectedResult: encodeAbiParameters([{ type: 'uint256' }], [1000n]),
				label: 'Prove the fixed OpenOracle withdrawal still debits its full amount',
			}),
		])
		const step = plan?.steps[0]
		if (step === undefined) throw new Error('Withdrawal step missing')
		expect(() => stepReceiptEvidenceDisposition(step, { blockHash: hash(101), blockNumber: 101n, logs: [], status: 'success', transactionHash: hash(102) }, { storage: [{ after: '1', before: '1', evidence }] })).toThrow('Transfer(address,address,uint256)')
	})

	test('excludes native deposits, withdrawals, and pushes while retaining WETH and REP deposits', () => {
		const snapshot = snapshotFixture()
		for (const token of snapshot.wallet.tokens) {
			token.balance = '0'
			token.openOracleCredit = '1'
		}
		expect(BigInt(snapshot.wallet.ethBalanceAttoEth)).toBeGreaterThan(BigInt(permissiveOptions.minimumEthReserveAttoEth))
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.deposit')).toBeUndefined()

		const weth = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === snapshot.deployments.weth.toLowerCase())
		const repAddress = snapshot.universes[0]?.repToken
		const rep = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === repAddress?.toLowerCase())
		if (weth === undefined || rep === undefined) throw new Error('WETH/REP inventory missing')
		weth.balance = '1000000000000000000'
		const wethDeposit = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.deposit')
		expect(wethDeposit?.metadata['token']).toBe(snapshot.deployments.weth)
		expect(wethDeposit?.steps.at(-1)?.value).toBeUndefined()

		weth.balance = '0'
		rep.balance = '10000000000000000000'
		const repDeposit = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.deposit')
		expect(repDeposit?.metadata['token']).toBe(rep.address)
		expect(repDeposit?.steps.at(-1)?.value).toBeUndefined()

		snapshot.wallet.openOracleEthCredit = '1001'
		const withdrawal = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.withdraw')
		expect(withdrawal).toBeUndefined()
		const nativePush = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.push-or-credit')
		expect(nativePush).toBeUndefined()

		snapshot.wallet.openOracleEthCredit = '1'
		weth.openOracleCredit = '1001'
		const push = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.push-or-credit')
		expect(push?.metadata).toMatchObject({ amount: '1000', token: snapshot.deployments.weth })
		expect(push?.steps[0]?.evidence[0]).toMatchObject({ functionName: 'tokenHolder', relation: 'at-least' })
		expect(push?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ emitter: snapshot.deployments.weth, equals: '1000', field: 'value', indexed: { from: snapshot.deployments.openOracle, to: snapshot.wallet.address }, kind: 'decoded-event-field' }))
	})

	test('skips ordinary losing deposits and requires terminal evidence for continuation losses and winners', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Fixture pool missing')
		pool.questionOutcome = 1
		const deposit = {
			amountAttoRep: 1_000n.toString(),
			claimed: false,
			depositIndex: '2',
			escalationGame: pool.escalationGame,
			outcome: 2,
			parentDepositIndex: '2',
			pool: pool.address,
			vault: snapshot.wallet.address,
		}
		snapshot.escalationDeposits = [deposit]
		expect(urgentOperationPlans(snapshot, permissiveOptions).some(candidate => candidate.definitionId === 'statoblast.escalation.withdraw')).toBe(false)
		pool.escalationForkContinuation = true
		const losing = urgentOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.escalation.withdraw')
		expect(losing?.steps[0]?.evidence[0]).toMatchObject({ signature: 'CarryDepositConsumed(uint256,uint256,address,uint8,uint256,uint8,uint256,bytes32)' })

		deposit.outcome = 1
		const winning = urgentOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.escalation.withdraw')
		expect(winning?.steps[0]?.evidence[0]).toMatchObject({ signature: 'ClaimDeposit(address,uint8,uint256,uint256,uint256,uint256,bool)' })
	})

	test('initial reporting debits exact wallet REP through the question host', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Missing question')
		pool.escalationGame = address(0)
		pool.initialEscalationGameDepositAttoRep = '1000'
		const deposit = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.escalation.deposit')
		expect(deposit?.steps.at(-1)?.walletAssetDebits).toEqual([{ amount: '1000', asset: pool.repToken, category: 'rep', kind: 'erc20' }])
	})

	test('plans a distinct exact wallet-funded escalation deposit with canonical evidence', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Fixture pool missing')
		const plan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.escalation.deposit-wallet-rep')
		if (plan === undefined) throw new Error('Direct escalation deposit fixture is unavailable')
		const approval = plan.steps[0]
		const action = plan.steps[1]
		const outcome = plan.metadata['outcome']
		if (approval === undefined || action === undefined || typeof outcome !== 'number') throw new Error('Direct escalation workflow is incomplete')

		expect(decodeFunctionData({ abi: genesisReputationTokenAbi, data: approval.data })).toMatchObject({ args: [pool.escalationGame, 1000n], functionName: 'approve' })
		expect(decodeFunctionData({ abi: escalationGameAbi, data: action.data })).toMatchObject({ args: [BigInt(outcome), 1000n], functionName: 'depositRepOnOutcome' })
		expect(action.walletAssetDebits).toEqual([{ amount: '1000', asset: pool.repToken, category: 'rep', kind: 'erc20' }])
		expect(action.preflightCalls).toEqual([expect.objectContaining({ caller: snapshot.wallet.address, expectedResult: '0x', to: pool.escalationGame })])
		expect(action.evidence).toContainEqual(expect.objectContaining({ emitter: pool.escalationGame, equals: '1000', field: 'amountAttoRep', indexed: expect.objectContaining({ depositor: snapshot.wallet.address }), signature: 'DepositOnOutcome(address,uint8,uint256,uint256,uint256,uint256,uint256)' }))
		expect(action.evidence).toContainEqual(expect.objectContaining({ emitter: pool.escalationGame, equals: '1000', field: 'cumulativeRepAmountAttoRep', signature: 'LocalDepositAppended(uint256,uint8,address,uint256,uint256,uint256)' }))
		expect(action.evidence).toContainEqual(expect.objectContaining({ emitter: pool.repToken, equals: '1000', field: 'value', indexed: { from: snapshot.wallet.address, to: pool.escalationGame }, signature: 'Transfer(address,address,uint256)' }))
		expect(plan.maximumCleanupTransactionCount).toBe(1)
		expect(plan.lastValidBlockNumber).toBe('101')
	})

	test('builds one private next-block carry proof per lifecycle plan with exact Invalid-outcome evidence', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		const candidate = {
			amountAttoRep: 10n.toString(),
			amountToWithdrawAttoRep: 12n.toString(),
			burnAmountAttoRep: 3n.toString(),
			claimSourceGame: address(83),
			depositor: snapshot.wallet.address,
			game: pool.escalationGame,
			outcome: 0 as const,
			parentDepositIndex: '7',
			pool: pool.address,
			preflightExpectedResult: '0x' as const,
			proof: {
				amountAttoRep: 10n.toString(),
				cumulativeAmountAttoRep: 10n.toString(),
				depositor: snapshot.wallet.address,
				leafIndex: '0',
				merkleMountainRangePeakIndex: '0',
				merkleMountainRangeSiblings: [],
				parentDepositIndex: '7',
				sourceNodeId: '9',
			},
			resultingCarryRoot: hash(80),
			sourceGame: address(83),
			sourceNodeId: '9',
			sourcePool: address(84),
		}
		snapshot.forkedCarryWithdrawals = [candidate, { ...candidate, outcome: 2, parentDepositIndex: '8', proof: { ...candidate.proof, parentDepositIndex: '8' } }]
		const plans = urgentOperationPlans(snapshot, permissiveOptions).filter(plan => plan.definitionId === 'statoblast.escalation.withdraw-forked')
		expect(plans).toHaveLength(2)
		const invalid = plans.find(plan => plan.metadata['outcome'] === 0)
		expect(invalid?.lastValidBlockNumber).toBe('101')
		expect(invalid?.metadata).toEqual({ claimSourceGame: address(83), game: pool.escalationGame, outcome: 0, parentDepositIndex: '7', pool: pool.address, sourceGame: address(83), sourceNodeId: '9' })
		expect(invalid?.steps).toHaveLength(1)
		expect(invalid?.steps[0]?.data.startsWith('0x276f2705')).toBeTrue()
		expect(invalid?.steps[0]?.preflightCalls).toHaveLength(1)
		expect(invalid?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ equals: 0, field: 'reason', indexed: { depositor: snapshot.wallet.address, parentDepositIndex: '7', sourceNodeId: '9' } }))
		expect(invalid?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ equals: true, field: 'transferredRep', indexed: { depositor: snapshot.wallet.address, outcome: '0', parentDepositIndex: '7' } }))
		expect(invalid?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ equals: '12', field: 'amountToWithdrawAttoRep' }))
		expect(invalid?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ equals: '3', field: 'burnAmountAttoRep' }))
		expect(invalid?.steps[0]?.evidence).toContainEqual(expect.objectContaining({ equals: hash(80), field: 'resultingCarryRoot' }))
		const presence = canonicalLifecyclePresence(snapshot, { ...permissiveOptions, maxEthSpendAttoEth: 0n.toString(), maxRepSpendAttoRep: 0n.toString() }).filter(entry => entry.definitionId === 'statoblast.escalation.withdraw-forked')
		expect(presence.map(entry => entry.metadata['parentDepositIndex'])).toEqual(['7', '8'])
	})

	test('retains every lightweight carry identity when the verified proof page is bounded', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		pool.escalationFinalQuestionResolution = 1
		pool.escalationResolved = true
		pool.forkCarrySnapshotInitialized = true
		pool.questionOutcome = 1
		const candidate = {
			amountAttoRep: 10n.toString(),
			amountToWithdrawAttoRep: 10n.toString(),
			burnAmountAttoRep: 0n.toString(),
			claimSourceGame: address(83),
			depositor: snapshot.wallet.address,
			game: pool.escalationGame,
			outcome: 1 as const,
			parentDepositIndex: '0',
			pool: pool.address,
			preflightExpectedResult: '0x' as const,
			proof: {
				amountAttoRep: 10n.toString(),
				cumulativeAmountAttoRep: 10n.toString(),
				depositor: snapshot.wallet.address,
				leafIndex: '0',
				merkleMountainRangePeakIndex: '0',
				merkleMountainRangeSiblings: [],
				parentDepositIndex: '0',
				sourceNodeId: '0',
			},
			resultingCarryRoot: hash(80),
			sourceGame: address(83),
			sourceNodeId: '0',
			sourcePool: address(84),
		}
		const identityCount = CARRY_STORAGE_MAXIMUM_WITHDRAWALS + 8
		snapshot.forkedCarryWithdrawals = Array.from({ length: CARRY_STORAGE_MAXIMUM_WITHDRAWALS }, (_, index) => ({
			...candidate,
			parentDepositIndex: index.toString(),
			proof: { ...candidate.proof, parentDepositIndex: index.toString(), sourceNodeId: index.toString() },
			sourceNodeId: index.toString(),
		}))
		snapshot.forkedCarryWithdrawalPresence = Array.from({ length: identityCount }, (_, index) => ({
			claimSourceGame: candidate.claimSourceGame,
			game: candidate.game,
			outcome: candidate.outcome,
			parentDepositIndex: index.toString(),
			pool: candidate.pool,
			sourceGame: candidate.sourceGame,
			sourceNodeId: index.toString(),
		}))

		const plans = urgentOperationPlans(snapshot, permissiveOptions).filter(plan => plan.definitionId === 'statoblast.escalation.withdraw-forked')
		const presence = canonicalLifecyclePresence(snapshot, permissiveOptions).filter(entry => entry.definitionId === 'statoblast.escalation.withdraw-forked')

		expect(plans).toHaveLength(CARRY_STORAGE_MAXIMUM_WITHDRAWALS)
		expect(presence).toHaveLength(identityCount)
		expect(presence.at(-1)).toMatchObject({ blocksNovelty: true, metadata: { parentDepositIndex: (identityCount - 1).toString(), sourceNodeId: (identityCount - 1).toString() } })
		expect(plans.some(plan => plan.metadata['parentDepositIndex'] === (identityCount - 1).toString())).toBeFalse()

		snapshot.forkedCarryWithdrawals = []
		pool.escalationResolved = false
		expect(
			canonicalLifecyclePresence(snapshot, permissiveOptions)
				.filter(entry => entry.definitionId === 'statoblast.escalation.withdraw-forked')
				.every(entry => !entry.blocksNovelty),
		).toBeTrue()
		pool.escalationResolved = true
		pool.escalationFinalQuestionResolution = 0
		expect(
			canonicalLifecyclePresence(snapshot, permissiveOptions)
				.filter(entry => entry.definitionId === 'statoblast.escalation.withdraw-forked')
				.every(entry => !entry.blocksNovelty),
		).toBeTrue()
	})

	test('enumerates every bounded escalation withdrawal and fork-claim batch', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Fixture pool missing')
		pool.questionOutcome = 1
		snapshot.escalationDeposits = Array.from({ length: 20 }, (_, index) => ({
			amountAttoRep: 1_000n.toString(),
			claimed: false,
			depositIndex: index.toString(),
			escalationGame: pool.escalationGame,
			outcome: 1,
			parentDepositIndex: index.toString(),
			pool: pool.address,
			vault: snapshot.wallet.address,
		}))
		const expectedFirstIndexes = Array.from({ length: 16 }, (_, index) => index.toString()).join(',')
		const withdrawalPlans = urgentOperationPlans(snapshot, permissiveOptions).filter(candidate => candidate.definitionId === 'statoblast.escalation.withdraw')
		const withdrawalPresence = canonicalLifecyclePresence(snapshot, permissiveOptions).filter(candidate => candidate.definitionId === 'statoblast.escalation.withdraw')
		expect(withdrawalPlans.map(candidate => candidate.metadata)).toEqual([expect.objectContaining({ depositCount: 16, depositIndexes: expectedFirstIndexes }), expect.objectContaining({ depositCount: 4, depositIndexes: '16,17,18,19' })])
		expect(withdrawalPresence.map(candidate => candidate.metadata)).toEqual(withdrawalPlans.map(candidate => candidate.metadata))
		for (const deposit of snapshot.escalationDeposits.slice(0, 16)) deposit.claimed = true
		const second = urgentOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.escalation.withdraw')
		expect(second?.metadata).toMatchObject({ depositCount: 4, depositIndexes: '16,17,18,19' })
	})

	test('gives every native auction refund an immutable singleton identity before and after close', () => {
		const snapshot = snapshotFixture()
		const auction = auctionFixture()
		auction.refundableBidIds = Array.from({ length: 20 }, (_, index) => (index + 1).toString())
		snapshot.auctions = [auction]
		for (const finalized of [false, true]) {
			auction.finalized = finalized
			const id = finalized ? 'statoblast.auction.settle-bids' : 'statoblast.auction.refund'
			const plans = urgentOperationPlans(snapshot, permissiveOptions).filter(plan => plan.definitionId === id)
			expect(plans).toHaveLength(20)
			expect(plans.map(plan => plan.metadata['bidId'])).toEqual(auction.refundableBidIds)
			expect(new Set(plans.map(plan => plan.id)).size).toBe(20)
			expect(plans.every(plan => plan.steps.length === 1)).toBe(true)
			expect(
				canonicalLifecyclePresence(snapshot, permissiveOptions)
					.filter(item => item.definitionId === id)
					.map(item => item.metadata),
			).toEqual(plans.map(plan => plan.metadata))
		}
	})

	test('keeps repeatable OpenOracle withdrawal selectable as internal credit advances', () => {
		const snapshot = snapshotFixture()
		const token = snapshot.wallet.tokens[0]
		if (token === undefined) throw new Error('Fixture token missing')
		token.openOracleCredit = '2000000000000000001'
		const first = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.withdraw')
		token.openOracleCredit = '1000000000000000001'
		const second = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.withdraw')
		expect(first?.metadata['amount']).toBe(second?.metadata['amount'])
		expect(first?.metadata['creditBefore']).not.toBe(second?.metadata['creditBefore'])
		expect(first?.obligation).toBe(false)
		expect(canonicalLifecyclePresence(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.withdraw')).toBeUndefined()
	})

	test('tracks share migration progress and does not replay a completed child route', () => {
		const snapshot = snapshotFixture()
		const universe = snapshot.universes[0]
		const pool = snapshot.pools[0]
		const shares = snapshot.wallet.shares[0]
		if (universe === undefined || pool === undefined || shares === undefined) throw new Error('Fork migration fixture is incomplete')
		universe.forkTime = '1999999000'
		universe.forkQuestionId = '77'
		pool.systemState = 1
		shares.migrationProgressByRoute['0:0'] = '0'
		pool.childPoolPreparations['0'] = readyChildFixture(pool.address, pool.securityPool)
		const first = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'trading.shares.migrate')
		expect(first?.metadata).toMatchObject({ fromId: '0', targetOutcome: '0' })
		expect(first?.deadlineTimestamp).toBeUndefined()
		expect(first?.steps[0]?.walletAssetDebits).toEqual([{ amount: shares.invalid, asset: shares.shareToken, category: 'outcome-share', kind: 'erc1155', tokenId: '0' }])

		shares.migrationProgressByRoute['0:0'] = shares.invalid
		const repeated = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'trading.shares.migrate')
		expect(repeated).toBeUndefined()
		shares.migrationProgressByRoute['0:0'] = (BigInt(shares.invalid) + 1n).toString()
		expect(() => eligibleOperationPlans(snapshot, permissiveOptions)).toThrow('exceeds the wallet source balance')
	})

	test('share migration requires an activated materialized child even after native migration closes', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		const universe = snapshot.universes[0]
		if (pool === undefined || universe === undefined) throw new Error('Missing fork')
		universe.forkTime = '1000'
		universe.forkQuestionId = pool.questionId
		pool.systemState = 1
		const shares = snapshot.wallet.shares[0]
		if (shares === undefined) throw new Error('Missing shares')
		shares.migrationProgressByRoute['0:0'] = '0'
		const find = () => eligibleOperationPlans(snapshot, permissiveOptions).find(plan => plan.definitionId === 'trading.shares.migrate')
		expect(find()).toBeUndefined()
		pool.childPoolPreparations['0'] = readyChildFixture(pool.address, pool.securityPool)
		expect(find()).toBeDefined()
		expect(find()?.deadlineTimestamp).toBeUndefined()
		pool.childPoolPreparations['0'].historyReady = false
		expect(find()).toBeUndefined()
	})

	test('share migration follows the chain finality of an operational source question, not native timestamps', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		const universe = snapshot.universes[0]
		const shares = snapshot.wallet.shares[0]
		if (pool === undefined || universe === undefined || shares === undefined) throw new Error('Missing fork')
		universe.forkTime = '1000'
		universe.forkQuestionId = '77'
		pool.systemState = 0
		// The game ends natively after the fork, yet the chain can report it final on the security pool clock (a child forked before its branch activated).
		pool.escalationGameEndTime = '2000'
		pool.questionOutcome = 1
		shares.migrationProgressByRoute['0:0'] = '0'
		pool.childPoolPreparations['0'] = readyChildFixture(pool.address, pool.securityPool)
		const find = () => eligibleOperationPlans(snapshot, permissiveOptions).find(plan => plan.definitionId === 'trading.shares.migrate')
		expect(find()).toBeUndefined()
		pool.questionOutcome = 3
		expect(find()).toBeDefined()
	})

	test('selects REP add and burn plans only from funded universes', () => {
		const snapshot = snapshotFixture()
		const fundedUniverse = snapshot.universes[0]
		const fundedInventory = snapshot.wallet.tokens.find(token => token.address === fundedUniverse?.repToken)
		if (fundedUniverse === undefined || fundedInventory === undefined) throw new Error('Funded REP fixture is incomplete')
		fundedUniverse.forkTime = '1000'
		const unfundedRep = address(92)
		snapshot.universes.push({ ...fundedUniverse, id: '92', migrationRepSplitProgressByOutcome: {}, repToken: unfundedRep })
		snapshot.wallet.tokens.push({ ...fundedInventory, address: unfundedRep, allowances: {}, balance: '0' })
		for (let seed = 0; seed < 16; seed += 1) {
			const plans = eligibleOperationPlans(snapshot, { ...permissiveOptions, seed })
			for (const definitionId of ['zoltar.migration.add', 'zoltar.rep.burn']) {
				expect(plans.find(candidate => candidate.definitionId === definitionId)?.metadata['universeId']).toBe(fundedUniverse.id)
			}
		}
	})

	test('constructs well-formed categorical/scalar children and keeps empty indexed REP split progress ineligible', () => {
		const snapshot = snapshotFixture()
		const universe = snapshot.universes[0]
		const question = snapshot.questions[0]
		if (universe === undefined || question === undefined) throw new Error('Fork fixture is incomplete')
		universe.forkTime = '1999999000'
		universe.forkQuestionId = question.id
		question.kind = 'categorical'
		question.outcomeLabels = ['Alpha', 'Beta', 'Gamma']
		let evaluated = evaluateOperationCatalog(snapshot, permissiveOptions)
		expect(evaluated.find(operation => operation.definition.id === 'zoltar.child.deploy')?.eligibility.eligible).toBe(true)
		question.kind = 'scalar'
		question.numTicks = '100'
		question.outcomeLabels = []
		evaluated = evaluateOperationCatalog(snapshot, permissiveOptions)
		const scalarPlan = evaluated.find(operation => operation.definition.id === 'zoltar.child.deploy')?.plan
		expect(scalarPlan).toBeDefined()
		expect(BigInt(String(scalarPlan?.metadata['outcomeIndex'])) === 0n || BigInt(String(scalarPlan?.metadata['outcomeIndex'])) >> 255n === 1n).toBe(true)
		expect(evaluated.find(operation => operation.definition.id === 'zoltar.migration.split')).toMatchObject({ definition: { classification: 'selectable', risk: 'irreversible' }, eligibility: { eligible: false } })

		const knownScalarOutcome = (1n << 255n) | (37n << 120n) | 63n
		universe.knownChildOutcomes = [knownScalarOutcome.toString()]
		expect(validForkOutcomeRoutes(question, universe.knownChildOutcomes)).toContain(knownScalarOutcome.toString())
	})

	test('rejects complete-set redemptions whose anchored conversion rounds to zero ETH', () => {
		const snapshot = snapshotFixture()
		const shares = snapshot.wallet.shares[0]
		if (shares === undefined) throw new Error('Share fixture missing')
		shares.invalid = '1'
		shares.yes = '1'
		shares.no = '1'
		const plans = eligibleOperationPlans(snapshot, permissiveOptions)
		expect(plans.find(candidate => candidate.definitionId === 'statoblast.complete-set.redeem')).toBeUndefined()
		expect(plans.find(candidate => candidate.definitionId === 'trading.complete-set.redeem')).toBeUndefined()
		expect(plans.find(candidate => candidate.definitionId === 'trading.position.exit')).toBeUndefined()
	})

	test('constructs a policy-bounded random non-self OpenOracle dispute without lifecycle presence', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		pool.pendingReportId = '42'
		pool.reportEscrows = { '42': address(87) }
		snapshot.reports.push({
			currentAmount1: '1000',
			currentAmount2: '1000',
			currentReporter: pool.coordinator,
			disputeAfterTimestamp: '1999999560',
			disputeBeforeTimestamp: '2000003500',
			disputeDelay: '60',
			escalationHalt: '100000',
			flags: 7,
			game: { callbackContract: address(87), callbackGasLimit: 500000, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
			helper: { blockNumber: '99', blockTimestamp: '1999999500', creator: address(87) },
			multiplier: 140,
			openOracle: snapshot.deployments.openOracle,
			reportId: '42',
			reportTimestamp: '1999999500',
			settlementTime: '4000',
			settlementTimestamp: '0',
			stateHash: hash(42),
			token1: snapshot.deployments.weth,
			token2: pool.repToken,
		})
		const definition = CHAOS_OPERATION_CATALOG.find(candidate => candidate.id === 'open-oracle.dispute')
		expect(definition?.classification).toBe('selectable')
		expect(definition?.buildLifecyclePlans).toBeUndefined()
		expect(definition?.enumerateLifecycleObstructingPresence).toBeUndefined()
		expect(definition?.enumerateLifecyclePresence).toBeUndefined()
		const plan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
		expect(plan?.metadata).toMatchObject({ reportId: '42', selfDispute: false, stateHash: hash(42) })
		expect(plan).toMatchObject({ classification: 'selectable', obligation: false, priority: 'random' })
		expect(urgentOperationPlans(snapshot, permissiveOptions).some(candidate => candidate.definitionId === 'open-oracle.dispute')).toBe(false)
		expect(canonicalLifecyclePresence(snapshot, permissiveOptions).some(presence => presence.definitionId === 'open-oracle.dispute')).toBe(false)
		expect(
			plan?.steps
				.at(-1)
				?.walletAssetDebits.map(debit => (debit.kind === 'erc20' ? debit.category : debit.kind))
				.sort(),
		).toEqual(['rep', 'weth'])

		const indexed = snapshot.reports[0]
		if (indexed === undefined) throw new Error('Indexed report fixture missing')
		const repInventory = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === pool.repToken.toLowerCase())
		const wethInventory = snapshot.wallet.tokens.find(token => token.address.toLowerCase() === snapshot.deployments.weth.toLowerCase())
		if (repInventory === undefined || wethInventory === undefined) throw new Error('Funding inventory missing')
		repInventory.openOracleCredit = '1000000'
		wethInventory.openOracleCredit = '1000000'
		repInventory.balance = '0'
		wethInventory.balance = '0'
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')).toBeUndefined()
		const repReserve = 10n ** 18n
		repInventory.openOracleCredit = (repReserve + 1n).toString()
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')).toBeUndefined()
		repInventory.openOracleCredit = (repReserve - 1_000n).toString()
		repInventory.balance = '1001000'
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')).toBeDefined()
		repInventory.openOracleCredit = (repReserve + 1_000_000n).toString()
		repInventory.balance = '0'
		const internalPlan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
		const internalDebits = internalPlan?.steps.at(-1)?.walletAssetDebits
		expect(internalDebits?.map(debit => (debit.kind === 'open-oracle-credit' ? debit.category : debit.kind)).sort()).toEqual(['rep', 'weth'])
		expect(internalDebits?.every(debit => debit.kind === 'open-oracle-credit' && BigInt(debit.amount) > 0n)).toBe(true)
		indexed.escalationHalt = '1000'
		repInventory.openOracleCredit = '1'
		const zeroRepDebitPlan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
		expect(zeroRepDebitPlan).toBeDefined()
		expect(zeroRepDebitPlan?.steps.at(-1)?.walletAssetDebits.some(debit => debit.kind !== 'native' && debit.category === 'rep')).toBe(false)
		indexed.escalationHalt = '100000'

		indexed.token1 = address(0)
		snapshot.wallet.openOracleEthCredit = '1'
		repInventory.openOracleCredit = '1'
		repInventory.balance = '10000000000000000000'
		const nativePlan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
		expect(nativePlan).toBeUndefined()

		indexed.token1 = snapshot.deployments.weth
		repInventory.openOracleCredit = '1'
		wethInventory.openOracleCredit = '1'
		repInventory.balance = '10000000000000000000'
		wethInventory.balance = '1000000000000000000'
		indexed.flags = 6
		indexed.reportTimestamp = '95'
		indexed.disputeDelay = '2'
		indexed.settlementTime = '300'
		const blockClockPlan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
		expect(blockClockPlan?.deadlineTimestamp).toBeUndefined()
		expect(blockClockPlan?.lastValidBlockNumber).toBe('394')
		expect(blockClockPlan?.metadata).toMatchObject({ deadlineBlock: '394', reportId: '42' })
		for (const optionalFlag of [16, 32, 64]) {
			indexed.flags = 6 | optionalFlag
			const optionalBlockClockPlan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
			expect(optionalBlockClockPlan?.deadlineTimestamp).toBeUndefined()
			expect(optionalBlockClockPlan?.lastValidBlockNumber).toBe('394')
		}

		indexed.flags = 7
		indexed.reportTimestamp = '1999999500'
		indexed.settlementTime = '4000'
		for (const optionalFlag of [0, 16, 32, 64]) {
			indexed.flags = 7 | optionalFlag
			const optionalTimestampClockPlan = eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')
			expect(optionalTimestampClockPlan?.deadlineTimestamp).toBe('2000003500')
			expect(optionalTimestampClockPlan?.lastValidBlockNumber).toBeUndefined()
		}

		indexed.flags = 6
		indexed.reportTimestamp = '95'
		indexed.settlementTime = '31'
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')).toBeUndefined()
		for (const token of snapshot.wallet.tokens) token.allowances[snapshot.deployments.openOracle] = '1000000000000000000000000'
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dispute')).toBeDefined()
	})

	test('persists an exact oracle funding envelope and constrains only its terminal request', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		const requestOptions = { ...permissiveOptions, maxEthSpendAttoEth: (5n * 10n ** 16n).toString(), maxRepSpendAttoRep: (5n * 10n ** 16n).toString() }
		const plan = eligibleOperationPlans(snapshot, requestOptions).find(candidate => candidate.definitionId === 'statoblast.oracle.request-price')
		if (plan === undefined) throw new Error('Prepared request-price plan missing')
		const request = plan.steps.at(-1)
		if (request === undefined) throw new Error('Request-price step missing')
		const decoded = decodeFunctionData({ abi: sharedPoolPriceFeedAbi, data: request.data })
		const maximumWeth = plan.metadata['maximumInitialAttoWeth']
		const maximumRep = plan.metadata['maximumInitialAttoRep']
		const maximumBounty = plan.metadata['maximumRequestPriceCostAttoEth']
		const maximumBaseFee = plan.metadata['maximumBaseFeePerGas']
		if (typeof maximumWeth !== 'string' || typeof maximumRep !== 'string' || typeof maximumBounty !== 'string' || typeof maximumBaseFee !== 'string') throw new Error('Oracle funding envelope metadata missing')
		expect(plan.lastValidBlockNumber).toBeUndefined()
		expect(plan.terminalSubmission).toEqual({ kind: 'private-next-block', maximumFeePerGas: maximumBaseFee })
		expect(request.value).toBe(maximumBounty)
		expect(decoded.functionName).toBe('requestSecurityPoolPrice')
		expect(decoded.args[1]).toBe(BigInt(maximumWeth))
		expect(request.walletAssetDebits.find(debit => debit.kind === 'erc20' && debit.category === 'weth')?.amount).toBe(maximumWeth)
		expect(request.walletAssetDebits.find(debit => debit.kind === 'erc20' && debit.category === 'rep')?.amount).toBe(maximumRep)
		expect(BigInt(maximumWeth) + BigInt(maximumBounty)).toBeLessThanOrEqual(BigInt(requestOptions.maxEthSpendAttoEth))
		expect(BigInt(maximumRep)).toBeLessThanOrEqual(BigInt(requestOptions.maxRepSpendAttoRep))
	})

	test('excludes already-initialized dust and synchronizes only initialized pairs', () => {
		const snapshot = snapshotFixture()
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'open-oracle.dust')).toBeUndefined()
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'trading.pair.sync')).toBeDefined()
		const pair = snapshot.pairs[0]
		if (pair === undefined) throw new Error('Pair fixture missing')
		pair.totalSupply = '0'
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'trading.pair.sync')).toBeUndefined()
	})

	test('admits safe share migration directly from an operational forked pool and rejects an unsafe origin deployment threshold', () => {
		const snapshot = snapshotFixture()
		const universe = snapshot.universes[0]
		const pool = snapshot.pools[0]
		const shares = snapshot.wallet.shares[0]
		if (universe === undefined || pool === undefined || shares === undefined) throw new Error('Fork fixture missing')
		universe.forkTime = '1999999000'
		universe.forkQuestionId = '77'
		pool.systemState = 0
		shares.migrationProgressByRoute['0:0'] = '0'
		pool.childPoolPreparations['0'] = readyChildFixture(pool.address, pool.securityPool)
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'trading.shares.migrate')).toBeDefined()

		universe.forkTime = '0'
		universe.nonDecisionThresholdAttoRep = (10n ** 18n).toString()
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.pool.deploy')).toBeUndefined()
	})

	test('requires live pair economics and lifecycle predicates before direct/router transactions', () => {
		const snapshot = snapshotFixture()
		const pair = snapshot.pairs[0]
		const question = snapshot.questions[0]
		if (pair === undefined || question === undefined) throw new Error('Trading fixture missing')
		pair.yesReserve = '1000000000000000000000000000000'
		pair.noReserve = '1'
		const skewed = eligibleOperationPlans(snapshot, permissiveOptions)
		expect(skewed.find(candidate => candidate.definitionId === 'trading.liquidity.add-shares')).toBeUndefined()
		expect(skewed.find(candidate => candidate.definitionId === 'trading.liquidity.add-eth')).toBeUndefined()

		pair.status = 6
		pair.totalSupply = '0'
		pair.yesReserve = '0'
		pair.noReserve = '0'
		question.endTime = snapshot.anchor.timestamp
		expect(eligibleOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'trading.pair.initialize-shares')).toBeUndefined()
	})

	test('binds open trading calls to the question horizon including approval finality', () => {
		const snapshot = snapshotFixture()
		const question = snapshot.questions[0]
		const shares = snapshot.wallet.shares[0]
		const pool = snapshot.pools[0]
		if (question === undefined || shares === undefined || pool === undefined) throw new Error('Trading fixture missing')
		shares.yes = '1000000000000000000000'
		shares.no = '1000000000000000000000'
		pool.projectedSettlementCollateralAttoEth = '1000000000000000000000'
		question.endTime = (BigInt(snapshot.anchor.timestamp) + 2_000n).toString()
		let plans = eligibleOperationPlans(snapshot, permissiveOptions)
		for (const definitionId of ['trading.liquidity.add-shares', 'trading.swap.exact-input', 'trading.position.exit']) {
			const plan = plans.find(candidate => candidate.definitionId === definitionId)
			expect(plan, definitionId).toBeDefined()
			expect(BigInt(plan?.deadlineTimestamp ?? '0')).toBeLessThan(BigInt(question.endTime))
		}

		question.endTime = (BigInt(snapshot.anchor.timestamp) + 200n).toString()
		plans = eligibleOperationPlans(snapshot, permissiveOptions)
		expect(plans.find(candidate => candidate.definitionId === 'trading.swap.exact-input')).toBeUndefined()
		expect(plans.find(candidate => candidate.definitionId === 'trading.position.exit')).toBeDefined()

		shares.isApprovedForAll[snapshot.pairs[0]?.address ?? address(14)] = true
		shares.isApprovedForAll[snapshot.deployments.tradingRouter] = true
		plans = eligibleOperationPlans(snapshot, permissiveOptions)
		expect(plans.find(candidate => candidate.definitionId === 'trading.swap.exact-input')).toBeDefined()
		expect(plans.find(candidate => candidate.definitionId === 'trading.position.exit')).toBeDefined()

		question.endTime = (BigInt(snapshot.anchor.timestamp) + 61n).toString()
		plans = eligibleOperationPlans(snapshot, permissiveOptions)
		expect(plans.find(candidate => candidate.definitionId === 'trading.swap.exact-input')).toBeUndefined()
		expect(plans.find(candidate => candidate.definitionId === 'trading.position.exit')).toBeUndefined()
	})

	test('uses a custom 30-second maximum block interval before planning trading approvals', () => {
		const snapshot = snapshotFixture()
		const question = snapshot.questions[0]
		const shares = snapshot.wallet.shares[0]
		const pair = snapshot.pairs[0]
		if (question === undefined || shares === undefined || pair === undefined) throw new Error('Trading fixture missing')
		question.endTime = (BigInt(snapshot.anchor.timestamp) + 300n).toString()
		const customCadenceOptions = { ...permissiveOptions, maximumBlockIntervalSeconds: 30 }
		expect(eligibleOperationPlans(snapshot, customCadenceOptions).find(candidate => candidate.definitionId === 'trading.swap.exact-input')).toBeUndefined()

		shares.isApprovedForAll[pair.address] = true
		expect(eligibleOperationPlans(snapshot, customCadenceOptions).find(candidate => candidate.definitionId === 'trading.swap.exact-input')).toBeDefined()
	})

	test('uses a custom 30-second maximum block interval for timestamp-clock OpenOracle disputes', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		if (pool === undefined) throw new Error('Pool fixture missing')
		pool.pendingReportId = '42'
		pool.reportEscrows = { '42': address(87) }
		snapshot.reports.push({
			currentAmount1: '1000',
			currentAmount2: '1000',
			currentReporter: pool.coordinator,
			disputeAfterTimestamp: '1999999940',
			disputeBeforeTimestamp: '2000002000',
			disputeDelay: '60',
			escalationHalt: '100000',
			flags: 7,
			game: { callbackContract: address(87), callbackGasLimit: 500000, feePercentage: 0, lastReportOppoTime: '1', numReports: 1, protocolFee: 0, protocolFeeRecipient: address(30), settlerReward: '0' },
			helper: { blockNumber: '99', blockTimestamp: '1999999880', creator: address(87) },
			multiplier: 140,
			openOracle: snapshot.deployments.openOracle,
			reportId: '42',
			reportTimestamp: '1999999880',
			settlementTime: '250',
			settlementTimestamp: '0',
			stateHash: hash(42),
			token1: snapshot.deployments.weth,
			token2: pool.repToken,
		})
		expect(eligibleOperationPlans(snapshot, permissiveOptions).some(candidate => candidate.definitionId === 'open-oracle.dispute')).toBe(true)
		const plan = eligibleOperationPlans(snapshot, { ...permissiveOptions, maximumBlockIntervalSeconds: 30 }).find(candidate => candidate.definitionId === 'open-oracle.dispute')
		expect(plan).toBeUndefined()
	})

	test('marks ready native child preparation as urgent without a retired migration cutoff', () => {
		const snapshot = snapshotFixture()
		const pool = snapshot.pools[0]
		const universe = snapshot.universes[0]
		if (pool === undefined || universe === undefined) throw new Error('Fork fixture missing')
		pool.systemState = 1
		universe.forkTime = '1999999000'
		universe.forkQuestionId = pool.questionId
		pool.childPoolPreparations['0'] = { ...readyChildFixture(pool.address, pool.securityPool), childPool: address(0), historyReady: false }
		const plan = urgentOperationPlans(snapshot, permissiveOptions).find(candidate => candidate.definitionId === 'statoblast.fork.create-child')
		expect(plan?.priority).toBe('urgent')
		expect(plan?.deadlineTimestamp).toBeUndefined()
	})
})

for (const factory of [false, true]) {
	test(`missing trading deployments preserve unrelated plans (factory=${factory})`, () => {
		const base = snapshotFixture()
		const snapshot = { ...base, pairs: factory ? base.pairs : [], tradingDeployment: { factory, router: false } }
		const before = evaluateOperationCatalog({ ...snapshot, tradingDeployment: { factory: true, router: true } }, permissiveOptions)
		const after = evaluateOperationCatalog(snapshot, permissiveOptions)
		expect(after.filter(value => value.definition.ecosystem !== 'trading')).toEqual(before.filter(value => value.definition.ecosystem !== 'trading'))
		expect(after.some(value => value.definition.ecosystem !== 'trading' && value.eligibility.eligible)).toBe(true)
		for (const id of ['trading.pair.create-and-initialize', 'trading.position.enter', 'trading.position.exit', 'trading.complete-set.redeem', ...(factory ? [] : ['trading.pair.create'])]) {
			const value = after.find(value => value.definition.id === id)
			expect(value?.plan).toBeUndefined()
			expect(value?.eligibility.blockers.join(' ')).toContain('not deployed')
		}
		if (factory) expect(after.find(value => value.definition.id === 'trading.liquidity.remove')).toEqual(before.find(value => value.definition.id === 'trading.liquidity.remove'))
		const priorRouterPlan = before.find(value => value.definition.id === 'trading.complete-set.redeem')?.plan
		if (factory) {
			if (priorRouterPlan === undefined) throw new Error('Expected an executable router redemption before its deployment disappeared')
			expect(before.find(value => value.definition.id === 'trading.liquidity.remove')?.plan).toBeDefined()
			expect(reevaluateOperationContinuation(snapshot, priorRouterPlan, permissiveOptions).eligibility.blockers.join(' ')).toContain('not deployed')
		}
	})
}
