import type { MarketSettlementPath } from '../protocol/liveMarket.js'
import { recheckedBeforeWallet } from './workflows.js'
export const operationLabel = 'Liquidity operation'
export const initializeAction = 'Create market'
export const addAction = 'Add'
export const removeAction = 'Remove'
/** Creating the trading pool and adding its first liquidity happen in one transaction. */
export const createMarketAndAddLiquidityAction = 'Create market and add liquidity'
export const initializeLiquidityAction = 'Add first liquidity'
export const addLiquidityAction = 'Add liquidity'
export const removeLiquidityAction = 'Remove liquidity'
export { amount } from '@zoltar/ui-core-shared/copy/common.js'
export const lp = 'LP'
/** The starting price is conditional on a valid resolution, like every displayed price, and the label says so. */
export const conditionalYesPrice = 'Yes price if not Invalid'
export const conditionalYesPriceValidation = 'Enter a Yes price above 0% and below 100%, with at most two decimal places.'
export const additionGuidance = 'Your collateral mints equal Yes, No, and Invalid shares. The trading pool keeps the Yes and No shares it needs; Invalid shares and any leftover Yes or No shares go to your wallet.'

const removalLead = 'Removing liquidity returns Yes and No shares to your wallet, not collateral.'

/** Removal pays out shares, not ETH, so the guidance names the next step that turns them into ETH. `path` is undefined while the market still trades. */
export function formatRemovalGuidance(path: MarketSettlementPath | undefined, questionOutcome: number) {
	if (path === undefined) return `${removalLead} If you hold matching Invalid shares, you can sell insured shares on the Trade tab. You can also hold them until resolution.`
	if (path === 'redeem-complete-sets') return `${removalLead} Next, redeem them with matching Invalid shares as complete sets on the Settlement tab, or hold them until the question resolves.`
	if (path === 'redeem-winning-shares' && questionOutcome === 0) return `${removalLead} Neither Yes nor No pays out after an Invalid resolution.`
	if (path === 'redeem-winning-shares') return `${removalLead} Next, redeem the winning shares on the Settlement tab.`
	if (path === 'migrate-shares') return `${removalLead} Next, migrate them to a child universe on the Settlement tab.`
	return `${removalLead} They cannot be redeemed until the question is operational.`
}

export const marketNotInitializedReason = 'Create the market first.'
export const noLiquidityToRemoveReason = 'The market has no liquidity yet.'
export { max } from '@zoltar/ui-core-shared/copy/common.js'
export const estimateNote = 'Estimate from the current trading pool state.'
export const estimateHeading = 'Liquidity estimate'
export const completeSetSharesCreated = 'Complete sets created'
export const sharesDeposited = 'Yes / No deposited'
export const liquidityTransaction = 'Liquidity transaction'
export const transactionFailed = 'Liquidity transaction failed.'
export const closedToAdditions = 'Trading has ended for this market, so it no longer accepts new liquidity. Removing liquidity is still available.'
export { percent } from './outcomes.js'

export function approximateRemovalValue(amount: string, appendEth = true) {
	return `Worth about ${amount}${appendEth ? ' ETH' : ''} at the current trading pool price, if the question resolves Yes or No.`
}

export const youProvide = 'You provide'
export const youRemove = 'You remove'
export { minimumReceived, youReceiveEstimate as youReceive } from './tradeTicket.js'
export const previewDetails = 'Liquidity breakdown'

export const localEstimateNote = `${estimateNote} ${recheckedBeforeWallet}`
export const initialAmountTooSmall = 'Increase the amount to mint liquidity.'

export const removalAmountTooSmall = 'Increase the amount to receive Yes and No shares.'

export const initializeEstimateNote = 'Estimate from your price and the current collateral rate.'
export const initializeLocalEstimateNote = `${initializeEstimateNote} ${recheckedBeforeWallet}`

export const minimumDeposit = 'Minimum Yes / No deposit'

export const maximumDeposit = 'Maximum deposit'
export const mintingCapacityExceeded = 'This question cannot mint enough complete sets for this deposit.'

export const lockLimitExceeded = 'Accept this permanent LP lock or increase the seed.'
export const lockLimitWarning = 'This seed permanently locks more than 1% of the initial LP supply.'
export const acceptInitialLock = (percent: string) => `Accept ${percent} permanent LP lock`
export const permanentlyLocked = 'Permanently locked LP supply'
export const minimumCompleteSets = 'Complete sets for at most 1% locked'
export const totalInitialLp = 'Total initial LP'

export const totalPurchaseFee = 'Purchase fee'
export const totalSpend = 'Estimated collateral spent'

export const purchaseFeeRateBasis = (rate: string, hasFee: boolean) => `${hasFee && rate === '0%' ? '<0.01%' : rate} of the pre-fee amount`
