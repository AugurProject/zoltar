import { literalContainsPattern } from './like-pattern.ts'
import type { SQL } from 'bun'

export const tradingCatalogRows = async (sql: SQL, query: { readonly chainId: number; readonly asOfBlock: string; readonly search?: string | undefined; readonly limit: number; readonly offset: number }) => {
	const { chainId, asOfBlock, search, limit, offset } = query
	const pattern = search === undefined ? undefined : literalContainsPattern(search)
	return await sql`
		WITH markets AS (
			SELECT DISTINCT ON (market.pair_address) market.*
			FROM amm_markets market
			WHERE market.chain_id = ${chainId} AND market.canonical AND market.block_number <= ${asOfBlock}
			ORDER BY market.pair_address, market.block_number DESC, market.log_index DESC
		)
		, page AS MATERIALIZED (
		 SELECT market.*, question.question_id, question.title AS question_title,
		  price.yes_reserve_atto_shares, price.no_reserve_atto_shares, price.conditional_yes_bps, price.conditional_no_bps,
		  price.block_number AS price_block_number, price.timestamp AS price_timestamp

		FROM markets market
		LEFT JOIN pools pool ON pool.chain_id = market.chain_id AND pool.pool_address = market.pool_address AND pool.canonical
		LEFT JOIN questions question ON question.chain_id = pool.chain_id AND question.question_id = pool.question_id AND question.canonical
		LEFT JOIN LATERAL (
			SELECT snapshot.*, block.timestamp FROM amm_price_snapshots snapshot
			JOIN blocks block ON block.chain_id = snapshot.chain_id AND block.hash = snapshot.block_hash
			WHERE snapshot.chain_id = market.chain_id AND snapshot.pair_address = market.pair_address AND snapshot.canonical
				AND snapshot.block_number <= ${asOfBlock}
			ORDER BY snapshot.block_number DESC, snapshot.log_index DESC LIMIT 1
		) price ON true
		WHERE (${search ?? null}::text IS NULL OR market.pair_address ILIKE ${pattern ?? null}
			OR market.pool_address ILIKE ${pattern ?? null}
			OR question.title ILIKE ${pattern ?? null})
		ORDER BY price.block_number DESC NULLS LAST, market.block_number DESC, market.pair_address
		LIMIT ${limit} OFFSET ${offset}
		)

		SELECT market.pair_address, market.pool_address, market.share_token_address,
			market.universe_id::text, market.fee_bps::text, market.question_id::text, market.question_title AS question_title,
			(SELECT state.read_result->'collateral' FROM entity_state_snapshots state
			 WHERE state.chain_id = market.chain_id AND state.entity_identity = market.pool_address
				AND state.entity_type = 'pool' AND state.canonical AND state.read_status = 'success' AND state.block_number <= ${asOfBlock}
			 ORDER BY state.block_number DESC, state.observed_at DESC LIMIT 1) AS collateral,
			market.yes_reserve_atto_shares::text, market.no_reserve_atto_shares::text,
			market.conditional_yes_bps::text, market.conditional_no_bps::text,
			market.price_block_number::text AS price_block_number, market.price_timestamp AS price_timestamp,
			COALESCE(activity.swap_count, 0)::integer AS swap_count,
			COALESCE(activity.liquidity_event_count, 0)::integer AS liquidity_event_count,
			COALESCE(activity.lp_holder_count, 0)::integer AS lp_holder_count,
			COALESCE(activity.yes_fee_numerator, 0)::text AS yes_fee_numerator,
			COALESCE(activity.no_fee_numerator, 0)::text AS no_fee_numerator
		FROM page market
		LEFT JOIN LATERAL (
			SELECT count(*) FILTER (WHERE event.event_name = 'Swap') AS swap_count,
				count(*) FILTER (WHERE event.event_name IN ('LiquidityInitialized', 'LiquidityAdded', 'LiquidityRemoved')) AS liquidity_event_count,
				(SELECT count(*) FROM (
					SELECT movement.address
					FROM (
						SELECT lower(transfer.event_data->>'to') AS address, (transfer.event_data->>'value')::numeric AS delta
						FROM amm_trade_events transfer
						WHERE transfer.chain_id = market.chain_id AND transfer.market_address = market.pair_address
							AND transfer.canonical AND transfer.event_name = 'Transfer' AND transfer.block_number <= ${asOfBlock}
						UNION ALL
						SELECT lower(transfer.event_data->>'from'), -(transfer.event_data->>'value')::numeric
						FROM amm_trade_events transfer
						WHERE transfer.chain_id = market.chain_id AND transfer.market_address = market.pair_address
							AND transfer.canonical AND transfer.event_name = 'Transfer' AND transfer.block_number <= ${asOfBlock}
					) movement
					WHERE movement.address NOT IN ('0x0000000000000000000000000000000000000000', '0x0000000000000000000000000000000000000001')
					GROUP BY movement.address HAVING sum(movement.delta) > 0
				) holder) AS lp_holder_count,
				COALESCE(sum(((event.event_data->>'amountIn')::numeric * (event.event_data->>'feeBps')::numeric)) FILTER (WHERE event.event_name = 'Swap' AND (event.event_data->>'yesForNo')::boolean = true), 0) AS yes_fee_numerator,
				COALESCE(sum(((event.event_data->>'amountIn')::numeric * (event.event_data->>'feeBps')::numeric)) FILTER (WHERE event.event_name = 'Swap' AND (event.event_data->>'yesForNo')::boolean = false), 0) AS no_fee_numerator
			FROM amm_trade_events event
			WHERE event.chain_id = market.chain_id AND event.market_address = market.pair_address AND event.canonical
				AND event.block_number <= ${asOfBlock}
		) activity ON true
		ORDER BY market.price_block_number DESC NULLS LAST, market.block_number DESC, market.pair_address
	`
}
