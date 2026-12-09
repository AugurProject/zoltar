import { allocatedWinningPayout, claimPayoutDestination, ordinaryWinningPayout } from './claim-payout.ts'
import { isObjectRecord } from '@zoltar/core-shared/validation/guards'
import { runtimeConfig } from './config.ts'
import { abiForKind } from './abi-catalog.ts'
import { type AbiValue, type Address, getAddress, zeroAddress } from './ethereum.ts'
import type { StateRead } from './snapshots.ts'
import type { SystemContractKind } from './system-interfaces.ts'

const object = (value: unknown): Record<string, unknown> => {
	if (!isObjectRecord(value)) throw new Error('Invalid claim state object')
	return value
}
const uint = (value: unknown): bigint => {
	if (typeof value === 'bigint' && value >= 0n) return value
	if (typeof value === 'string' && /^\d+$/.test(value)) return BigInt(value)
	throw new Error('Invalid claim integer')
}
const array = (value: unknown): unknown[] => {
	if (!Array.isArray(value)) throw new Error('Invalid claim array')
	return value
}
const address = (value: unknown): Address => {
	if (typeof value !== 'string') throw new Error('Invalid claim address')
	return getAddress(value)
}
const flag = (value: unknown): boolean => {
	if (typeof value !== 'boolean') throw new Error('Invalid claim status')
	return value
}

/** One id for a deposit in every game that holds or carries it: game | outcome | index in that game's list. */
const escalationDepositId = (game: Address, outcome: number, depositIndex: bigint) => (BigInt(game) << 96n) | (BigInt(outcome) << 88n) | depositIndex

type Deposit = { depositor: Address; amountAttoRep: bigint; cumulativeAmountAttoRep: bigint }
const PAGE_SIZE = 100n

// All calls inherit the sampler's one canonical block tag. The budget fails closed
// instead of returning valid-looking evidence from a truncated deposit list.
export const sampleClaimPositions = async (gameAddress: Address, read: StateRead, state: Readonly<Record<string, unknown>>, limits = runtimeConfig.claimReconstruction) => {
	const cache = new Map<string, Promise<unknown>>()
	let reads = 0
	const call = (target: Address, kind: SystemContractKind, name: string, args: readonly AbiValue[] = []) => {
		const key = `${target.toLowerCase()}:${name}:${args.map(String).join(':')}`
		const cached = cache.get(key)
		if (cached !== undefined) return cached
		if (++reads > limits.maxReads) throw new Error(`Claim reconstruction exceeds the ${limits.maxReads}-read budget`)
		const abi = abiForKind(kind)
		if (abi === undefined) throw new Error(`Missing claim ABI ${kind}`)
		const pending = read(target, abi, name, args)
		cache.set(key, pending)
		return pending
	}
	const pool = address(await call(gameAddress, 'escalationGame', 'questionLedger'))
	const forker = address(await call(pool, 'questionLedger', 'questionForker'))
	const continuation = flag(await call(gameAddress, 'escalationGame', 'forkContinuation'))
	// The sampled game first, then the games it carries deposits from: each continuation names its source,
	// and an ordinary game (no source) ends the chain.
	const lineage: Address[] = []
	for (let game = gameAddress; game !== zeroAddress; game = address(await call(game, 'escalationGame', 'sourceGame'))) {
		if (lineage.includes(game) || lineage.length >= limits.maxGenerations) throw new Error(`Carry ancestry cycle or ${limits.maxGenerations}-generation limit exceeded`)
		lineage.push(game)
	}
	const deposits = async (game: Address, outcome: number): Promise<Deposit[]> => {
		const count = uint(await call(game, 'escalationGame', 'getDepositCount', [outcome]))
		if (count > BigInt(limits.maxLeaves)) throw new Error(`Deposit list exceeds the ${limits.maxLeaves}-deposit limit`)
		const result: Deposit[] = []
		for (let start = 0n; start < count; start += PAGE_SIZE) {
			for (const item of array(await call(game, 'escalationGame', 'getDeposits', [outcome, start, PAGE_SIZE]))) {
				const deposit = object(item)
				result.push({ depositor: address(deposit['depositor']), amountAttoRep: uint(deposit['amountAttoRep']), cumulativeAmountAttoRep: uint(deposit['cumulativeAmountAttoRep']) })
			}
		}
		if (BigInt(result.length) !== count) throw new Error('Deposit list is incomplete')
		return result
	}
	const resolution = uint(state['finalQuestionResolution'])
	const poolResolution = uint(await call(forker, 'questionForker', 'getQuestionOutcome', [pool]))
	const positions: Record<string, unknown>[] = []
	let truncated = false
	for (let outcome = 0; outcome < 3; outcome++) {
		const view = object(await call(gameAddress, 'escalationGame', 'getOutcomeState', [outcome]))
		// A settled ordinary game retires its losing deposits without consuming them one by one.
		const localRetired = uint(view['localUnresolvedTotalAttoRep']) === 0n
		for (const [generation, origin] of lineage.entries()) {
			const isInherited = generation > 0
			if (!isInherited && localRetired) continue
			for (const [index, deposit] of (await deposits(origin, outcome)).entries()) {
				const depositIndex = BigInt(index)
				const depositId = escalationDepositId(origin, outcome, depositIndex)
				// The claiming game records consumption of its own and its carried deposits alike.
				if (flag(await call(gameAddress, 'escalationGame', 'isConsumed', [depositId]))) continue
				if (positions.length >= 250) {
					truncated = true
					continue
				}
				let status = 'pending'
				if (resolution !== 3n && resolution === poolResolution) status = resolution === BigInt(outcome) ? 'claimable' : 'losing'
				else if (resolution !== poolResolution) status = 'resolution-mismatch'
				const principal = deposit.amountAttoRep
				const payout = continuation ? allocatedWinningPayout : ordinaryWinningPayout
				const result = status === 'claimable' ? payout({ principal, rewardAmount: principal, rewardCumulative: deposit.cumulativeAmountAttoRep, binding: uint(state['bindingCapitalAttoRep']), winningBalance: uint(view['balanceAttoRep']) }) : undefined
				positions.push({
					depositor: deposit.depositor.toLowerCase(),
					outcome: String(outcome),
					origin_game: origin.toLowerCase(),
					deposit_index: depositIndex.toString(),
					deposit_id: depositId.toString(),
					kind: isInherited ? 'inherited' : 'local',
					status,
					principal_atto_rep: principal.toString(),
					source_principal_atto_rep: principal.toString(),
					retained_principal_atto_rep: principal.toString(),
					reward_amount_atto_rep: principal.toString(),
					reward_cumulative_atto_rep: deposit.cumulativeAmountAttoRep.toString(),
					calculation: { binding_capital_atto_rep: state['bindingCapitalAttoRep'], winning_balance_atto_rep: uint(view['balanceAttoRep']).toString() },
					payout_atto_rep: result?.payout.toString(),
					burn_atto_rep: result?.burn.toString(),
					// Inherited deposits are claimed through the question ledger's withdrawForkedEscalationDeposits.
					claim: isInherited ? { originGame: origin, depositIndex: depositIndex.toString() } : undefined,
				})
			}
		}
	}
	return { status: 'available', positions, truncated, reads, basis: `Deposits read from the claiming game and the ancestor games it carries, less those it has consumed, at this block; refresh after any claim. ${claimPayoutDestination}` }
}
