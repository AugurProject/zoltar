import { useMintQuote } from './useMintQuote.js'
import { getActiveBackend } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { estimateBudgetSpend, estimateBudgetMint } from '../../protocol/minting.js'
import { collateralAsset } from '../../protocol/collateral.js'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { capSubmissionDeadline } from '../../protocol/submissionWindow.js'
import * as workflowCopy from '../../copy/workflows.js'
import { useEffect, useState } from 'preact/hooks'
import { tryParseNonNegativeDecimalInput } from '@zoltar/ui-core-shared/forms/decimal.js'
import { marketAcceptsNewRisk, type LiquidityOperation, type LiveMarket } from '../../protocol/live.js'
import * as liquidityCopy from '../../copy/liquidity.js'
import type { LiveLiquidityServices } from '../LiveLiquidityControls.js'
import type { LiveWorkflowContext } from './liveTradingTypes.js'
import { useTransactionSubmission } from './useTransactionSubmission.js'
import { liquidityHoldingFeeBlocker } from '../../protocol/holdingFees.js'
import { liquiditySlippageBounds, minimumInitialCompleteSets } from '../../protocol/liquidity.js'
import { MINIMUM_LIQUIDITY, estimateLiquidity, type LiquidityPreview } from './liquidityEstimate.js'

const DEFAULT_MAXIMUM_INITIAL_LOCK_BPS = 100n

export function liquidityOperationAvailable(operation: LiquidityOperation, market: LiveMarket, nowSeconds: bigint) {
	return operation === 'remove' || marketAcceptsNewRisk(market, nowSeconds)
}

function poolInitialized(market: LiveMarket) {
	return market.pair !== undefined && market.lpTotalSupply > 0n
}

/** The operation a fresh liquidity view opens on: initialize an empty pool, otherwise add, or remove once the market stops taking new risk. */
function defaultLiquidityOperation(market: LiveMarket, nowSeconds: bigint): LiquidityOperation {
	if (!poolInitialized(market)) return 'initialize'
	return marketAcceptsNewRisk(market, nowSeconds) ? 'add' : 'remove'
}

/** The previewed amounts a liquidity transaction approves; its signed bounds are these adjusted by the slippage setting. */
function liquidityExpectation(estimate: LiquidityPreview) {
	if (estimate.operation === 'remove') return { expectedLiquidity: 0n, expectedYes: estimate.yesOut, expectedNo: estimate.noOut, expectedYesDeposit: 0n, expectedNoDeposit: 0n }
	return { expectedLiquidity: estimate.liquidity, expectedYes: 0n, expectedNo: 0n, expectedYesDeposit: estimate.yesUsed, expectedNoDeposit: estimate.noUsed }
}

export function useLiquidityWorkflowController({
	configuration,
	market: loadedMarket,
	balanceState,
	account,
	walletClient,
	externallyLocked,
	nowSeconds,
	settings,
	refresh,
	onKnownReceipt,
	executeWithCurrentWalletContext,
	createGuardedWalletWrite,
	onWorkflowLockChange,
	onMarketCreated,
	services,
}: LiveWorkflowContext &
	Readonly<{
		nowSeconds: bigint
		services: LiveLiquidityServices
		onMarketCreated?: ((pool: Address) => void) | undefined
	}>) {
	const [operation, setOperation] = useState<LiquidityOperation>(() => defaultLiquidityOperation(loadedMarket, nowSeconds))
	const [amount, setAmount] = useState('')
	const [probability, setProbability] = useState('50')
	const backend = getActiveBackend()
	const [lockAcceptance, setLockAcceptance] = useState<{ key: string; backend: typeof backend }>()
	const parsed = tryParseNonNegativeDecimalInput(amount.trim(), operation === 'remove' ? 18 : collateralAsset(loadedMarket).decimals)
	const market = useMintQuote(loadedMarket, parsed, operation !== 'remove')
	const parsedProbability = tryParseNonNegativeDecimalInput(probability.trim(), 2)
	const conditionalBps = parsedProbability !== undefined && parsedProbability > 0n && parsedProbability < 10_000n ? parsedProbability : undefined
	const transaction = useTransactionSubmission({
		operation: 'liquidity',
		label: liquidityCopy.liquidityTransaction,
		activityTitle: workflowCopy.formatLiquidityActivity(market.title),
		account,
		chainId: configuration.chainId,
		market: market.pool,
		walletClient,
		externallyLocked,
		onWorkflowLockChange,
		onKnownReceipt,
		failureFallback: liquidityCopy.transactionFailed,
	})
	const estimate = parsed === undefined ? undefined : estimateLiquidity(market, operation, parsed, conditionalBps)
	const initialEstimate = estimate?.operation === 'initialize' ? estimate : undefined
	const initialLockAboveDefault = initialEstimate !== undefined && MINIMUM_LIQUIDITY * 10_000n > (initialEstimate.liquidity + MINIMUM_LIQUIDITY) * DEFAULT_MAXIMUM_INITIAL_LOCK_BPS
	const acceptanceKey =
		initialEstimate === undefined
			? undefined
			: [account, configuration.chainId, configuration.router, configuration.factory, market.pool, market.pair, amount, conditionalBps, initialEstimate.liquidity, initialEstimate.yesUsed, initialEstimate.noUsed, market.mintQuote?.cash, market.mintQuote?.fee, settings.slippageBps, settings.validityMinutes].join(':')
	const initialLockAccepted = acceptanceKey !== undefined && lockAcceptance?.key === acceptanceKey && lockAcceptance.backend === backend
	useEffect(() => {
		setLockAcceptance(current => (current !== undefined && current.key === acceptanceKey && current.backend === backend ? current : undefined))
	}, [acceptanceKey, backend])
	const maximumInitialLockBps = operation === 'initialize' && !initialLockAccepted ? DEFAULT_MAXIMUM_INITIAL_LOCK_BPS : undefined
	// An override accepts this exact fraction. Slippage must not lower the LP supply and silently enlarge the lock.
	const minimumInitialLiquidity = initialLockAccepted ? initialEstimate?.liquidity : undefined
	const bounds = estimate === undefined ? undefined : liquiditySlippageBounds({ ...liquidityExpectation(estimate), maximumInitialLockBps, minimumInitialLiquidity }, settings.slippageBps)
	let previewBlocker: string | undefined
	const mintBlocker = operation === 'remove' ? undefined : market.mintQuoteError
	const mintAmount = operation === 'remove' || parsed === undefined ? undefined : estimateBudgetMint(market, parsed)
	if (initialLockAboveDefault && !initialLockAccepted) previewBlocker = liquidityCopy.lockLimitExceeded
	else if (mintBlocker !== undefined) previewBlocker = mintBlocker
	else if (mintAmount !== undefined && mintAmount > market.availableMintingCapacityAttoEth) previewBlocker = liquidityCopy.mintingCapacityExceeded
	else if (estimate === undefined || bounds === undefined) {
		if (parsed !== undefined && parsed > 0n) previewBlocker = operation === 'remove' ? liquidityCopy.removalAmountTooSmall : liquidityCopy.initialAmountTooSmall
	} else if (estimate.operation !== 'remove')
		previewBlocker = liquidityHoldingFeeBlocker(market, mintAmount ?? 0n, bounds.maximumYesDeposit, bounds.maximumNoDeposit, capSubmissionDeadline(market, estimate.operation, nowSeconds + settings.validityMinutes * 60n), {
			completeSetShares: estimate.completeSets,
			yesUsed: estimate.yesUsed,
			noUsed: estimate.noUsed,
		})
	const initialized = poolInitialized(market)
	const acceptsNewRisk = marketAcceptsNewRisk(market, nowSeconds)
	useEffect(() => {
		if (transaction.workflowLocked) return
		let next: LiquidityOperation | undefined
		if (initialized && operation === 'initialize') next = acceptsNewRisk ? 'add' : 'remove'
		else if (!initialized && operation !== 'initialize') next = 'initialize'
		else if (initialized && operation === 'add' && !acceptsNewRisk) next = 'remove'
		if (next === undefined) return
		setOperation(next)
		setAmount('')
	}, [acceptsNewRisk, initialized, operation, transaction.workflowLocked])

	async function submit() {
		if (walletClient === undefined || account === undefined || transaction.workflowLocked || balanceState !== 'ready') return
		if (estimate === undefined || previewBlocker !== undefined) return
		if (!liquidityOperationAvailable(operation, market, nowSeconds)) {
			transaction.dispatchWorkflow({ type: 'failed', operation: 'liquidity', message: liquidityCopy.closedToAdditions })
			return
		}
		await transaction.submit({
			prepare: async () => {
				await executeWithCurrentWalletContext(account, 'Wallet network changed. Switch back before submitting.', 'Wallet account changed. Reconnect and try again.', async () => undefined)
				return {
					market,
					operation,
					amount: estimate.amount,
					conditionalYesBps: conditionalBps ?? 5_000n,
					deadline: { validityMinutes: settings.validityMinutes },
					slippageBps: settings.slippageBps,
					...liquidityExpectation(estimate),
					maximumInitialLockBps,
					minimumInitialLiquidity,
				}
			},
			send: async (prepared, requestSignature) => {
				const guarded = createGuardedWalletWrite(account, 'Wallet network changed while the transaction was checked. Reconnect and try again.', 'Wallet account changed while the transaction was checked. Reconnect and try again.')
				// submitFreshLiquidity re-simulates at the latest block and keeps the approved minimums.
				return await services.submitFreshLiquidity(walletClient, configuration, account, prepared, async write => await guarded(async () => await requestSignature(write)))
			},
			afterSlippageRejected: async () => await refresh({ background: true }),
			afterConfirmed: async prepared => {
				setAmount('')
				// Initializing a pool without a pair deployed its market, so the caller knows this market was created here.
				if (prepared.operation === 'initialize' && prepared.market.pair === undefined) onMarketCreated?.(prepared.market.pool)
				await refresh()
			},
		})
	}

	return {
		market,
		operation,
		amount,
		probability,
		initialLockAboveDefault,
		initialLockAccepted,
		minimumCompleteSets: operation !== 'initialize' || conditionalBps === undefined ? undefined : minimumInitialCompleteSets(DEFAULT_MAXIMUM_INITIAL_LOCK_BPS, conditionalBps),
		parsed,
		conditionalBps,
		estimate,
		/** The minimums and maximums the transaction signs for this estimate, shown in the preview. */
		bounds,
		requiredSpend: parsed === undefined || operation === 'remove' ? parsed : estimateBudgetSpend(market, parsed),
		previewBlocker,
		transaction,
		selectOperation(next: LiquidityOperation) {
			if (!transaction.invalidate()) return
			setLockAcceptance(undefined)
			if (next !== operation) setAmount('')
			setOperation(next)
		},
		updateAmount(value: string) {
			if (!transaction.invalidate()) return
			setLockAcceptance(undefined)
			setAmount(value)
		},
		updateProbability(value: string) {
			if (!transaction.invalidate()) return
			setLockAcceptance(undefined)
			setProbability(value)
		},
		acceptInitialLock(accepted: boolean) {
			if (!transaction.invalidate()) return
			setLockAcceptance(accepted && initialLockAboveDefault && acceptanceKey !== undefined ? { key: acceptanceKey, backend } : undefined)
		},
		submit,
	}
}
