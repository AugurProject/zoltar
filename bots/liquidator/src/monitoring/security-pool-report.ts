import { sharedPoolPriceFeedAbi, openOracleAbi } from '@zoltar/bot-shared/contracts/abi'
import type { SecurityPoolCapitalSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { parseAbiItem, type Hex } from '@zoltar/bot-shared/ethereum'
import { fetchLogsWithAdaptiveRanges } from '@zoltar/bot-shared/monitoring/block-sync'
import type { ReadClient } from './read-client.ts'

export type SponsoredReportCursor = { nextBlock: bigint; reportIds: bigint[]; blockHash?: Hex }
const fundingEvent = parseAbiItem('event ReportFundingAssigned(uint256 indexed reportId,address indexed sponsor)')

/** Retained unresolved IDs and a canonical log cursor survive restarts; an index overwrite cannot hide funding. */
export async function loadSponsoredOperationReport(client: ReadClient, snapshot: SecurityPoolCapitalSnapshot, cursor: SponsoredReportCursor = { nextBlock: 0n, reportIds: [] }) {
	let start = cursor.nextBlock
	if (start > snapshot.blockNumber + 1n || (start > 0n && cursor.blockHash !== (await client.getBlock({ blockNumber: start - 1n })).hash)) start = 0n
	const ids = new Set(start === 0n ? [] : cursor.reportIds)
	const latest = await client.readContract({ abi: sharedPoolPriceFeedAbi, address: snapshot.priceFeed, blockNumber: snapshot.blockNumber, functionName: 'sponsorOperationReport', args: [snapshot.owner] })
	if (latest === 0n && ids.size === 0) return undefined
	if (latest !== 0n) ids.add(latest)
	const logs = start > snapshot.blockNumber ? [] : await fetchLogsWithAdaptiveRanges({ nextBlock: start }, snapshot.blockNumber, 50_000n, range => client.getLogs({ address: snapshot.priceFeed, event: fundingEvent, args: { sponsor: snapshot.owner }, ...range }))
	for (const log of logs) {
		const reportId: unknown = Reflect.get(log.args ?? {}, 'reportId')
		const sponsor: unknown = Reflect.get(log.args ?? {}, 'sponsor')
		if (typeof reportId !== 'bigint' || reportId <= 0n || typeof sponsor !== 'string' || sponsor.toLowerCase() !== snapshot.owner.toLowerCase()) throw new Error('Invalid sponsored report funding event')
		ids.add(reportId)
	}
	const pending = []
	for (const id of ids) {
		const report = await loadReport(client, snapshot, id)
		if (report !== undefined) pending.push(report)
	}
	if ((await client.getBlock({ blockNumber: snapshot.blockNumber })).hash !== snapshot.blockHash) throw new Error('Sponsored report snapshot changed during discovery')
	cursor.nextBlock = snapshot.blockNumber + 1n
	cursor.blockHash = snapshot.blockHash
	cursor.reportIds = pending.map(report => report.id)
	const selected = pending[0]
	if (selected === undefined) return undefined
	// Returned funding and dispute proceeds land in the sponsor's OpenOracle balance, which the
	// sponsor can withdraw at any time. Only stakes still locked in pending games are committed.
	const stakes = pending.map(report => report.stake)
	const weth = stakes.reduce((sum, stake) => sum + stake.weth, 0n)
	const rep = stakes.reduce((sum, stake) => sum + stake.rep, 0n)
	const { id, oracle, game, helper, maxSettlementBaseFee } = selected
	return { id, oracle, game, helper, maxSettlementBaseFee, exposureKnown: weth === 0n || snapshot.acceptedPrice > 0n, reservedRep: rep + (weth * snapshot.acceptedPrice) / 10n ** 18n }
}

async function loadReport(client: ReadClient, snapshot: SecurityPoolCapitalSnapshot, id: bigint) {
	const blockNumber = snapshot.blockNumber
	const feed = { abi: sharedPoolPriceFeedAbi, address: snapshot.priceFeed, blockNumber }
	if ((await client.readContract({ ...feed, functionName: 'reportOutcome', args: [id] })) !== 0n) return undefined
	const [sponsor, maxSettlementBaseFee] = await client.readContract({ ...feed, functionName: 'reportCandidates', args: [id] })
	if (sponsor.toLowerCase() !== snapshot.owner.toLowerCase()) throw new Error('Report sponsor index mismatch')
	const oracle = await client.readContract({ ...feed, functionName: 'openOracle' })
	const game = await client.readContract({ address: oracle, abi: openOracleAbi, functionName: 'storedGame', args: [id], blockNumber })
	const helper = await client.readContract({ address: oracle, abi: openOracleAbi, functionName: 'storedHelper', args: [id], blockNumber })
	const reportCallback = await client.readContract({ ...feed, functionName: 'reportCallback' })
	// The feed creates its reports and binds its implementation's settlement callback relay.
	if (game[16].toLowerCase() !== reportCallback.toLowerCase() || helper[0].toLowerCase() !== snapshot.priceFeed.toLowerCase() || game[5].toLowerCase() === game[11].toLowerCase()) throw new Error('Report feed binding mismatch')
	// While the sponsor is still the unsettled report's current reporter, its stake is locked in the game.
	const ownReport = game[4] === 0n && game[2].toLowerCase() === sponsor.toLowerCase()
	return { id, oracle, game, helper, maxSettlementBaseFee, stake: { weth: ownReport ? game[0] : 0n, rep: ownReport ? game[1] : 0n } }
}
