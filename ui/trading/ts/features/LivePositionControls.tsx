import { useMintQuote } from './live/useMintQuote.js'
import { estimateBudgetSpend } from '../protocol/minting.js'
import { submissionWindowBlocker } from '../protocol/submissionWindow.js'
import { ETH_GAS_RESERVE_ATTO_ETH } from '@zoltar/ui-core-shared/lib/ethGasReserve.js'
import * as collateralCopy from '../copy/collateral.js'
import { walletConnectionRequired } from '@zoltar/ui-core-shared/copy/common.js'
import { collateralAsset, tokenFunded } from '../protocol/collateral.js'
import { useCollateralFunding } from './live/useCollateralFunding.js'
import { CollateralFundingControls } from './CollateralFundingControls.js'
import type { LiveWorkflowContext } from './live/liveTradingTypes.js'
import { tryParseNonNegativeDecimalInput } from '@zoltar/ui-core-shared/forms/decimal.js'
import { outcomeLabel } from '../copy/outcomes.js'
import { useId, useRef } from 'preact/hooks'
import type { Hash } from '@zoltar/core-shared/evm/ethereum'
import { FormField } from '@zoltar/ui-core-shared/components/FormField.js'
import { FormInput } from '@zoltar/ui-core-shared/components/FormInput.js'
import { UserMessage } from '@zoltar/ui-core-shared/components/UserMessage.js'
import { ViewTabs } from '@zoltar/ui-core-shared/components/ViewTabs.js'
import { WarningSurface } from '@zoltar/ui-core-shared/components/WarningSurface.js'
import { formatCurrencyInputBalance, formatTrimmedUnits } from '@zoltar/ui-core-shared/lib/formatters.js'
import { formatOutcomeQuantity, shareOutcome } from '../lib/shareValue.js'
import type { TradeSettings } from '../lib/tradeSettings.js'
import { marketAcceptsNewRisk, marketSettlementPath, type LiveBalances, type LiveMarket } from '../protocol/live.js'
import * as workflowCopy from '../copy/workflows.js'
import * as ticketCopy from '../copy/tradeTicket.js'
import { marketsCopy } from '../copy/markets.js'
import { marketOddsPercent } from '../lib/marketListing.js'
import { positionControlsWorkflowLocked } from './liveTradingControllerHelpers.js'
import type { BalanceState } from './live/liveTradingTypes.js'
import type { TransactionPhase } from './live/transactionWorkflow.js'
import type { TradeMode } from './live/useTransactionWorkflow.js'
import { panelWalletStep, QuotedTransactionPanel } from './QuotedTransactionPanel.js'
import { estimateAnnouncement, TradeEstimatePanel } from './TradeEstimatePanel.js'
import { tradeTicketModel, type TradeEstimate, type TradeTicketModel } from './live/tradeTicketModel.js'
import { useDebouncedValue } from './live/useDebouncedValue.js'

const ESTIMATE_DEBOUNCE_MILLISECONDS = 250

/** The trade-ticket slice of the Trading controller: inputs, workflow result, and actions. */
export type PositionTicket = Readonly<{
	mode: TradeMode
	side: 'YES' | 'NO'
	amount: string
	acknowledgedImpactBps: bigint | undefined
	state: TransactionPhase
	positionHash: Hash | undefined
	message: string | undefined
	positionReceiptWarning: string | undefined
	/** The last submission stopped because the price moved past the estimate; shown as a prompt to review instead of a failure. */
	requoteNotice: string | undefined
	setMode(value: TradeMode): void
	setSide(value: 'YES' | 'NO'): void
	setAmount(value: string): void
	setAcknowledgedImpactBps(value: bigint | undefined): void
	submit(estimate: TradeEstimate | undefined): Promise<void>
}>

export type TicketWallet = Readonly<{
	connected: boolean
	networkMismatchReason: string | undefined
	/** Connecting also switches a wallet on another network to the deployment chain. */
	actionLabel: string
	walletEthAttoEth: bigint | undefined
	/** Whether an unknown `walletEthAttoEth` is still loading or failed to load; a buy waits for the balance either way. */
	walletEthState: BalanceState
	connect(): Promise<void>
}>

export type TicketBalances = Readonly<{
	balances: LiveBalances | undefined
	balanceState: BalanceState
	balanceError: string | undefined
	retry(): Promise<void>
}>

// A sale is entered and paid in its own terms (shares in, ETH out), so its hints name share quantities without the conditional payout a holding shows elsewhere.
function amountHint(model: TradeTicketModel, mode: TradeMode, side: 'YES' | 'NO', holdings: LiveBalances | undefined, walletEthAttoEth: bigint | undefined, market: LiveMarket) {
	if (mode === 'entry') return walletEthAttoEth === undefined ? undefined : workflowCopy.formatWalletBalance(`${formatTrimmedUnits(walletEthAttoEth, collateralAsset(market).decimals)} ${collateralAsset(market).symbol}`)
	const holding = side === 'YES' ? holdings?.yes : holdings?.no
	if (holding === undefined || model.sellable === undefined) return undefined
	// The sellable amount only needs saying when INVALID coverage, pool depth, or the price-impact limit holds it below the holding.
	if (model.sellable >= holding) return workflowCopy.formatHolding(formatOutcomeQuantity(holding, side, 4, 'down', market))
	return ticketCopy.sellableHint(formatOutcomeQuantity(holding, side, 4, 'down', market), formatOutcomeQuantity(model.sellable, side, 4, 'down', market))
}

function InvalidCoverageExplanation({ model, side, disabled, onUseSellable, market }: { market: LiveMarket; model: TradeTicketModel; side: 'YES' | 'NO'; disabled: boolean; onUseSellable(value: string): void }) {
	if (model.shortfall === undefined) return undefined
	const sellable = model.sellable ?? 0n
	return (
		<WarningSurface role='status' surface='flat' variant='compact' className='trade-invalid-coverage'>
			<p>
				{ticketCopy.invalidCoverageExplanation(
					formatOutcomeQuantity(model.shortfall.invalidRequired, shareOutcome.invalid, collateralAsset(market).decimals, 'nearest', market),
					formatOutcomeQuantity(model.shortfall.invalidHeld, shareOutcome.invalid, collateralAsset(market).decimals, 'nearest', market),
					formatOutcomeQuantity(sellable, side, 4, 'down', market),
					side,
				)}
			</p>
			{sellable > 0n ? (
				<button type='button' className='secondary' disabled={disabled} onClick={() => onUseSellable(formatCurrencyInputBalance(sellable, collateralAsset(market).decimals))}>
					{ticketCopy.sellInsteadAction(formatOutcomeQuantity(sellable, side, 4, 'down', market))}
				</button>
			) : undefined}
		</WarningSurface>
	)
}

/**
 * The estimate's headline for screen readers. It follows the typed trade, not each block that re-prices it, so a
 * settled entry is announced once and a moving pool stays quiet.
 */
function useEstimateAnnouncement(estimate: TradeEstimate | undefined, tradeKey: string, market: LiveMarket) {
	const announced = useRef({ tradeKey: '', text: '' })
	if (estimate === undefined) announced.current = { tradeKey: '', text: '' }
	else if (announced.current.tradeKey !== tradeKey) announced.current = { tradeKey, text: estimateAnnouncement(estimate, market) }
	return announced.current.text
}

/**
 * Trade ticket container: debounces the amount, derives the pure ticket model, and renders the estimate and the
 * one-button workflow. Without a wallet it still prices the trade and the button offers to connect.
 */
export function LivePositionControls({
	market,
	nowSeconds,
	settings,
	onSettingsChange,
	ticket,
	wallet,
	holdings,
	externallyLocked,
	onOpenSettlement,
	fundingContext,
}: {
	fundingContext?: LiveWorkflowContext | undefined
	market: LiveMarket
	nowSeconds: bigint
	settings: TradeSettings
	/** Lets the estimate change slippage and validity in place. */
	onSettingsChange?: ((settings: TradeSettings) => void) | undefined
	ticket: PositionTicket
	wallet: TicketWallet
	holdings: TicketBalances
	externallyLocked: boolean
	/** Opens the market's Settlement view, which the closed-market notice points to. */
	onOpenSettlement?: (() => void) | undefined
}) {
	const { mode, side, state } = ticket
	const settledAmount = useDebouncedValue(ticket.amount, ESTIMATE_DEBOUNCE_MILLISECONDS)
	const quotedMarket = useMintQuote(market, tryParseNonNegativeDecimalInput(settledAmount.trim(), collateralAsset(market).decimals), mode === 'entry')
	const asset = collateralAsset(market)
	const budget = mode === 'entry' ? tryParseNonNegativeDecimalInput(ticket.amount, asset.decimals) : undefined
	let required = budget
	if (budget !== undefined && tokenFunded(market)) required = estimateBudgetSpend(quotedMarket, budget)
	const canFund = mode === 'entry' && marketAcceptsNewRisk(market, nowSeconds) && submissionWindowBlocker(market, 'entry', nowSeconds) === undefined
	const funding = useCollateralFunding(market, required, fundingContext, canFund)
	let gasReason: string | undefined
	if (tokenFunded(market) && wallet.connected) {
		if (wallet.walletEthAttoEth === undefined) gasReason = wallet.walletEthState === 'error' ? collateralCopy.nativeBalanceUnavailable : collateralCopy.nativeBalanceLoading
		else if (wallet.walletEthAttoEth < ETH_GAS_RESERVE_ATTO_ETH) gasReason = collateralCopy.gasRequired
	}
	const fundingBalance = tokenFunded(market) ? funding.balance : wallet.walletEthAttoEth
	const closed = !marketAcceptsNewRisk(market, nowSeconds)
	const workflowLocked = externallyLocked || positionControlsWorkflowLocked(state, ticket.positionReceiptWarning)
	const model = tradeTicketModel({
		market: quotedMarket,
		mode,
		side,
		amount: settledAmount,
		amountSettling: settledAmount !== ticket.amount,
		settings,
		balances: holdings.balances,
		balanceState: holdings.balanceState,
		walletConnected: wallet.connected,
		networkMismatchReason: wallet.networkMismatchReason,
		walletEthAttoEth: fundingBalance,
		walletEthState: tokenFunded(market) ? funding.balanceState : wallet.walletEthState,
		marketClosed: closed,
		nowSeconds,
		acknowledgedImpactBps: ticket.acknowledgedImpactBps,
		workflowLocked,
	})
	// After a receipt the workflow stays locked until the market and balances have been re-read; say so instead of showing a silent disabled form.
	const revalidatingAfterReceipt = state === 'confirmed' && externallyLocked
	const amountId = useId()
	const controlsDisabled = closed || workflowLocked || funding.pending
	const estimate = model.estimate
	const walletStep = panelWalletStep(wallet, model.primaryStep === 'submit', workflowLocked)
	const confirmedText = revalidatingAfterReceipt ? workflowCopy.revalidatingAfterReceipt(workflowCopy.actionConfirmedOnchain(model.actionLabel)) : undefined
	const requoted = state === 'error' && ticket.requoteNotice !== undefined
	// A closed market's outcome buttons carry no price: its last price is not a live quote.
	const odds = closed ? undefined : marketOddsPercent(market)
	const selectMode = (next: TradeMode) => {
		ticket.setMode(next)
		// Selling starts on the outcome the wallet holds, instead of an empty holding of the outcome last bought.
		const held = side === 'YES' ? holdings.balances?.yes : holdings.balances?.no
		const otherHeld = side === 'YES' ? holdings.balances?.no : holdings.balances?.yes
		if (next === 'exit' && held === 0n && otherHeld !== undefined && otherHeld > 0n) ticket.setSide(side === 'YES' ? 'NO' : 'YES')
	}
	const controlsRef = useRef<HTMLDivElement>(null)
	// Enter presses the action button itself, so every lock that disables the button also stops the key; it never stands in for the wallet step.
	const submitFromKeyboard = () => {
		if (walletStep !== undefined) return
		const actionButton = controlsRef.current?.querySelector<HTMLButtonElement>('.transaction-outcome .tx-action-button')
		if (actionButton !== null && actionButton !== undefined && !actionButton.disabled) actionButton.click()
	}
	const amountFieldError = model.amountError ?? model.insufficientReason
	const announcement = useEstimateAnnouncement(estimate, `${market.pool}|${mode}|${side}|${settledAmount}|${settings.slippageBps}`, market)
	return (
		<div ref={controlsRef} className='position-controls' aria-busy={revalidatingAfterReceipt}>
			{closed ? (
				<UserMessage
					className='trade-ticket-closed'
					detail={ticketCopy.formatTradingEndedDetail(marketSettlementPath(market))}
					actions={
						onOpenSettlement === undefined ? undefined : (
							<button type='button' className='secondary' onClick={onOpenSettlement}>
								{ticketCopy.openSettlement}
							</button>
						)
					}
				/>
			) : undefined}
			<div className='trade-ticket-switchers'>
				<ViewTabs
					ariaLabel={ticketCopy.tradeDirection}
					semantics='switcher'
					variant='segmented'
					size='compact'
					value={mode}
					onChange={selectMode}
					options={[
						{ value: 'entry', label: ticketCopy.buy, disabled: controlsDisabled },
						{ value: 'exit', label: ticketCopy.sell, disabled: controlsDisabled },
					]}
				/>
				<ViewTabs
					ariaLabel={odds === undefined ? workflowCopy.outcome : ticketCopy.outcomeWithOdds}
					className='outcome-picker'
					semantics='switcher'
					variant='segmented'
					size='compact'
					value={side}
					onChange={ticket.setSide}
					options={[
						{ value: 'YES', label: odds === undefined ? workflowCopy.yes : marketsCopy.formatOutcomePrice(workflowCopy.yes, odds.yes), disabled: controlsDisabled },
						{ value: 'NO', label: odds === undefined ? workflowCopy.no : marketsCopy.formatOutcomePrice(workflowCopy.no, odds.no), disabled: controlsDisabled },
					]}
				/>
				{/* The percentages on the outcome buttons are conditional on a valid resolution, and say so in view. */}
				{odds === undefined ? undefined : <span className='trade-ticket-odds-caption'>{marketsCopy.conditionalPrice}</span>}
			</div>
			<FormField id={amountId} label={mode === 'entry' ? ticketCopy.youPay : ticketCopy.sharesToSell}>
				<FormInput
					id={amountId}
					name='amount'
					value={ticket.amount}
					placeholder={workflowCopy.zeroDecimalPlaceholder}
					disabled={controlsDisabled}
					inputMode='decimal'
					autoComplete='off'
					adornment={mode === 'entry' ? asset.symbol : outcomeLabel(side)}
					error={amountFieldError}
					hint={amountHint(model, mode, side, holdings.balances, fundingBalance, market)}
					onInput={event => ticket.setAmount(event.currentTarget.value)}
					onKeyDown={event => {
						if (event.key === 'Enter') submitFromKeyboard()
					}}
				/>
			</FormField>
			{model.shortcuts.length === 0 ? undefined : (
				<div className='trade-amount-shortcuts' role='group' aria-label={mode === 'entry' ? ticketCopy.buyShortcutsLabel : ticketCopy.sellShortcutsLabel}>
					{model.shortcuts.map(shortcut => (
						<button key={shortcut.label} type='button' className='secondary' disabled={controlsDisabled} onClick={() => ticket.setAmount(formatCurrencyInputBalance(shortcut.value, asset.decimals))}>
							{shortcut.label}
						</button>
					))}
				</div>
			)}
			<InvalidCoverageExplanation market={market} model={model} side={side} disabled={controlsDisabled} onUseSellable={ticket.setAmount} />
			{requoted ? <UserMessage placement='page' tone='warning' announcement='polite' className='trade-requote-notice' detail={ticket.requoteNotice} /> : undefined}
			<p className='visually-hidden trade-quote-announcement' role='status'>
				{announcement}
			</p>
			{canFund ? (
				<CollateralFundingControls
					actionLabel={model.actionLabel}
					funding={funding}
					required={required}
					disabled={controlsDisabled || funding.pending || gasReason !== undefined || !wallet.connected || wallet.networkMismatchReason !== undefined}
					reason={wallet.networkMismatchReason ?? (!wallet.connected ? walletConnectionRequired : gasReason)}
				/>
			) : undefined}
			<QuotedTransactionPanel
				phase={state}
				actionLabel={model.actionLabel}
				availability={canFund && (funding.reason !== undefined || funding.pending || gasReason !== undefined) ? { disabled: true, reason: gasReason ?? funding.reason ?? collateralCopy.loading } : model.availability}
				statusText={confirmedText}
				transactionHash={ticket.positionHash}
				receiptWarning={ticket.positionReceiptWarning}
				error={requoted ? undefined : ticket.message}
				walletStep={walletStep}
				// Typing pauses would otherwise announce the estimate catching up each time; the settled estimate is announced above instead.
				announceMessage={model.availability.reason !== ticketCopy.updatingEstimate}
				onSubmit={() => void ticket.submit(estimate)}
			>
				{estimate === undefined || model.impactTier === undefined ? undefined : (
					<TradeEstimatePanel
						estimate={estimate}
						market={quotedMarket}
						settings={settings}
						balances={holdings.balances}
						onSettingsChange={onSettingsChange}
						impactTier={model.impactTier}
						impactAcknowledged={model.impactAcknowledged}
						disabled={controlsDisabled}
						onAcknowledgeImpact={checked => ticket.setAcknowledgedImpactBps(checked ? estimate.impactBps : undefined)}
					/>
				)}
			</QuotedTransactionPanel>
		</div>
	)
}
