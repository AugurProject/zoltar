import { estimatePurchaseCharges } from '../protocol/minting.js'
import { ETH_GAS_RESERVE_ATTO_ETH } from '@zoltar/ui-core-shared/lib/ethGasReserve.js'
import * as collateralCopy from '../copy/collateral.js'
import { walletConnectionRequired } from '@zoltar/ui-core-shared/copy/common.js'
import { collateralAsset, tokenFunded, formatCollateralAmount } from '../protocol/collateral.js'
import { useCollateralFunding } from './live/useCollateralFunding.js'
import { CollateralFundingControls } from './CollateralFundingControls.js'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { submissionWindowBlocker } from '../protocol/submissionWindow.js'
import { UserMessage } from '@zoltar/ui-core-shared/components/UserMessage.js'
import { WarningSurface } from '@zoltar/ui-core-shared/components/WarningSurface.js'
import { FormField } from '@zoltar/ui-core-shared/components/FormField.js'
import { ReadOnlyDetailAccordion } from '@zoltar/ui-core-shared/components/ReadOnlyDetailAccordion.js'
import { formatCurrencyInputBalance } from '@zoltar/ui-core-shared/lib/formatters.js'
import { getAmountInputErrorMessage, validateAmountInput } from '@zoltar/ui-core-shared/forms/amountInput.js'
import { formatCompleteSetWithValue, formatLpQuantity, formatLpWithValue, formatOutcomeQuantity, formatOutcomeWithValue, shareOutcome } from '../lib/shareValue.js'
import type { WalletSummaryState } from '../lib/walletSummaryState.js'
import { formatSlippagePercent } from '../lib/tradeSettings.js'
import { marketNewRiskBlocker, marketSettlementPath, submitFreshLiquidity, type LiveMarket } from '../protocol/live.js'
import * as appCopy from '../copy/app.js'
import * as workflowCopy from '../copy/workflows.js'
import * as liquidityCopy from '../copy/liquidity.js'
import * as settingsCopy from '../copy/tradeSettings.js'
import { useId } from 'preact/hooks'
import { DataGrid } from '@zoltar/ui-core-shared/components/DataGrid.js'
import { FormInput } from '@zoltar/ui-core-shared/components/FormInput.js'
import { MetricField } from '@zoltar/ui-core-shared/components/MetricField.js'
import type { LiveWorkflowPanelProps } from './live/liveTradingTypes.js'
import { BalanceLoadError } from './LiveTradingTransactionUi.js'
import { liquidityOperationAvailable, useLiquidityWorkflowController } from './live/useLiquidityWorkflowController.js'
import { liquidityShortfallReason, resolveLiquidityAvailability } from './live/actionAvailability.js'
import { panelWalletStep, QuotedTransactionPanel } from './QuotedTransactionPanel.js'
import { LpHolding, OutcomeHoldingItem } from './OutcomeHolding.js'
import { MINIMUM_LIQUIDITY, formatInitialLockPercent, outcomeSharesValueAttoEth, type LiquidityPreview } from './live/liquidityEstimate.js'
import type { liquiditySlippageBounds } from '../protocol/liquidity.js'
import { operationOption } from './live/operationOption.js'
import { OperationSwitcher } from './OperationSwitcher.js'

type LiquidityBounds = ReturnType<typeof liquiditySlippageBounds>

export type LiveLiquidityServices = Readonly<{
	submitFreshLiquidity: typeof submitFreshLiquidity
}>

export const liveLiquidityServices: LiveLiquidityServices = {
	submitFreshLiquidity,
}

export function LiveLiquidityControls({
	balances,
	balanceError,
	networkMismatchReason,
	walletEthAttoEth,
	walletEthStatus,
	wallet,
	nowSeconds,
	retryBalances,
	services = liveLiquidityServices,
	onMarketCreated,
	...context
}: LiveWorkflowPanelProps &
	Readonly<{
		walletEthAttoEth: bigint | undefined
		/** The wallet ETH read behind `walletEthAttoEth`; a deposit waits for it instead of skipping the funds check. */
		walletEthStatus: WalletSummaryState['status']
		nowSeconds: bigint
		services?: LiveLiquidityServices
		/** Called with the pool once this panel's own transaction that created its market confirms. */
		onMarketCreated?: ((pool: Address) => void) | undefined
	}>) {
	const { market, balanceState, account, walletClient, settings } = context
	const controller = useLiquidityWorkflowController({ ...context, nowSeconds, services, onMarketCreated })
	const { operation, amount, probability, parsed, conditionalBps, estimate, bounds, previewBlocker, transaction, selectOperation, updateAmount, updateProbability, submit } = controller
	const { state, workflowLocked } = transaction
	let required = parsed
	if (parsed !== undefined && operation !== 'remove' && tokenFunded(market)) required = controller.requiredSpend
	const funding = useCollateralFunding(market, required, { ...context, nowSeconds }, operation !== 'remove')
	const fundingBalance = tokenFunded(market) ? funding.balance : walletEthAttoEth
	const asset = collateralAsset(market)
	let gasReason: string | undefined
	if (tokenFunded(market) && account !== undefined) {
		if (walletEthAttoEth === undefined) gasReason = walletEthStatus === 'error' ? collateralCopy.nativeBalanceUnavailable : collateralCopy.nativeBalanceLoading
		else if (walletEthAttoEth < ETH_GAS_RESERVE_ATTO_ETH) gasReason = collateralCopy.gasRequired
	}
	const closedForAdding = !liquidityOperationAvailable('add', market, nowSeconds)
	const newRiskBlocker = marketNewRiskBlocker(market, nowSeconds)
	const walletConnected = account !== undefined && walletClient !== undefined
	const amountDecimals = operation === 'remove' ? 18 : asset.decimals
	// A typed amount that cannot be read says what is wrong with it: a stray separator, too many decimals, or not a number.
	const amountFormatError = getAmountInputErrorMessage(validateAmountInput(amount, { decimals: amountDecimals }), { decimals: amountDecimals })
	const availability = resolveLiquidityAvailability({
		walletConnected,
		networkMismatchReason,
		balanceState,
		operation,
		submissionBlocker: submissionWindowBlocker(market, operation, nowSeconds),
		marketClosed: closedForAdding,
		newRiskBlocker,
		requestedAmount: required,
		amountError: amountFormatError,
		walletEthAttoEth: fundingBalance,
		walletEthStatus: tokenFunded(market) ? funding.balanceState : walletEthStatus,
		tokenFunded: tokenFunded(market),
		tokenSymbol: asset.symbol,
		lpBalance: balances?.lp,
		initializePriceValid: conditionalBps !== undefined,
		workflowLocked,
		previewBlocker,
	})
	const walletStep = panelWalletStep(wallet, walletConnected && networkMismatchReason === undefined, workflowLocked)
	const fieldId = useId()
	const amountId = `${fieldId}-amount`
	const probabilityId = `${fieldId}-probability`
	const probabilityInvalid = operation === 'initialize' && probability.trim() !== '' && conditionalBps === undefined
	let actionLabel = liquidityCopy.addLiquidityAction
	// Without a trading pool the first deposit also creates the market, in the same transaction.
	if (operation === 'initialize') actionLabel = market.pair === undefined ? liquidityCopy.createMarketAndAddLiquidityAction : liquidityCopy.initializeLiquidityAction
	else if (operation === 'remove') actionLabel = liquidityCopy.removeLiquidityAction
	// A zero is marked invalid with its reason too; an amount the wallet cannot fund says so at the field as well as the action.
	const amountError = amount.trim() === '' ? undefined : (amountFormatError ?? liquidityShortfallReason(operation, required, fundingBalance, balances?.lp, tokenFunded(market), asset.symbol))
	// Creating or adding to a closed market cannot happen, so its inputs rest disabled beside the action's reason.
	const inputsDisabled = workflowLocked || funding.pending || (operation !== 'remove' && closedForAdding)
	let amountHint: string | undefined
	if (operation === 'remove' && balances !== undefined) amountHint = workflowCopy.formatHolding(formatLpWithValue(balances.lp, market, 4, 'down'))
	else if (operation !== 'remove' && fundingBalance !== undefined) amountHint = workflowCopy.formatWalletBalance(formatCollateralAmount(fundingBalance, market))
	// Max removes the exact LP balance, so a full withdrawal never leaves a rounding remainder behind.
	const removableLp = operation === 'remove' && balances !== undefined && balances.lp > 0n ? balances.lp : undefined
	const initialized = market.pair !== undefined && market.lpTotalSupply > 0n
	// An initialized pool can never be initialized again, so the option is removed rather than disabled.
	const operationOptions = [
		...(initialized ? [] : [operationOption('initialize', liquidityCopy.initializeAction, closedForAdding || workflowLocked, newRiskBlocker)]),
		operationOption('add', liquidityCopy.addAction, !initialized || closedForAdding || workflowLocked, addOptionReason(initialized, newRiskBlocker)),
		operationOption('remove', liquidityCopy.removeAction, !initialized || workflowLocked, initialized ? undefined : liquidityCopy.noLiquidityToRemoveReason),
	]
	const probabilityError = probabilityInvalid ? liquidityCopy.conditionalYesPriceValidation : undefined
	return (
		<div className='liquidity-controls'>
			{balanceState === 'error' && networkMismatchReason === undefined ? <BalanceLoadError message={appCopy.formatWalletBalancesUnavailable(balanceError ?? workflowCopy.balanceRefreshFailed)} retry={retryBalances} disabled={workflowLocked} /> : undefined}
			<OperationSwitcher ariaLabel={liquidityCopy.operationLabel} value={operation} onChange={selectOperation} options={operationOptions} />
			<FormField id={amountId} label={liquidityCopy.amount}>
				<FormInput
					id={amountId}
					name='amount'
					value={amount}
					placeholder={workflowCopy.zeroDecimalPlaceholder}
					autoComplete='off'
					disabled={inputsDisabled}
					inputMode='decimal'
					adornment={operation === 'remove' ? liquidityCopy.lp : asset.symbol}
					hint={amountHint}
					action={
						removableLp === undefined ? undefined : (
							<button type='button' className='secondary' disabled={inputsDisabled} onClick={() => updateAmount(formatCurrencyInputBalance(removableLp, amountDecimals))}>
								{liquidityCopy.max}
							</button>
						)
					}
					error={amountError}
					onInput={event => updateAmount(event.currentTarget.value)}
				/>
			</FormField>
			{operation === 'initialize' ? (
				<>
					<FormField id={probabilityId} label={liquidityCopy.conditionalYesPrice}>
						<FormInput id={probabilityId} name='probability' value={probability} disabled={inputsDisabled} inputMode='decimal' adornment={liquidityCopy.percent} error={probabilityError} onInput={event => updateProbability(event.currentTarget.value)} />
					</FormField>
				</>
			) : undefined}
			<UserMessage className='detail' detail={operation === 'remove' ? liquidityCopy.formatRemovalGuidance(newRiskBlocker === undefined ? undefined : marketSettlementPath(market), market.questionOutcome) : liquidityCopy.additionGuidance} />
			{operation !== 'remove' ? (
				<CollateralFundingControls
					actionLabel={actionLabel}
					funding={funding}
					required={required}
					disabled={workflowLocked || funding.pending || gasReason !== undefined || !walletConnected || networkMismatchReason !== undefined}
					reason={networkMismatchReason ?? (!walletConnected ? walletConnectionRequired : gasReason)}
				/>
			) : undefined}
			<QuotedTransactionPanel
				phase={state}
				actionLabel={actionLabel}
				availability={operation !== 'remove' && (funding.reason !== undefined || funding.pending || gasReason !== undefined) ? { disabled: true, reason: gasReason ?? funding.reason ?? collateralCopy.loading } : availability}
				transactionHash={transaction.transactionHash}
				receiptWarning={transaction.receiptWarning}
				error={transaction.error}
				walletStep={walletStep}
				onSubmit={() => void submit()}
			>
				{estimate === undefined || bounds === undefined ? undefined : (
					<>
						<LiquidityPreviewSection preview={estimate} bounds={bounds} market={controller.market} connected={walletConnected} protection={settingsCopy.protectionSummary(formatSlippagePercent(settings.slippageBps), settings.validityMinutes, operation === 'remove' ? undefined : 'question')} />
						{estimate.operation !== 'initialize' || !controller.initialLockAboveDefault ? undefined : (
							<WarningSurface surface='flat' variant='compact' className='trade-impact-warning'>
								<p>{liquidityCopy.lockLimitWarning}</p>
								<label className='trade-impact-acknowledge'>
									<input type='checkbox' name='acceptInitialLock' checked={controller.initialLockAccepted} disabled={inputsDisabled} onChange={event => controller.acceptInitialLock(event.currentTarget.checked)} />
									<span>{liquidityCopy.acceptInitialLock(formatInitialLockPercent(estimate.liquidity + MINIMUM_LIQUIDITY))}</span>
								</label>
								{controller.minimumCompleteSets === undefined ? undefined : (
									<DataGrid dense>
										<MetricField label={liquidityCopy.minimumCompleteSets}>{formatCurrencyInputBalance(controller.minimumCompleteSets, asset.decimals)}</MetricField>
									</DataGrid>
								)}
							</WarningSurface>
						)}
					</>
				)}
			</QuotedTransactionPanel>
		</div>
	)
}

function addOptionReason(initialized: boolean, newRiskBlocker: string | undefined) {
	if (!initialized) return liquidityCopy.marketNotInitializedReason
	return newRiskBlocker
}

/** What the operation gives and returns, computed from the loaded pool state, and the minimum the transaction signs for. */
function LiquidityPreviewSection({ preview, bounds, market, connected, protection }: { preview: LiquidityPreview; bounds: LiquidityBounds; market: LiveMarket; connected: boolean; protection: string }) {
	let estimateNote = connected ? liquidityCopy.localEstimateNote : liquidityCopy.estimateNote
	if (preview.operation === 'initialize') estimateNote = connected ? liquidityCopy.initializeLocalEstimateNote : liquidityCopy.initializeEstimateNote
	const charges = preview.operation === 'remove' ? undefined : estimatePurchaseCharges(market, preview.amount)
	const removalValue = preview.operation === 'remove' && market.questionOutcome === 3 ? outcomeSharesValueAttoEth(market, preview.yesOut, preview.noOut) : undefined
	return (
		<section className='trade-estimate' aria-label={liquidityCopy.estimateHeading}>
			<div className='exchange-preview'>
				<div>
					<p className='detail'>{preview.operation === 'remove' ? liquidityCopy.youRemove : liquidityCopy.youProvide}</p>
					<strong className='decision-amount'>{preview.operation === 'remove' ? <LpHolding amount={preview.amount} market={market} /> : formatCollateralAmount(preview.amount, market)}</strong>
				</div>
				<span className='exchange-arrow' aria-hidden='true'>
					→
				</span>
				<div>
					<p className='detail'>{liquidityCopy.youReceive}</p>
					{preview.operation === 'remove' ? (
						<ul className='portfolio-holdings'>
							<OutcomeHoldingItem amount={preview.yesOut} outcome={shareOutcome.yes} market={market} rounding='nearest' />
							<OutcomeHoldingItem amount={preview.noOut} outcome={shareOutcome.no} market={market} rounding='nearest' />
						</ul>
					) : (
						<>
							<strong className='decision-amount'>
								{/* Rounded down like the Portfolio holding it becomes, so the preview never promises more LP than arrives. */}
								<LpHolding
									rounding='down'
									amount={preview.liquidity}
									market={{ ...market, yesReserve: market.yesReserve + preview.yesUsed, noReserve: market.noReserve + preview.noUsed, lpTotalSupply: preview.operation === 'initialize' ? preview.liquidity + MINIMUM_LIQUIDITY : market.lpTotalSupply + preview.liquidity }}
								/>
							</strong>
							<ul className='portfolio-holdings'>
								<OutcomeHoldingItem amount={preview.invalidReturned} outcome={shareOutcome.invalid} market={market} rounding='nearest' />
								{preview.yesReturned === 0n ? undefined : <OutcomeHoldingItem amount={preview.yesReturned} outcome={shareOutcome.yes} market={market} rounding='nearest' />}
								{preview.noReturned === 0n ? undefined : <OutcomeHoldingItem amount={preview.noReturned} outcome={shareOutcome.no} market={market} rounding='nearest' />}
							</ul>
						</>
					)}
				</div>
			</div>
			{removalValue === undefined ? undefined : <p className='detail'>{liquidityCopy.approximateRemovalValue(formatCollateralAmount(removalValue, market), false)}</p>}
			<DataGrid dense>
				{charges === undefined ? undefined : (
					<>
						<MetricField label={liquidityCopy.totalPurchaseFee}>
							{formatCollateralAmount(charges.fee, market, collateralAsset(market).decimals, 'down')} ({liquidityCopy.purchaseFeeRateBasis(`${charges.cash === 0n ? '0' : formatSlippagePercent((charges.fee * 10_000n) / charges.cash)}%`, charges.fee > 0n)})
						</MetricField>
						<MetricField label={liquidityCopy.totalSpend}>{formatCollateralAmount(charges.spent, market, collateralAsset(market).decimals, 'down')}</MetricField>
					</>
				)}
				{preview.operation !== 'initialize' ? undefined : (
					<>
						<MetricField label={liquidityCopy.permanentlyLocked}>
							{formatLpQuantity(MINIMUM_LIQUIDITY, 18, 'down', market)} ({formatInitialLockPercent(preview.liquidity + MINIMUM_LIQUIDITY)})
						</MetricField>
						<MetricField label={liquidityCopy.totalInitialLp}>{formatLpQuantity(preview.liquidity + MINIMUM_LIQUIDITY, 18, 'down', market)}</MetricField>
					</>
				)}
				<MetricField label={liquidityCopy.minimumReceived}>
					{preview.operation === 'remove' ? (
						<>
							{formatOutcomeQuantity(bounds.minimumYes, shareOutcome.yes, 4, 'down', market)} / {formatOutcomeQuantity(bounds.minimumNo, shareOutcome.no, 4, 'down', market)}
						</>
					) : (
						formatLpQuantity(bounds.minimumLiquidity, 4, 'down', market)
					)}
				</MetricField>
			</DataGrid>
			{preview.operation === 'remove' ? undefined : (
				<ReadOnlyDetailAccordion title={liquidityCopy.previewDetails}>
					<DataGrid dense>
						<MetricField label={liquidityCopy.completeSetSharesCreated}>{formatCompleteSetWithValue(preview.completeSets, market)}</MetricField>
						<MetricField label={liquidityCopy.sharesDeposited}>
							{formatOutcomeWithValue(preview.yesUsed, shareOutcome.yes, market)} / {formatOutcomeWithValue(preview.noUsed, shareOutcome.no, market)}
						</MetricField>
						{preview.operation === 'initialize' ? (
							<MetricField label={liquidityCopy.minimumDeposit}>
								{formatOutcomeWithValue(bounds.minimumYesDeposit, shareOutcome.yes, market)} / {formatOutcomeWithValue(bounds.minimumNoDeposit, shareOutcome.no, market)}
							</MetricField>
						) : undefined}
						<MetricField label={liquidityCopy.maximumDeposit}>
							{formatOutcomeQuantity(bounds.maximumYesDeposit, shareOutcome.yes, 18, 'down', market)} / {formatOutcomeQuantity(bounds.maximumNoDeposit, shareOutcome.no, 18, 'down', market)}
						</MetricField>
					</DataGrid>
				</ReadOnlyDetailAccordion>
			)}
			<UserMessage
				className='detail trade-estimate-note'
				detail={
					<>
						{estimateNote} {protection}
					</>
				}
			/>
		</section>
	)
}
