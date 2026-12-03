import type { SQL } from 'bun'

export type TradingDetailQuery = {
	readonly chainId: number
	readonly market: string
	readonly asOfBlock: string
	readonly asOfTimestamp: string
	readonly cursorBlock: string
	readonly cursorLog: number
	readonly cursorTx: string
	readonly queryLimit: number
}

export const tradingDetailData = async (sql: SQL, query: TradingDetailQuery) => {
	const { chainId, market, asOfBlock, asOfTimestamp, cursorBlock, cursorLog, cursorTx, queryLimit } = query
	const events = await sql`
		SELECT event.*, block.timestamp AS block_timestamp,
			EXTRACT(EPOCH FROM block.timestamp)::bigint::text AS timestamp_seconds
		FROM amm_trade_events event JOIN blocks block ON block.chain_id = event.chain_id AND block.hash = event.block_hash
		WHERE event.chain_id = ${chainId} AND event.market_address = ${market} AND event.canonical
			AND (event.event_name <> 'Swap' OR (event.event_data ? 'yesForNo' AND event.event_data ? 'amountIn'
				AND event.event_data ? 'amountOut' AND event.event_data ? 'resultingYesReserve' AND event.event_data ? 'resultingNoReserve'))
			AND (event.event_name <> 'Sync' OR (event.event_data ? 'yesReserve' AND event.event_data ? 'noReserve'))
			AND (event.block_number, event.log_index, event.tx_hash) < (${cursorBlock}::bigint, ${cursorLog}::integer, ${cursorTx})
		ORDER BY event.block_number DESC, event.log_index DESC, event.tx_hash DESC LIMIT ${queryLimit}
	`
	const observations = await sql`
		WITH window_observations AS (
			SELECT EXTRACT(EPOCH FROM block.timestamp)::bigint::text AS timestamp_seconds,
				event.event_data->>'noReserve' AS numerator, event.event_data->>'yesReserve' AS denominator,
				event.block_number, event.tx_hash, event.log_index
			FROM amm_trade_events event JOIN blocks block ON block.chain_id = event.chain_id AND block.hash = event.block_hash
			WHERE event.chain_id = ${chainId} AND event.market_address = ${market} AND event.canonical
				AND event.event_name = 'Sync' AND event.event_data ? 'yesReserve' AND event.event_data ? 'noReserve'
				AND event.block_number <= ${asOfBlock}
				AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 604800)
		), prior_observation AS (
			SELECT EXTRACT(EPOCH FROM block.timestamp)::bigint::text AS timestamp_seconds,
				event.event_data->>'noReserve' AS numerator, event.event_data->>'yesReserve' AS denominator,
				event.block_number, event.tx_hash, event.log_index
			FROM amm_trade_events event JOIN blocks block ON block.chain_id = event.chain_id AND block.hash = event.block_hash
			WHERE event.chain_id = ${chainId} AND event.market_address = ${market} AND event.canonical
				AND event.event_name = 'Sync' AND event.event_data ? 'yesReserve' AND event.event_data ? 'noReserve'
				AND event.block_number <= ${asOfBlock}
				AND block.timestamp < to_timestamp(${asOfTimestamp}::numeric - 604800)
			ORDER BY event.block_number DESC, event.log_index DESC LIMIT 1
		)
		SELECT * FROM (
			SELECT * FROM (SELECT * FROM window_observations UNION ALL SELECT * FROM prior_observation) candidate
			ORDER BY block_number DESC, log_index DESC, tx_hash DESC LIMIT 10001
		) retained ORDER BY block_number, log_index, tx_hash
	`
	const summaries = await sql`
		SELECT
			count(*) FILTER (WHERE event.event_name = 'Swap' AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 86400))::integer AS swaps_24h,
			count(*) FILTER (WHERE event.event_name = 'Swap' AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 604800))::integer AS swaps_7d,
			COALESCE(sum((event.event_data->>'amountIn')::numeric) FILTER (WHERE event.event_name = 'Swap' AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 86400)), 0)::text AS input_volume_24h,
			COALESCE(sum((event.event_data->>'amountIn')::numeric) FILTER (WHERE event.event_name = 'Swap' AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 604800)), 0)::text AS input_volume_7d,
			COALESCE(sum(((event.event_data->>'amountIn')::numeric * (event.event_data->>'feeBps')::numeric)) FILTER (WHERE event.event_name = 'Swap' AND (event.event_data->>'yesForNo')::boolean = true AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 86400)), 0)::text AS yes_fee_numerator_24h,
			COALESCE(sum(((event.event_data->>'amountIn')::numeric * (event.event_data->>'feeBps')::numeric)) FILTER (WHERE event.event_name = 'Swap' AND (event.event_data->>'yesForNo')::boolean = false AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 86400)), 0)::text AS no_fee_numerator_24h,
			COALESCE(sum(((event.event_data->>'amountIn')::numeric * (event.event_data->>'feeBps')::numeric)) FILTER (WHERE event.event_name = 'Swap' AND (event.event_data->>'yesForNo')::boolean = true AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 604800)), 0)::text AS yes_fee_numerator_7d,
			COALESCE(sum(((event.event_data->>'amountIn')::numeric * (event.event_data->>'feeBps')::numeric)) FILTER (WHERE event.event_name = 'Swap' AND (event.event_data->>'yesForNo')::boolean = false AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 604800)), 0)::text AS no_fee_numerator_7d,
			count(*) FILTER (WHERE event.event_name IN ('LiquidityInitialized', 'LiquidityAdded', 'LiquidityRemoved') AND block.timestamp >= to_timestamp(${asOfTimestamp}::numeric - 604800))::integer AS liquidity_events_7d
		FROM amm_trade_events event JOIN blocks block ON block.chain_id = event.chain_id AND block.hash = event.block_hash
		WHERE event.chain_id = ${chainId} AND event.market_address = ${market} AND event.canonical
			AND event.block_number <= ${asOfBlock}
			AND (event.event_name <> 'Swap' OR (event.event_data ? 'amountIn' AND event.event_data ? 'feeBps'
				AND event.event_data ? 'resultingYesReserve' AND event.event_data ? 'resultingNoReserve'))
			AND (event.event_name <> 'Sync' OR (event.event_data ? 'yesReserve' AND event.event_data ? 'noReserve'))
	`
	const lpPositions = await sql`
		WITH transfers AS (
			SELECT lower(event.event_data->>'from') AS from_address, lower(event.event_data->>'to') AS to_address,
				(event.event_data->>'value')::numeric AS amount
			FROM amm_trade_events event
			WHERE event.chain_id = ${chainId} AND event.market_address = ${market} AND event.canonical
				AND event.block_number <= ${asOfBlock}
				AND event.event_name = 'Transfer' AND event.event_data ? 'from' AND event.event_data ? 'to' AND event.event_data ? 'value'
		), deltas AS (
			SELECT to_address AS address, amount AS received_liquidity, 0::numeric AS sent_liquidity, amount AS balance_delta
			FROM transfers WHERE to_address NOT IN ('0x0000000000000000000000000000000000000000', '0x0000000000000000000000000000000000000001')
			UNION ALL
			SELECT from_address, 0::numeric, amount, -amount
			FROM transfers WHERE from_address NOT IN ('0x0000000000000000000000000000000000000000', '0x0000000000000000000000000000000000000001')
		)
		SELECT delta.address, sum(delta.received_liquidity)::text AS received_liquidity,
			sum(delta.sent_liquidity)::text AS sent_liquidity,
			CASE WHEN sum(delta.balance_delta) >= 0 THEN sum(delta.balance_delta)::text END AS balance,
			sum(delta.balance_delta)::text AS observed_balance_delta
		FROM deltas delta
		GROUP BY delta.address
		HAVING sum(delta.balance_delta) <> 0
		ORDER BY sum(delta.balance_delta) DESC, delta.address
		LIMIT 250
	`
	return { events, observations, summaries, lpPositions }
}
