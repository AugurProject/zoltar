import { MINIMUM_LIQUIDITY } from '@zoltar/trading-shared/trading/math'
import { ceilDiv } from '@zoltar/core-shared/math/bigint'
import { requireTokenMintFunding } from './minting.js'
import { tokenFunded } from './collateral.js'
import { simulateLiquidity, type LiquidityOperation } from './liquiditySimulation.js'
import { requireFreshSubmissionWindow } from './submissionWindow.js'
import type { Address, WalletClient } from '@zoltar/core-shared/evm/ethereum'
import { tradingContracts } from '../generated/contractArtifact.js'
import type { DeploymentConfiguration } from './config.js'
import { loadTransactionFeeMarket, liquidityHoldingFeeBlocker } from './holdingFees.js'
import type { LiveMarket } from './liveMarket.js'
import { maximumAfterSlippage, minimumAfterSlippage, retainApprovedMaximum, retainApprovedMinimum, latestBlockIdentity, type GuardedWalletWrite, type TransactionExpiry } from './tradeQuote.js'

const pair = tradingContracts['contracts/trading/TwoWayConstantProductPair.sol'].TwoWayConstantProductPair
const router = tradingContracts['contracts/trading/TwoWayConstantProductRouter.sol'].TwoWayConstantProductRouter
export type { LiquidityOperation } from './liquiditySimulation.js'

/** The amounts approved in the local preview; a relative expiry starts at submission. */
export type LiquidityApproval = Readonly<{
	market: LiveMarket
	operation: LiquidityOperation
	amount: bigint
	conditionalYesBps: bigint
	deadline: TransactionExpiry
	slippageBps: bigint
	expectedLiquidity: bigint
	expectedYes: bigint
	expectedNo: bigint
	expectedYesDeposit: bigint
	expectedNoDeposit: bigint
	maximumInitialLockBps?: bigint | undefined
	/** Exact LP floor accepted for a first deposit whose permanent lock exceeds the UI default. */
	minimumInitialLiquidity?: bigint | undefined
}>

type LiquidityExpectation = Pick<LiquidityApproval, 'expectedLiquidity' | 'expectedYes' | 'expectedNo' | 'expectedYesDeposit' | 'expectedNoDeposit' | 'maximumInitialLockBps' | 'minimumInitialLiquidity'>

/** A signed LP minimum enforces the accepted initial lock without restricting other initializers. */
function minimumInitialReserve(maximumLockBps: bigint) {
	if (maximumLockBps <= 0n || maximumLockBps > 10_000n) throw new Error('Enter a maximum lock above 0% and at most 100%')
	const threshold = ceilDiv(MINIMUM_LIQUIDITY * 10_000n, maximumLockBps)
	return threshold > MINIMUM_LIQUIDITY ? threshold : MINIMUM_LIQUIDITY + 1n
}
export function minimumInitialCompleteSets(maximumLockBps: bigint, yesBps: bigint) {
	if (yesBps <= 0n || yesBps >= 10_000n) throw new Error('Invalid initial price')
	const minority = yesBps < 5_000n ? yesBps : 10_000n - yesBps
	return ceilDiv(minimumInitialReserve(maximumLockBps) * (10_000n - minority), minority)
}
function initialLiquidityMinimum(expected: LiquidityExpectation, slippageBps: bigint) {
	let minimum = minimumAfterSlippage(expected.expectedLiquidity, slippageBps)
	if (expected.maximumInitialLockBps !== undefined) {
		const lockMinimum = minimumInitialReserve(expected.maximumInitialLockBps) - MINIMUM_LIQUIDITY
		if (lockMinimum > minimum) minimum = lockMinimum
	}
	if (expected.minimumInitialLiquidity !== undefined) {
		if (expected.minimumInitialLiquidity <= 0n) throw new Error('Minimum initial LP must be positive')
		if (expected.minimumInitialLiquidity > minimum) minimum = expected.minimumInitialLiquidity
	}
	return minimum
}

/** The bounds a liquidity transaction signs, from the previewed amounts and the slippage setting; the preview shows these same figures. */
export function liquiditySlippageBounds(expected: LiquidityExpectation, slippageBps: bigint) {
	return {
		minimumLiquidity: initialLiquidityMinimum(expected, slippageBps),
		maximumYesDeposit: maximumAfterSlippage(expected.expectedYesDeposit, slippageBps),
		maximumNoDeposit: maximumAfterSlippage(expected.expectedNoDeposit, slippageBps),
		minimumYesDeposit: minimumAfterSlippage(expected.expectedYesDeposit, slippageBps),
		minimumNoDeposit: minimumAfterSlippage(expected.expectedNoDeposit, slippageBps),
		minimumYes: minimumAfterSlippage(expected.expectedYes, slippageBps),
		minimumNo: minimumAfterSlippage(expected.expectedNo, slippageBps),
	}
}

export async function submitFreshLiquidity(client: WalletClient, configuration: DeploymentConfiguration, account: Address, quote: LiquidityApproval, guardedWrite: GuardedWalletWrite) {
	const refreshed = await simulateLiquidity(client, configuration, quote.market, account, quote.operation, quote.amount, quote.conditionalYesBps, quote.deadline, quote.slippageBps)
	const bounds = liquiditySlippageBounds(quote, quote.slippageBps)
	if (quote.operation === 'initialize') {
		const minimumLiquidity = retainApprovedMinimum(bounds.minimumLiquidity, refreshed.expectedLiquidity, 'LP tokens')
		// Signed lower and upper deposit bounds protect the price even when a
		// different provider initializes the pair before this transaction lands.
		const maximumYes = retainApprovedMaximum(bounds.maximumYesDeposit, refreshed.expectedYesDeposit, 'YES deposit')
		const maximumNo = retainApprovedMaximum(bounds.maximumNoDeposit, refreshed.expectedNoDeposit, 'NO deposit')
		const minimumYes = retainApprovedMinimum(bounds.minimumYesDeposit, refreshed.expectedYesDeposit, 'YES deposit')
		const minimumNo = retainApprovedMinimum(bounds.minimumNoDeposit, refreshed.expectedNoDeposit, 'NO deposit')
		const initializedPairAddress = quote.market.pair
		return initializedPairAddress === undefined
			? await guardedWrite(async () => {
					await requireFreshSubmissionWindow(client, quote.market, quote.operation, refreshed.deadline)
					await requireTokenMintFunding(client, configuration, quote.market, account, refreshed.mintAttoEth, quote.amount)
					return tokenFunded(quote.market)
						? await client.writeContract({
								abi: router.abi,
								address: configuration.router,
								functionName: 'createPairAndInitializeWithCollateral',
								account,
								args: [quote.market.pool, refreshed.mintAttoEth, quote.conditionalYesBps, maximumYes, maximumNo, minimumYes, minimumNo, minimumLiquidity, account, refreshed.deadline, quote.amount],
							})
						: await client.writeContract({
								abi: router.abi,
								address: configuration.router,
								functionName: 'createPairAndInitializeWithEth',
								account,
								args: [quote.market.pool, refreshed.mintAttoEth, quote.conditionalYesBps, maximumYes, maximumNo, minimumYes, minimumNo, minimumLiquidity, account, refreshed.deadline],
								value: quote.amount,
							})
				})
			: await guardedWrite(async () => {
					await requireFreshSubmissionWindow(client, quote.market, quote.operation, refreshed.deadline)
					await requireTokenMintFunding(client, configuration, quote.market, account, refreshed.mintAttoEth, quote.amount)
					return tokenFunded(quote.market)
						? await client.writeContract({
								abi: router.abi,
								address: configuration.router,
								functionName: 'initializeWithCollateral',
								account,
								args: [initializedPairAddress, refreshed.mintAttoEth, quote.conditionalYesBps, maximumYes, maximumNo, minimumYes, minimumNo, minimumLiquidity, account, refreshed.deadline, quote.amount],
							})
						: await client.writeContract({
								abi: router.abi,
								address: configuration.router,
								functionName: 'initializeWithEth',
								account,
								args: [initializedPairAddress, refreshed.mintAttoEth, quote.conditionalYesBps, maximumYes, maximumNo, minimumYes, minimumNo, minimumLiquidity, account, refreshed.deadline],
								value: quote.amount,
							})
				})
	}
	const pairAddress = quote.market.pair
	if (pairAddress === undefined) throw new Error('The trading pool disappeared while the transaction was checked')
	if (quote.operation === 'add') {
		if (refreshed.operation !== 'add') throw new Error('Liquidity operation changed during revalidation')
		const minimumLiquidity = retainApprovedMinimum(bounds.minimumLiquidity, refreshed.expectedLiquidity, 'LP tokens')
		// Bound the deposit mix too: a swap toward even odds raises both the minority-side deposit and the minted LP.
		const maximumYes = retainApprovedMaximum(bounds.maximumYesDeposit, refreshed.expectedYesDeposit, 'YES deposit')
		const maximumNo = retainApprovedMaximum(bounds.maximumNoDeposit, refreshed.expectedNoDeposit, 'NO deposit')
		const block = await latestBlockIdentity(client)
		const feeMarket = await loadTransactionFeeMarket(client, quote.market, block.blockNumber, block.blockTimestamp)
		const feeBlocker = liquidityHoldingFeeBlocker(feeMarket, refreshed.mintAttoEth, maximumYes, maximumNo, refreshed.deadline, refreshed.result)
		if (feeBlocker !== undefined) throw new Error(feeBlocker)
		return await guardedWrite(async () => {
			await requireFreshSubmissionWindow(client, quote.market, quote.operation, refreshed.deadline)
			await requireTokenMintFunding(client, configuration, quote.market, account, refreshed.mintAttoEth, quote.amount)
			return tokenFunded(quote.market)
				? await client.writeContract({ abi: router.abi, address: configuration.router, functionName: 'addLiquidityWithCollateral', account, args: [pairAddress, refreshed.mintAttoEth, maximumYes, maximumNo, minimumLiquidity, account, refreshed.deadline, quote.amount] })
				: await client.writeContract({ abi: router.abi, address: configuration.router, functionName: 'addLiquidityWithEth', account, args: [pairAddress, refreshed.mintAttoEth, maximumYes, maximumNo, minimumLiquidity, account, refreshed.deadline], value: quote.amount })
		})
	}
	const minimumYes = retainApprovedMinimum(bounds.minimumYes, refreshed.expectedYes, 'YES')
	const minimumNo = retainApprovedMinimum(bounds.minimumNo, refreshed.expectedNo, 'NO')
	return await guardedWrite(async () => {
		await requireFreshSubmissionWindow(client, quote.market, quote.operation, refreshed.deadline)
		return await client.writeContract({ abi: pair.abi, address: pairAddress, functionName: 'removeLiquidity', account, args: [quote.amount, minimumYes, minimumNo, account, refreshed.deadline] })
	})
}
