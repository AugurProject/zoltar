import { swapAnalytics } from '../../../src/operations.ts'
import { demoTradingActivity } from '../demo-fixtures.ts'
import { demoCapitalDetail } from './capital-fixtures.ts'
import { demoAddress, demoHash } from './chain-fixtures.ts'
import type { DemoEnvironment } from './environment.ts'
import { demoOperations } from './operations.ts'

export const demoOperationsDetail = (env: DemoEnvironment, path: string): unknown => {
	const { context } = env
	const { claimState } = env.settings
	const { claimEvidence } = env.fixtures
	const request = new URL(path, location.origin)
	const parts = request.pathname.split('/').filter(Boolean)
	const domain = parts[3]
	const chainId = (domain === 'risk' ? parts[5] : parts[4]) ?? '1'
	const operations = demoOperations(env, chainId, request.searchParams.get('atBlock') ?? undefined)
	const identity = parts.slice(5).map(decodeURIComponent)
	const evidence = (eventName: string, eventData: Record<string, unknown>) => ({
		event_name: eventName,
		event_data: eventData,
		block_number: operations.asOf.blockNumber,
		block_hash: operations.asOf.blockHash,
		tx_hash: demoHash,
		log_index: 7,
		canonical: true,
	})
	const evidencePage = (item: Record<string, unknown>) => {
		const continuationFixture = context.pageUrl.searchParams.get('detailMore') === '1'
		if (continuationFixture && request.searchParams.has('cursor'))
			return {
				items: [{ ...item, block_number: String(BigInt(operations.asOf.blockNumber) - 1n), log_index: 2, tx_hash: `0x${'d'.repeat(64)}` }],
				limit: 100,
				hasMore: false,
			}
		return { items: [item], limit: 100, hasMore: continuationFixture, ...(continuationFixture ? { nextCursor: 'demo-detail-older' } : {}) }
	}
	if (domain === 'capital') {
		const detail = demoCapitalDetail(identity[0] ?? '', identity[1] ?? '', operations.asOf.blockNumber, operations.asOf.blockHash)
		if (detail === undefined) throw new Error('404 Capital position not found')
		return { chainId, asOf: operations.asOf, data: detail }
	}
	if (domain === 'reports') {
		const acceptedCandidate = context.pageUrl.searchParams.get('acceptedCandidate') === '1'
		const report = operations.data.reports.find(item => item.open_oracle_address.toLowerCase() === identity[0]?.toLowerCase() && item.report_id === identity[1])
		const current = {
			...evidence('ReportDisputed', report?.report_data ?? {}),
			round_number: '2',
			report_data: report?.report_data ?? {},
			lifecycle: acceptedCandidate ? { state: 'Settled', clock: 'timestamp' } : (report?.lifecycle ?? { state: 'Awaiting indexed evidence', clock: 'timestamp' }),
			comparison: {
				state: 'compared',
				previousRoundNumber: '1',
				previousBlockNumber: String(BigInt(operations.asOf.blockNumber) - 12n),
				changes: [
					{ field: 'currentAmount2', kind: 'changed', before: '230000000000000000000', after: '233590000000000000000' },
					{
						field: 'currentReporter',
						kind: 'changed',
						before: '0x1111111111111111111111111111111111111111',
						after: '0xc9b36e44643fc5d882654ffd9791ae7171b0e9db',
					},
				],
			},
		}
		const coordinatorDecision = {
			event_name: 'PriceReportRejected',
			summary: 'Replacement round was required',
			arguments: { reportId: identity[1], reason: 'Report uneconomic' },
			emitter_address: '0x7777777777777777777777777777777777777777',
			block_number: operations.asOf.blockNumber,
		}
		const coordinatorDecisions = request.searchParams.has('decisionCursor')
			? { items: [{ ...coordinatorDecision, event_name: 'PendingReportRecovered' }], limit: 100, hasMore: false }
			: {
					// The report's escrow, not the feed, emits the completion.
					items: [
						{
							event_name: 'ReportCompleted',
							summary: `ReportCompleted · reportId=${identity[1]} · priceFeed=${coordinatorDecision.emitter_address} · outcome=2`,
							arguments: { reportId: identity[1], priceFeed: coordinatorDecision.emitter_address, outcome: 2 },
							emitter_address: '0x8888888888888888888888888888888888888888',
							block_number: operations.asOf.blockNumber,
						},
						coordinatorDecision,
					],
					limit: 100,
					hasMore: context.pageUrl.searchParams.get('decisionMore') === '1',
					...(context.pageUrl.searchParams.get('decisionMore') === '1' ? { nextCursor: 'demo-decision-older' } : {}),
				}
		const acceptedDecisions = {
			items: [
				{ ...coordinatorDecision, event_name: 'PriceCandidateAccepted', arguments: { reportId: identity[1], candidatePrice: '300', canonicalPrice: '200', observationTimestamp: '1767225660', canonicalUpdated: false } },
				{ ...coordinatorDecision, event_name: 'PriceReported', arguments: { reportId: identity[1], price: '200', lastSettlementTimestamp: '1767225660' } },
			],
			limit: 100,
			hasMore: false,
		}
		return {
			chainId,
			asOf: operations.asOf,
			data: {
				identity: { openOracleAddress: identity[0], reportId: identity[1] },
				current,
				rounds: evidencePage(current),
				coordinatorDecisions: acceptedCandidate ? acceptedDecisions : coordinatorDecisions,
			},
		}
	}
	if (domain === 'escalations') {
		const event = evidence('LocalDepositAppended', {
			depositor: '0xc9b36e44643fc5d882654ffd9791ae7171b0e9db',
			outcome: '1',
			amountAttoRep: '1250000000000000000000',
		})
		return {
			chainId,
			asOf: operations.asOf,
			data: {
				identity: identity[0],
				snapshot: {
					entity_identity: identity[0],
					block_number: operations.asOf.blockNumber,
					read_status: 'success',
					source_method: 'lifecycle(), balances(), totalCapital()',
					read_result: {
						startBondAttoRep: String(1000000000000000000n),
						nonDecisionThresholdAttoRep: String(500000000000000000000n),
						endTimestamp: '1750000000',
						bindingCapitalAttoRep: String(5000000000000000000n),
						outcomeBalancesAttoRep: ['1000000000000000000', '1250000000000000000000', '0'],
						questionResolution: '1',
						finalQuestionResolution: claimState === 'pending' ? '3' : '1',
						claimEvidence,
					},
				},
				deposits: [event],
				claims: [],
				events: evidencePage(event),
			},
		}
	}
	if (domain === 'auctions') {
		const auctionCollateral = { address: demoAddress('c0'), symbol: 'USDC', decimals: 6 }
		const bid = evidence('BidSubmitted', { bidId: '1', bidder: '0xc9b36e44643fc5d882654ffd9791ae7171b0e9db', lots: '3', minimumAttoRepPerLot: (4n * 10n ** 18n).toString() })
		return {
			chainId,
			asOf: operations.asOf,
			data: {
				identity: identity[0],
				// `auctionSnapshot=failed` makes the latest tagged read a failure; the collateral token still comes from the earlier successful read.
				snapshot:
					context.pageUrl.searchParams.get('auctionSnapshot') === 'failed'
						? { entity_identity: identity[0], block_number: operations.asOf.blockNumber, read_status: 'failed', source_method: 'augurscan.auction-state.v1', read_result: null, read_failure_reason: 'historical state unavailable' }
						: {
								entity_identity: identity[0],
								block_number: operations.asOf.blockNumber,
								read_status: 'success',
								source_method: 'augurscan.auction-state.v1',
								// The auction's collateral is 6-decimal USDC, so attoEth amounts are USDC base units.
								read_result: {
									collateral: auctionCollateral,
									initialized: true,
									finalized: true,
									lotAttoEth: (10n ** 6n).toString(),
									targetLots: '3',
									bidCount: '1',
									clearing: { attoRepPerLot: (4n * 10n ** 18n).toString(), filledLots: '3', raisedAttoEth: (3n * 10n ** 6n).toString(), soldAttoRep: (12n * 10n ** 18n).toString() },
								},
							},
				collateral: auctionCollateral,
				finalization: evidence('RepairAuctionFinalized', { attoRepPerLot: (4n * 10n ** 18n).toString(), filledLots: '3', raisedAttoEth: (3n * 10n ** 6n).toString(), soldAttoRep: (12n * 10n ** 18n).toString() }),
				demandCurveTruncated: context.pageUrl.searchParams.get('demandTruncated') === '1',
				demandCurve: [{ minimumAttoRepPerLot: (4n * 10n ** 18n).toString(), lots: '3', cumulativeLots: '3', amountAttoEth: (3n * 10n ** 6n).toString(), cumulativeDemandAttoEth: (3n * 10n ** 6n).toString() }],
				events: evidencePage(bid),
			},
		}
	}
	if (domain === 'risk') {
		const kind = parts[4]
		const risk = operations.data.risk
		const entity = kind === 'pools' ? risk.pools.find(item => item.pool_address.toLowerCase() === parts[6]?.toLowerCase()) : undefined
		const offset = request.searchParams.has('cursor') ? 100 : 0
		const historyMore = context.pageUrl.searchParams.get('riskHistoryMore') === '1'
		const historyBlock = String(BigInt(operations.asOf.blockNumber) - BigInt(offset === 0 ? 5 : 500))
		const historyRecord = (eventName: string, logIndex: number) => ({
			event_name: eventName,
			block_number: historyBlock,
			block_hash: `0x${BigInt(90_000 + offset + logIndex)
				.toString(16)
				.padStart(64, '0')}`,
			tx_hash: `0x${BigInt(100_000 + offset + logIndex)
				.toString(16)
				.padStart(64, '0')}`,
			log_index: logIndex,
			canonical: true,
		})
		return {
			chainId: parts[5] ?? chainId,
			asOf: operations.asOf,
			data: {
				...(entity ?? {}),
				history: {
					stateSnapshots: [historyRecord('TaggedStateRead', 0)],
					accountingSnapshots: [historyRecord('QuestionAccountingCheckpoint', 1)],
					lifecycleEvents: [historyRecord(offset === 0 ? 'CompleteSetCreated' : 'EscalationGameSet', 2)],
					limit: 100,
					offset,
					truncated: historyMore && offset === 0,
					...(historyMore && offset === 0 ? { nextCursor: 'demo-risk-history-older' } : {}),
				},
			},
		}
	}
	if (domain === 'trading') {
		const swap = evidence('Swap', {
			yesForNo: true,
			amountIn: '1000000000000000000',
			amountOut: '970000000000000000',
			feeBps: '30',
			resultingYesReserve: '51000000000000000000',
			resultingNoReserve: '49030000000000000000',
		})
		return {
			chainId,
			asOf: operations.asOf,
			data: {
				market: identity[0],
				summary: {
					swaps_24h: 12,
					swaps_7d: 63,
					input_volume_24h: '18000000000000000000',
					input_volume_7d: '91000000000000000000',
					yes_fee_numerator_24h: '540000000000000000000',
					no_fee_numerator_24h: '0',
					yes_fee_numerator_7d: '2730000000000000000000',
					no_fee_numerator_7d: '0',
					eth_volume_atto_eth: '48250000000000000000',
					eth_volume_24h_atto_eth: '6400000000000000000',
					eth_volume_7d_atto_eth: '21700000000000000000',
					eth_trade_count: 41,
					eth_trade_count_24h: 5,
					collateral: { symbol: 'WETH', decimals: 18 },
				},
				activity: {
					items: demoTradingActivity(operations.asOf),
					limit: 50,
					hasMore: false,
				},
				twap24h: { state: 'Available', numerator: '49', denominator: '51', coverageSeconds: '86400', windowSeconds: '86400' },
				twap7d: { state: 'Partial coverage', numerator: '97', denominator: '100', coverageSeconds: '518400', windowSeconds: '604800' },
				candles: [
					{
						bucketStart: String(BigInt(operations.asOf.blockTimestamp) - 7200n),
						open: { numerator: '1', denominator: '10000000000' },
						high: { numerator: '1', denominator: '10000000000' },
						low: { numerator: '1', denominator: '10000000000' },
						close: { numerator: '1', denominator: '10000000000' },
						observations: 1,
					},
					{
						bucketStart: String(BigInt(operations.asOf.blockTimestamp) - 3600n),
						open: { numerator: '1', denominator: '1' },
						high: { numerator: '1', denominator: '1' },
						low: { numerator: '49', denominator: '51' },
						close: { numerator: '49', denominator: '51' },
						observations: 12,
					},
				],
				lpPositions: [
					{
						address: '0xc9b36e44643fc5d882654ffd9791ae7171b0e9db',
						balance: '12500000000000000000',
						received_liquidity: '15000000000000000000',
						sent_liquidity: '2500000000000000000',
					},
				],
				events: evidencePage({ ...swap, analytics: swapAnalytics({ yesForNo: true, amountIn: '1000000000000000000', amountOut: '970000000000000000', feeBps: '30', resultingYesReserve: '51000000000000000000', resultingNoReserve: '49030000000000000000' }) }),
			},
		}
	}
	const migration = evidence('MigrationRepSplit', {
		universeId: identity[0],
		childUniverseId: '1',
		outcomeIndex: '1',
		migrator: '0xc9b36e44643fc5d882654ffd9791ae7171b0e9db',
		amountAttoRep: (4_500n * 10n ** 18n).toString(),
	})
	return {
		chainId,
		asOf: operations.asOf,
		data: {
			identity: identity[0],
			summary: {
				migrated_atto_rep: '4500000000000000000000',
				burned_atto_rep: '500000000000000000000',
				migrator_count: 1,
				child_count: 1,
				portfolio_fork_events: 5,
				branch_chooser_count: 2,
				reporter_fork_frozen_count: 1,
				reporter_migration_atto_rep: '1200000000000000000000',
				reporter_protected_parent_atto_rep: '300000000000000000000',
			},
			branches: [{ child_universe_id: '1', outcome_index: '1', migrated_atto_rep: '4500000000000000000000', migrator_count: 1, migration_count: 1 }],
			events: evidencePage(migration),
		},
	}
}
