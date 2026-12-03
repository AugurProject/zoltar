import { formatCurrencyInputBalance } from '@zoltar/ui-core-shared/lib/formatters.js'
import { estimateBudgetMint } from '../../protocol/minting.js'
import { attoSharesToCollateralAttoEth, collateralAttoEthToAttoShares } from '../../lib/shareValue.js'
import type { LiquidityOperation, LiveMarket } from '../../protocol/live.js'

import { MINIMUM_LIQUIDITY } from '@zoltar/trading-shared/trading/math'
export { MINIMUM_LIQUIDITY }
const BPS = 10_000n

type PoolState = Pick<LiveMarket, 'mintFees' | 'yesReserve' | 'noReserve' | 'lpTotalSupply' | 'settlementCollateralAttoEth' | 'shareTokenSupplyAttoShares' | 'requiresMintQuote' | 'mintQuote' | 'mintQuoteError'>

/**
 * What a liquidity operation moves, in one shape for both the wallet simulation and the public-state estimate.
 * Deposits mint complete sets from ETH and keep `invalidReturned`, `yesReturned`, and `noReturned` in the wallet;
 * a removal burns LP for `yesOut` and `noOut`.
 */
export type LiquidityPreview = Readonly<{ operation: 'initialize' | 'add'; amount: bigint; liquidity: bigint; completeSets: bigint; yesUsed: bigint; noUsed: bigint; invalidReturned: bigint; yesReturned: bigint; noReturned: bigint }> | Readonly<{ operation: 'remove'; amount: bigint; yesOut: bigint; noOut: bigint }>

function minimum(left: bigint, right: bigint) {
	return left < right ? left : right
}

/** Mirrors TwoWayConstantProductMath.initialLiquidityAmounts. */
function initialDeposit(completeSets: bigint, yesBps: bigint) {
	if (yesBps >= 5_000n) return { yesUsed: (completeSets * (BPS - yesBps)) / yesBps, noUsed: completeSets }
	return { yesUsed: completeSets, noUsed: (completeSets * yesBps) / (BPS - yesBps) }
}

/** Mirrors TwoWayConstantProductMath.proportionalDeposit for an equal YES and NO maximum. */
function proportionalDeposit(yesReserve: bigint, noReserve: bigint, completeSets: bigint) {
	if (noReserve <= yesReserve) return { yesUsed: completeSets, noUsed: (completeSets * noReserve) / yesReserve }
	return { yesUsed: (completeSets * yesReserve) / noReserve, noUsed: completeSets }
}

/**
 * A local liquidity preview from the last public pool state. It mirrors the router and pair arithmetic but
 * uses the loaded collateral projection and reserves. Its approved bounds are validated on chain at submission.
 * Undefined when the pool state cannot price the amount.
 */
export function estimateLiquidity(market: PoolState, operation: LiquidityOperation, amount: bigint, initialYesBps: bigint | undefined): LiquidityPreview | undefined {
	if (amount <= 0n) return undefined
	if (operation === 'remove') {
		if (market.lpTotalSupply === 0n || amount > market.lpTotalSupply) return undefined
		const yesOut = (market.yesReserve * amount) / market.lpTotalSupply
		const noOut = (market.noReserve * amount) / market.lpTotalSupply
		// The pair lets a dust position exit when only one side rounds to zero, and rejects a removal that returns nothing.
		return yesOut === 0n && noOut === 0n ? undefined : { operation, amount, yesOut, noOut }
	}
	const mintAmount = estimateBudgetMint(market, amount)
	const completeSets = mintAmount === undefined ? undefined : collateralAttoEthToAttoShares(mintAmount, market)
	if (completeSets === undefined || completeSets === 0n) return undefined
	if (operation === 'initialize') {
		if (initialYesBps === undefined || initialYesBps <= 0n || initialYesBps >= BPS) return undefined
		const { yesUsed, noUsed } = initialDeposit(completeSets, initialYesBps)
		const scale = minimum(yesUsed, noUsed)
		if (yesUsed === 0n || noUsed === 0n || scale <= MINIMUM_LIQUIDITY) return undefined
		return { operation, amount, liquidity: scale - MINIMUM_LIQUIDITY, completeSets, yesUsed, noUsed, invalidReturned: completeSets, yesReturned: completeSets - yesUsed, noReturned: completeSets - noUsed }
	}
	if (market.yesReserve === 0n || market.noReserve === 0n || market.lpTotalSupply === 0n) return undefined
	const { yesUsed, noUsed } = proportionalDeposit(market.yesReserve, market.noReserve, completeSets)
	const liquidity = minimum((yesUsed * market.lpTotalSupply) / market.yesReserve, (noUsed * market.lpTotalSupply) / market.noReserve)
	if (yesUsed === 0n || noUsed === 0n || liquidity === 0n) return undefined
	return { operation, amount, liquidity, completeSets, yesUsed, noUsed, invalidReturned: completeSets, yesReturned: completeSets - yesUsed, noReturned: completeSets - noUsed }
}

/**
 * Approximate ETH value of YES and NO shares at the pool's current conditional price: each YES is worth the YES
 * price and each NO the rest, scaled by the pool's collateral per share. It assumes a valid resolution.
 */
export function outcomeSharesValueAttoEth(market: PoolState, yes: bigint, no: bigint) {
	if (market.yesReserve + market.noReserve === 0n) return undefined
	const weighted = yes * market.noReserve + no * market.yesReserve
	return attoSharesToCollateralAttoEth(weighted / (market.yesReserve + market.noReserve), market)
}

/** Show tiny positive locks without presenting a rounded percentage as the actual fraction. */
export function formatInitialLockPercent(initialSupply: bigint) {
	if (initialSupply <= MINIMUM_LIQUIDITY) throw new Error('Initial supply must exceed the permanent LP lock')
	const numerator = MINIMUM_LIQUIDITY * 100n * 1_000_000n
	const shown = numerator / initialSupply
	if (shown === 0n) return '<0.000001%'
	const prefix = numerator % initialSupply === 0n ? '' : '≈ '
	return `${prefix}${formatCurrencyInputBalance(shown, 6)}%`
}
