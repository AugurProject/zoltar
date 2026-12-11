import { capitalLensReadAbi } from './securityPoolCapitalLensAbi.js'
import { encodeFunctionData, formatUnits, parseAbi, zeroAddress, type AbiValue, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import type { SecurityPoolEconomicsConfig } from './securityPool.js'
import type { SecurityPoolReadClient } from './securityPoolRead.js'
import { decodeAddress, decodeBool, decodeFields, decodeUint } from './securityPoolDecoding.js'

export const minimumSecurityPoolHealthFactorBps = 10_000n

function minimumHealthMessage() {
	return `Health target must be at least ${formatUnits(minimumSecurityPoolHealthFactorBps, 2)}%.`
}

const abi = [
	...capitalLensReadAbi,
	...parseAbi([
		'function lens() view returns (address)',
		'function unclaimedRepairAuctionBids(address owner) view returns (uint256)',
		'function originUniverseId() view returns (uint248)',
		'function capitalLedger(uint248 universeId) view returns (address)',
		'function settlement() view returns (address)',
		'function annualFeeBps() view returns (uint256)',
		'function minimumPurchaseFeeAttoEth() view returns (uint256)',
		'function minimumCommitmentAttoEth() view returns (uint256)',
		'function purchaseFeePeriod() view returns (uint48)',
		'function resolutionFeePeriod() view returns (uint48)',
		'function priceFeed(uint248 universeId) view returns (address)',
		'function acceptedExposureLimitAttoEth() view returns (uint256)',
		'function ledger() view returns (address)',
		'function minimumOutcomeExchangeRate() view returns (uint256)',
		'function checkpoint()',
		'function ownerAccount(address owner) view returns ((uint256 freeAttoRep,uint256 feesAttoEth,uint256 targetHealthFactorBps,uint96 positionId) account)',
		'function accountOf(uint96 id) view returns ((address owner,uint96 batch,uint256 rep,uint256 commitment,uint256 maxHealthyPrice,uint256 releasedRep,uint256 ethFees,uint256 remainingCommitment) account)',
		'function deposit(uint256 amount)',
		'function depositAndSetHealthTarget(uint256 amount,uint256 targetHealthFactorBps)',
		'function withdrawPrincipal(uint256 amount,address recipient)',
		'function setHealthTarget(uint256 targetHealthFactorBps)',
		'function setCommitment(uint256 commitment) returns (uint96)',
		'function setCommitmentWithReport(uint256 reportId,uint256 commitment) returns (uint96)',
		'function serveRetirement(uint96 id)',
		'function claimEarnings(address recipient)',
		'function takeOverWithBounds(uint96 id,uint256 commitment,uint256 minimumTakeoverReward,uint256 maximumOwnRep,(uint256 maximumOwnerPrincipal,uint256 maximumOwnerCommitment,uint256 expectedTargetHealthFactorBps,uint256 expectedAcceptedPriceEpoch,uint96 expectedSourceBatch) bounds) returns (uint96)',
	]),
]

type SecurityPoolCapitalOwner = {
	freeAttoRep: bigint
	feesAttoEth: bigint
	targetHealthFactorBps: bigint
	positionId: bigint
}
type SecurityPoolRetirementPreview = {
	status: 'not-retiring' | 'imports-open' | 'demand-exceeds-healthy' | 'earlier-requests' | 'insufficient-spare' | 'ready'
	effectiveCurrentBatch: bigint
	healthyCommitment: bigint
	spareCommitment: bigint
	queuedAheadCommitment: bigint
	commitmentReduction: bigint
	releasedRep: bigint
}
type SecurityPoolTakeoverBounds = {
	maximumOwnerPrincipal: bigint
	maximumOwnerCommitment: bigint
	expectedTargetHealthFactorBps: bigint
	expectedAcceptedPriceEpoch: bigint
	expectedSourceBatch: bigint
}
type SecurityPoolCapitalPosition = {
	id: bigint
	owner: Address
	batch: bigint
	rep: bigint
	commitment: bigint
	maxHealthyPrice: bigint
	releasedRep: bigint
	feesAttoEth: bigint
	liquidationStarted: bigint
	liquidationPenaltyPaid?: bigint
	liquidationElapsed?: bigint
	remainingCommitment: bigint
	/** Advisory at this snapshot block, before the next ledger checkpoint. */
	retirementPreview: SecurityPoolRetirementPreview | undefined
}
export type SecurityPoolCapitalSnapshot = {
	/**
	 * The owner's repair auction bids not yet claimed. Their winning lots are not part of this account until claimed,
	 * and the owner cannot choose a branch in a later fork while any remain.
	 */
	unclaimedRepairAuctionBids: bigint
	chainId: number
	blockNumber: bigint
	blockHash: Hex
	timestamp: bigint
	securityPool: Address
	owner: Address
	universeId: bigint
	capitalLedger: Address
	priceFeed: Address
	commitmentIndex: Address
	repToken: Address
	acceptedPrice: bigint
	conservativePrice: bigint
	liquidationPrice: bigint
	ownerConservativePrice: bigint
	oracleExposureLimitAttoEth: bigint
	securityMultiplierBps: bigint
	priceValidUntil: bigint
	priceValid: boolean
	demandAttoEth: bigint
	totalPledgedAttoRep: bigint
	totalCommitmentAttoEth: bigint
	healthyCommitmentAttoEth: bigint
	/** Purchasable capacity after retirement reservations and cash-backing checks. */
	availableMintCapacityAttoEth: bigint
	totalFreeAttoRep: bigint
	currentBatch: bigint
	nextBatch: bigint
	forkTime: bigint
	/** The fork coordinator reports both deadlines as zero until this universe has forked and the pool's own branch is ready. */
	forkChoiceDeadline: bigint
	forkRecapitalizationDeadline: bigint
	frozen: boolean
	importing: boolean
	exported: boolean
	ownerAccount: SecurityPoolCapitalOwner
	positions: SecurityPoolCapitalPosition[]
	/** All deposited principal, including lazily released retirement principal. */
	ownerPrincipalAttoRep: bigint
	ownerCommitmentAttoEth: bigint
	/** Canonical safe withdrawal allowance at the snapshot block. */
	withdrawableAttoRep: bigint
	/** Fees already credited by the index; the next checkpoint may add earnings. */
	accruedFeesAttoEth: bigint
	economics: SecurityPoolEconomicsConfig
}

function positive(value: unknown, label: string, bits = 256) {
	const decoded = decodeUint(value, label, bits)
	if (decoded === 0n) throw new Error(`${label} must be positive.`)
	return decoded
}
function healthTarget(value: unknown) {
	const target = decodeUint(value, 'Health target')
	if (target < minimumSecurityPoolHealthFactorBps) throw new Error(minimumHealthMessage())
	return target
}
function retirementStatus(value: unknown): SecurityPoolRetirementPreview['status'] {
	switch (value) {
		case 0n:
			return 'not-retiring'
		case 1n:
			return 'imports-open'
		case 2n:
			return 'demand-exceeds-healthy'
		case 3n:
			return 'earlier-requests'
		case 4n:
			return 'insufficient-spare'
		case 5n:
			return 'ready'
		default:
			throw new Error('Invalid commitment reduction preview status.')
	}
}
function retirementPreview(value: unknown): SecurityPoolRetirementPreview {
	const [status, batch, healthy, spare, ahead, reduction, rep] = decodeFields(value, ['status', 'effectiveCurrentBatch', 'healthyCommitment', 'spareCommitment', 'queuedAheadCommitment', 'commitmentReduction', 'releasedRep'], 'Invalid capital accounting response.')
	return {
		status: retirementStatus(status),
		effectiveCurrentBatch: decodeUint(batch, 'Current reduction batch ID', 96),
		healthyCommitment: decodeUint(healthy, 'Projected backed commitment'),
		spareCommitment: decodeUint(spare, 'Preview spare commitment'),
		queuedAheadCommitment: decodeUint(ahead, 'Earlier reserved reductions'),
		commitmentReduction: decodeUint(reduction, 'Commitment reduction'),
		releasedRep: decodeUint(rep, 'REP to release'),
	}
}
function ownerAccount(value: unknown): SecurityPoolCapitalOwner {
	const [free, eth, health, id] = decodeFields(value, ['freeAttoRep', 'feesAttoEth', 'targetHealthFactorBps', 'positionId'], 'Invalid capital accounting response.')
	return {
		freeAttoRep: decodeUint(free, 'Free REP'),
		feesAttoEth: decodeUint(eth, 'ETH earnings'),
		targetHealthFactorBps: decodeUint(health, 'Health target'),
		positionId: decodeUint(id, 'Position ID', 96),
	}
}

type CapitalRequest = { owner: Address; capitalLedger: Address }
function request(parameters: CapitalRequest, functionName: string, args: readonly AbiValue[] = [], value = 0n) {
	return { account: decodeAddress(parameters.owner, 'Owner'), to: decodeAddress(parameters.capitalLedger, 'Capital contract'), value: decodeUint(value, 'Transaction value'), data: encodeFunctionData({ abi, functionName, args }) }
}

export function buildSecurityPoolCapitalDepositRequest(parameters: CapitalRequest & { amountAttoRep: bigint }) {
	return request(parameters, 'deposit', [positive(parameters.amountAttoRep, 'REP deposit')])
}
export function buildSecurityPoolCapitalWithdrawPrincipalRequest(parameters: CapitalRequest & { amountAttoRep: bigint; recipient?: Address }) {
	return request(parameters, 'withdrawPrincipal', [positive(parameters.amountAttoRep, 'REP withdrawal'), decodeAddress(parameters.recipient ?? parameters.owner, 'Recipient')])
}
export function buildSecurityPoolCapitalSetHealthRequest(parameters: CapitalRequest & { targetHealthFactorBps: bigint }) {
	return request(parameters, 'setHealthTarget', [healthTarget(parameters.targetHealthFactorBps)])
}
export function buildSecurityPoolCapitalDepositAndSetHealthRequest(parameters: CapitalRequest & { amountAttoRep: bigint; targetHealthFactorBps: bigint }) {
	const amountAttoRep = positive(parameters.amountAttoRep, 'REP deposit')
	return request(parameters, 'depositAndSetHealthTarget', [amountAttoRep, healthTarget(parameters.targetHealthFactorBps)])
}
/**
 * Sets the owner's whole commitment. Raising or keeping it applies at once. Lowering can cure an uncovered deficit
 * at a fresh price when it meets the economic minimum and capacity permits; a smaller deficit queues the whole reduction,
 * for partial and full exits alike. A report id prices growth only.
 */
export function buildSecurityPoolCapitalSetCommitmentRequest(parameters: CapitalRequest & { commitment: bigint; reportId?: bigint }) {
	const commitment = decodeUint(parameters.commitment, 'Commitment')
	return parameters.reportId === undefined ? request(parameters, 'setCommitment', [commitment]) : request(parameters, 'setCommitmentWithReport', [decodeUint(parameters.reportId, 'Report ID'), positive(commitment, 'Commitment')])
}
export function buildSecurityPoolCapitalServeRetirementRequest(parameters: CapitalRequest & { positionId: bigint }) {
	return request(parameters, 'serveRetirement', [positive(decodeUint(parameters.positionId, 'Position ID', 96), 'Position ID')])
}
/** Pays collateral earnings to `recipient`, defaulting to the owner, so a token that refuses the owner cannot strand them. */
export function buildSecurityPoolCapitalClaimEarningsRequest(parameters: CapitalRequest & { recipient?: Address }) {
	return request(parameters, 'claimEarnings', [decodeAddress(parameters.recipient ?? parameters.owner, 'Recipient')])
}
/** Bind an automated acquisition to its quoted price epoch, owner policy and final exposure. */
export function buildSecurityPoolCapitalTakeOverWithBoundsRequest(parameters: CapitalRequest & { positionId: bigint; commitment: bigint; minimumTakeoverReward: bigint; maximumOwnRep: bigint; bounds: SecurityPoolTakeoverBounds }) {
	const bounds = parameters.bounds
	const expectedTargetHealthFactorBps = decodeUint(bounds.expectedTargetHealthFactorBps, 'Expected health target')
	if (expectedTargetHealthFactorBps < minimumSecurityPoolHealthFactorBps) throw new Error(minimumHealthMessage())
	return request(parameters, 'takeOverWithBounds', [
		positive(parameters.positionId, 'Position ID', 96),
		positive(parameters.commitment, 'Takeover commitment'),
		decodeUint(parameters.minimumTakeoverReward, 'Minimum takeover reward'),
		decodeUint(parameters.maximumOwnRep, 'Maximum own REP'),
		[
			decodeUint(bounds.maximumOwnerPrincipal, 'Maximum pledged REP'),
			decodeUint(bounds.maximumOwnerCommitment, 'Maximum owner commitment'),
			expectedTargetHealthFactorBps,
			decodeUint(bounds.expectedAcceptedPriceEpoch, 'Expected price update ID'),
			decodeUint(bounds.expectedSourceBatch, 'Expected reduction batch ID', 96),
		],
	])
}

/**
 * Unpaid cure of a position under an adverse observation whose deficit the shared spare absorbs. The ledger applies the
 * cure and pays no takeover reward, so the call asks for none. Zero consent makes it revert instead of acquiring anything
 * if the cure no longer restores the position.
 */
export function buildSecurityPoolCapitalCureRequest(parameters: CapitalRequest & { positionId: bigint; commitment: bigint; expectedAcceptedPriceEpoch: bigint; expectedSourceBatch: bigint }) {
	return buildSecurityPoolCapitalTakeOverWithBoundsRequest({
		...parameters,
		minimumTakeoverReward: 0n,
		maximumOwnRep: 0n,
		bounds: { maximumOwnerPrincipal: 0n, maximumOwnerCommitment: 0n, expectedTargetHealthFactorBps: minimumSecurityPoolHealthFactorBps, expectedAcceptedPriceEpoch: parameters.expectedAcceptedPriceEpoch, expectedSourceBatch: parameters.expectedSourceBatch },
	})
}

/**
 * What `claimEarnings` pays at the snapshot block. It checkpoints first, so a passive owner's earnings stay uncredited
 * until then. One `eth_call` runs that checkpoint and the reads that depend on it without keeping any state change.
 */
export async function loadSecurityPoolClaimableEarnings(
	snapshot: Pick<SecurityPoolCapitalSnapshot, 'blockNumber' | 'capitalLedger' | 'commitmentIndex' | 'owner' | 'ownerAccount'>,
	multicall: (contracts: readonly { address: Address; abi: typeof abi; functionName: string; args: readonly AbiValue[] }[], blockNumber: bigint) => Promise<readonly unknown[]>,
) {
	const positionId = snapshot.ownerAccount.positionId
	// Unclaimed repair auction lots keep their earnings per bid until claimed, so they are not paid here.
	const values = await multicall(
		[{ address: snapshot.capitalLedger, abi, functionName: 'checkpoint', args: [] }, { address: snapshot.capitalLedger, abi, functionName: 'ownerAccount', args: [snapshot.owner] }, ...(positionId === 0n ? [] : [{ address: snapshot.commitmentIndex, abi, functionName: 'accountOf', args: [positionId] }])],
		snapshot.blockNumber,
	)
	const [ownerValue, positionValue] = values.slice(1)
	const account = ownerAccount(ownerValue)
	if (positionValue === undefined) return { attoEth: account.feesAttoEth }
	const [eth] = decodeFields(positionValue, ['ethFees'], 'Invalid capital accounting response.')
	return { attoEth: account.feesAttoEth + decodeUint(eth, 'ETH earnings') }
}

/** All reads share one block. A position is only read when an owner is supplied. */
export async function loadSecurityPoolCapitalSnapshot(parameters: { client: SecurityPoolReadClient; securityPool: Address; owner?: Address | undefined; universeId?: bigint; blockNumber?: bigint }): Promise<SecurityPoolCapitalSnapshot> {
	const { client } = parameters
	const securityPool = decodeAddress(parameters.securityPool, 'Security pool')
	const owner = parameters.owner === undefined ? undefined : decodeAddress(parameters.owner, 'Owner')
	const [chainId, block] = await Promise.all([client.getChainId(), client.getBlock(parameters.blockNumber === undefined ? undefined : { blockNumber: parameters.blockNumber })])
	if (!Number.isSafeInteger(chainId) || chainId <= 0 || block.number === undefined || block.hash === undefined) throw new Error('A confirmed block is required for capital accounting.')
	const blockNumber = block.number
	const read = (target: Address, functionName: string, args: readonly AbiValue[] = []) => client.readContract({ address: target, abi, functionName, args, blockNumber })
	const universe = parameters.universeId === undefined ? read(securityPool, 'originUniverseId').then(value => decodeUint(value, 'Universe ID', 248)) : Promise.resolve(decodeUint(parameters.universeId, 'Universe ID', 248))
	const readStates = async () => {
		const universeId = await universe
		const capitalLedger = decodeAddress(await read(securityPool, 'capitalLedger', [universeId]), 'Capital contract')
		const lens = decodeAddress(await read(capitalLedger, 'lens'), 'Capital lens')
		const states = await Promise.all([read(lens, 'poolState', [capitalLedger]), owner === undefined ? undefined : read(lens, 'ownerState', [capitalLedger, owner])])
		return { universeId, capitalLedger, states }
	}
	const readOutcomeRate = async () => {
		const settlement = decodeAddress(await read(securityPool, 'settlement'), 'Settlement contract')
		const book = decodeAddress(await read(settlement, 'ledger'), 'Payout records')
		return read(book, 'minimumOutcomeExchangeRate')
	}
	const readOracle = async () => {
		const feedValue = await read(securityPool, 'priceFeed', [await universe])
		const exposureLimit = feedValue === zeroAddress ? 0n : await read(decodeAddress(feedValue, 'Shared price feed'), 'acceptedExposureLimitAttoEth')
		return { feedValue, exposureLimit }
	}
	// Attach every branch to one aggregate immediately. Only canonical address dependencies serialize reads.
	const [{ universeId, capitalLedger, states }, minimumOutcomeRate, { feedValue, exposureLimit }, annualFeeBps, minimumFee, minimumCommitment, purchaseFeePeriod, resolutionFeePeriod] = await Promise.all([
		readStates(),
		readOutcomeRate(),
		readOracle(),
		read(securityPool, 'annualFeeBps'),
		read(securityPool, 'minimumPurchaseFeeAttoEth'),
		read(securityPool, 'minimumCommitmentAttoEth'),
		read(securityPool, 'purchaseFeePeriod'),
		read(securityPool, 'resolutionFeePeriod'),
	])
	const [poolValue, ownerStateValue] = states
	const [
		pool,
		poolUniverse,
		indexValue,
		tokenValue,
		multiplier,
		price,
		conservative,
		liquidation,
		_epoch,
		validUntil,
		valid,
		demand,
		free,
		_retirementCash,
		totalRep,
		totalK,
		healthyK,
		current,
		next,
		_lastPosition,
		availableCapacity,
		forkTimeValue,
		choiceDeadlineValue,
		recapitalizationDeadlineValue,
		frozen,
		importing,
	] = decodeFields(
		poolValue,
		[
			'securityPool',
			'universeId',
			'commitmentIndex',
			'repToken',
			'securityMultiplierBps',
			'acceptedPrice',
			'conservativePrice',
			'liquidationPrice',
			'acceptedPriceEpoch',
			'priceValidUntil',
			'priceValid',
			'demandAttoEth',
			'totalFreeAttoRep',
			'retirementCashAttoRep',
			'totalPledgedAttoRep',
			'totalCommitmentAttoEth',
			'healthyCommitmentAttoEth',
			'currentBatch',
			'nextBatch',
			'lastPositionId',
			'availableMintCapacityAttoEth',
			'forkTime',
			'forkChoiceDeadline',
			'forkRecapitalizationDeadline',
			'frozen',
			'importing',
		],
		'Invalid capital pool snapshot.',
	)
	if (decodeAddress(pool, 'Security pool') !== securityPool || decodeUint(poolUniverse, 'Universe ID', 248) !== universeId) throw new Error('Capital pool snapshot identity mismatch.')
	const commitmentIndex = decodeAddress(indexValue, 'Pool capacity contract')

	let account: SecurityPoolCapitalOwner = { freeAttoRep: 0n, feesAttoEth: 0n, targetHealthFactorBps: 0n, positionId: 0n }
	let principal: unknown = 0n
	let commitment: unknown = 0n
	let withdrawable: unknown = 0n
	let ownerPrice: unknown = 0n
	let exported: unknown = false
	let unclaimedBids: unknown = 0n
	const positions: SecurityPoolCapitalPosition[] = []
	let accruedFeesAttoEth = 0n
	if (owner !== undefined) {
		const [ownerValue, position, deposited, pledged, allowance, ownerFloor, creditedFees, isExported, unclaimed, started, elapsed, paid, retirement] = decodeFields(
			ownerStateValue,
			['account', 'position', 'principal', 'commitment', 'withdrawable', 'ownerConservativePrice', 'accruedFeesAttoEth', 'exported', 'unclaimedRepairAuctionBids', 'liquidationStarted', 'liquidationElapsed', 'liquidationPenaltyPaid', 'retirement'],
			'Invalid capital owner snapshot.',
		)
		account = ownerAccount(ownerValue)
		principal = deposited
		commitment = pledged
		withdrawable = allowance
		ownerPrice = ownerFloor
		exported = isExported
		unclaimedBids = unclaimed
		accruedFeesAttoEth = decodeUint(creditedFees, 'Credited collateral fees')
		if (account.positionId !== 0n) {
			const [holder, batch, rep, positionCommitment, maximum, released, eth, remaining] = decodeFields(position, ['owner', 'batch', 'rep', 'commitment', 'maxHealthyPrice', 'releasedRep', 'ethFees', 'remainingCommitment'], 'Invalid capital accounting response.')
			if (decodeAddress(holder, 'Position owner') !== owner) throw new Error('Capital position belongs to another owner.')
			const cohort = decodeUint(batch, 'Reduction batch ID', 96)
			const liveCommitment = decodeUint(positionCommitment, 'Commitment')
			positions.push({
				id: account.positionId,
				owner,
				batch: cohort,
				rep: decodeUint(rep, 'Pledged REP'),
				commitment: liveCommitment,
				maxHealthyPrice: decodeUint(maximum, 'Maximum healthy price'),
				releasedRep: decodeUint(released, 'Released REP'),
				feesAttoEth: decodeUint(eth, 'ETH earnings'),
				remainingCommitment: decodeUint(remaining, 'Remaining commitment'),
				liquidationStarted: decodeUint(started, 'Liquidation start', 48),
				liquidationElapsed: decodeUint(elapsed, 'Liquidation elapsed'),
				liquidationPenaltyPaid: decodeUint(paid, 'Liquidation penalty paid'),
				retirementPreview: cohort !== 0n && liveCommitment !== 0n ? retirementPreview(retirement) : undefined,
			})
		}
	}
	const ownerPrincipalAttoRep = decodeUint(principal, 'Position pledged REP')
	const withdrawableAttoRep = decodeUint(withdrawable, 'Withdrawable REP')
	if (withdrawableAttoRep > ownerPrincipalAttoRep) throw new Error('Withdrawal allowance exceeds pledged REP.')
	const forkTime = decodeUint(forkTimeValue, 'Fork time')
	const forkChoiceDeadline = decodeUint(choiceDeadlineValue, 'Fork choice deadline')
	const forkRecapitalizationDeadline = decodeUint(recapitalizationDeadlineValue, 'Fork recapitalization deadline')
	const isExported = decodeBool(exported, 'Invalid position migration status.')
	const isImporting = decodeBool(importing, 'Invalid incoming migration status.')
	const [finalChain, finalBlock] = await Promise.all([client.getChainId(), client.getBlock({ blockNumber })])
	if (finalChain !== chainId || finalBlock.hash !== block.hash) throw new Error('Chain changed while reading capital. Refresh and try again.')
	return {
		unclaimedRepairAuctionBids: decodeUint(unclaimedBids, 'Unclaimed repair auction bids'),
		chainId,
		blockNumber,
		blockHash: block.hash,
		timestamp: block.timestamp,
		securityPool,
		owner: owner ?? zeroAddress,
		universeId,
		capitalLedger,
		priceFeed: feedValue === zeroAddress ? zeroAddress : decodeAddress(feedValue, 'Shared price feed'),
		commitmentIndex,
		repToken: decodeAddress(tokenValue, 'REP token'),
		acceptedPrice: decodeUint(price, 'Accepted price'),
		conservativePrice: decodeUint(conservative, 'Health price'),
		liquidationPrice: decodeUint(liquidation, 'Liquidation price'),
		ownerConservativePrice: decodeUint(ownerPrice, 'Owner collateral price'),
		oracleExposureLimitAttoEth: decodeUint(exposureLimit, 'Oracle exposure limit'),
		securityMultiplierBps: decodeUint(multiplier, 'Security multiplier'),
		priceValidUntil: decodeUint(validUntil, 'Price expiry', 48),
		priceValid: decodeBool(valid, 'Price validity must be a boolean.'),
		demandAttoEth: decodeUint(demand, 'Demand'),
		totalPledgedAttoRep: decodeUint(totalRep, 'Total pledged REP'),
		totalCommitmentAttoEth: decodeUint(totalK, 'Total commitment'),
		healthyCommitmentAttoEth: decodeUint(healthyK, 'Backed commitment'),
		availableMintCapacityAttoEth: decodeUint(availableCapacity, 'Available mint capacity'),
		totalFreeAttoRep: decodeUint(free, 'Total free REP'),
		currentBatch: decodeUint(current, 'Current reduction batch ID', 96),
		nextBatch: decodeUint(next, 'Next reduction batch ID', 96),
		forkTime,
		forkChoiceDeadline,
		forkRecapitalizationDeadline,
		frozen: decodeBool(frozen, 'Invalid capital freeze status.'),
		importing: isImporting,
		exported: isExported,
		ownerAccount: account,
		positions,
		ownerPrincipalAttoRep,
		ownerCommitmentAttoEth: decodeUint(commitment, 'Owner commitment'),
		withdrawableAttoRep,
		accruedFeesAttoEth,
		economics: {
			annualFeeBps: decodeUint(annualFeeBps, 'Annual fee'),
			minimumPurchaseFeeAttoEth: decodeUint(minimumFee, 'Minimum purchase fee'),
			minimumCommitmentAttoEth: decodeUint(minimumCommitment, 'Minimum commitment'),
			minimumOutcomeRate: decodeUint(minimumOutcomeRate, 'Minimum outcome rate'),
			purchaseFeePeriod: decodeUint(purchaseFeePeriod, 'Purchase fee period', 48),
			resolutionFeePeriod: decodeUint(resolutionFeePeriod, 'Resolution fee period', 48),
		},
	}
}

/** The owner's unclaimed repair auction bids in one universe; while any remain, the owner cannot choose a branch of its fork. */
export async function loadSecurityPoolUnclaimedRepairAuctionBids(parameters: { client: SecurityPoolReadClient; securityPool: Address; owner: Address; universeId: bigint; blockNumber: bigint }) {
	const { client, blockNumber } = parameters
	const owner = decodeAddress(parameters.owner, 'Owner')
	const ledger = decodeAddress(await client.readContract({ address: decodeAddress(parameters.securityPool, 'Security pool'), abi, functionName: 'capitalLedger', args: [decodeUint(parameters.universeId, 'Universe id', 248)], blockNumber }), 'Capital contract', true)
	if (ledger === zeroAddress) return 0n
	return decodeUint(await client.readContract({ address: ledger, abi, functionName: 'unclaimedRepairAuctionBids', args: [owner], blockNumber }), 'Unclaimed repair auction bids')
}
