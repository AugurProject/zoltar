import { expect, test } from 'bun:test'
import { sampleClaimPositions } from '../../src/claim-snapshots.ts'
import { allocatedWinningPayout, ordinaryWinningPayout } from '../../src/claim-payout.ts'

test('separates retained principal from reward intervals', () => {
	expect(allocatedWinningPayout({ principal: 81n, rewardAmount: 33n, rewardCumulative: 75n, binding: 100n, winningBalance: 160n })).toEqual({ payout: 94n, burn: 8n })
})

test('ordinary payout intervals telescope across reward rounding', () => {
	const base = { principal: 1n, rewardAmount: 1n, rewardCumulative: 0n, binding: 7n, winningBalance: 11n }
	let payout = 0n
	let burn = 0n
	for (let end = 1n; end <= 11n; end++) {
		const part = ordinaryWinningPayout({ ...base, rewardCumulative: end })
		payout += part.payout
		burn += part.burn
	}
	expect({ payout, burn }).toEqual(ordinaryWinningPayout({ ...base, principal: 11n, rewardAmount: 11n, rewardCumulative: 11n }))
	expect({ payout, burn }).toEqual({ payout: 15n, burn: 2n })
})

test('failed proof reads produce explicit unavailable evidence rather than claimable principal', async () => {
	await expect(
		sampleClaimPositions(
			'0x1111111111111111111111111111111111111111',
			async () => {
				throw new Error('pruned state')
			},
			{},
		),
	).rejects.toThrow('pruned state')
})

import { abiForKind } from '../../src/abi-catalog.ts'
import { encodeFunctionData, getAddress, type Address } from '../../src/ethereum.ts'
import type { StateRead } from '../../src/snapshots.ts'

// The contracts' deposit id: accepting game | outcome | index in that game's list for the outcome.
const escalationDepositId = (game: Address, outcome: number, depositIndex: bigint) => (BigInt(game) << 96n) | (BigInt(outcome) << 88n) | depositIndex

const root = getAddress('0x1111111111111111111111111111111111111111')
const child = getAddress('0x2222222222222222222222222222222222222222')
const rootPool = getAddress('0x3333333333333333333333333333333333333333')
const childPool = getAddress('0x4444444444444444444444444444444444444444')
const owner = getAddress('0x5555555555555555555555555555555555555555')
const forker = getAddress('0x6666666666666666666666666666666666666666')
const zero = getAddress('0x0000000000000000000000000000000000000000')
const state = { finalQuestionResolution: '1', endTimestamp: '100', bindingCapitalAttoRep: String(100n), nonDecisionThresholdAttoRep: String(1000n) }
const fixtureKinds = new Map([
	[root, 'escalationGame'],
	[child, 'escalationGame'],
	[rootPool, 'questionLedger'],
	[childPool, 'questionLedger'],
	[forker, 'questionForker'],
])
// The root (ordinary) game holds three YES deposits; the child continues it and holds none of its own.
const rootDeposits = [0n, 1n, 2n].map(index => ({ depositor: owner, amountAttoRep: 50n, cumulativeAmountAttoRep: (index + 1n) * 50n }))

const fixtureRead =
	(options: { consumed?: bigint[]; pending?: boolean; cycle?: boolean; rootDeposits?: typeof rootDeposits } = {}): StateRead =>
	async (target, _abi, name, args = []) => {
		const kind = fixtureKinds.get(target)
		if (kind === undefined) throw new Error(`Unexpected claim target ${target}`)
		const abi = abiForKind(kind)
		if (abi === undefined) throw new Error(`Missing compiled claim ABI ${kind}`)
		encodeFunctionData({ abi, functionName: name, args })
		const outcome = Number(args[0] ?? 0)
		const deposits = target === root && outcome === 1 ? (options.rootDeposits ?? rootDeposits) : []
		switch (name) {
			case 'questionLedger':
				return target === root ? rootPool : childPool
			case 'forkContinuation':
				return target === child
			case 'sourceGame':
				if (target === child) return root
				return options.cycle ? child : zero
			case 'questionForker':
				return forker
			case 'getQuestionOutcome':
				return options.pending ? 3n : 1n
			case 'getOutcomeState':
				return { balanceAttoRep: 150n, inheritedUnresolvedTotalAttoRep: 0n, localUnresolvedTotalAttoRep: target === root && outcome === 1 ? 150n : 0n, depositCount: BigInt(deposits.length) }
			case 'getDepositCount':
				return BigInt(deposits.length)
			case 'getDeposits':
				return deposits.slice(Number(args[1]), Number(args[1]) + Number(args[2]))
			case 'isConsumed':
				return target === child && (options.consumed ?? []).some(index => escalationDepositId(root, 1, index) === args[0])
			default:
				throw new Error(`Unexpected ${name}`)
		}
	}

test('lists carried deposits read from the ancestor game with claim coordinates and tagged allocations', async () => {
	const result = await sampleClaimPositions(child, fixtureRead(), state)
	expect(result.status).toBe('available')
	expect(result.positions).toHaveLength(3)
	expect(result.positions[2]).toMatchObject({
		kind: 'inherited',
		status: 'claimable',
		origin_game: root.toLowerCase(),
		deposit_index: '2',
		deposit_id: escalationDepositId(root, 1, 2n).toString(),
		retained_principal_atto_rep: '50',
		payout_atto_rep: '70',
		burn_atto_rep: '13',
		claim: { originGame: root, depositIndex: '2' },
	})
	expect(result.positions.every(position => !('auction_haircut_atto_rep' in position))).toBe(true)
	expect(result.positions.every(position => !('proof' in position))).toBe(true)
})

test('ordinary claim evidence uses telescoping interval payouts', async () => {
	const result = await sampleClaimPositions(root, fixtureRead(), state)
	expect(result.positions.map(position => position['kind'])).toEqual(['local', 'local', 'local'])
	expect(result.positions.map(position => position['payout_atto_rep'])).toEqual(['70', '70', '70'])
	expect(result.positions.map(position => position['burn_atto_rep'])).toEqual(['13', '13', '14'])
	expect(result.positions[2]?.['calculation']).toEqual({ binding_capital_atto_rep: '100', winning_balance_atto_rep: '150' })
	expect(result.positions.every(position => position['claim'] === undefined)).toBe(true)
})

test('claim snapshots page ancestor deposit lists past one page', async () => {
	const many = Array.from({ length: 130 }, (_, index) => ({ depositor: owner, amountAttoRep: 1n, cumulativeAmountAttoRep: BigInt(index + 1) }))
	const result = await sampleClaimPositions(child, fixtureRead({ rootDeposits: many }), state)
	expect(result.positions).toHaveLength(130)
	expect(result.positions.map(position => position['deposit_index'])).toEqual(many.map((_, index) => String(index)))
})

test('excludes deposits the claiming game consumed and retains pending statuses', async () => {
	const consumed = await sampleClaimPositions(child, fixtureRead({ consumed: [0n] }), state)
	expect(consumed.positions.map(position => position['deposit_index'])).toEqual(['1', '2'])
	expect(consumed.positions.every(position => position['status'] === 'claimable')).toBe(true)
	const pending = await sampleClaimPositions(child, fixtureRead({ pending: true }), { ...state, finalQuestionResolution: '3' })
	expect(pending.positions.every(position => position['status'] === 'pending' && position['payout_atto_rep'] === undefined)).toBe(true)
})

test('fails closed for cyclic ancestors', async () => {
	await expect(sampleClaimPositions(child, fixtureRead({ cycle: true }), state)).rejects.toThrow('ancestry cycle')
})

test('ancestry reconstruction accepts 32 games including the sampled game and rejects 33', async () => {
	const game = (index: number) =>
		getAddress(
			`0x${BigInt(1000 + index)
				.toString(16)
				.padStart(40, '0')}`,
		)
	const read: StateRead = async (target, _abi, name) => {
		const id = Number(BigInt(target))
		switch (name) {
			case 'questionLedger':
				return rootPool
			case 'forkContinuation':
				return id !== 1000
			case 'sourceGame':
				return id === 1000 ? zero : game(id - 1001)
			case 'questionForker':
				return forker
			case 'getQuestionOutcome':
				return 1n
			case 'getOutcomeState':
				return { balanceAttoRep: 0n, inheritedUnresolvedTotalAttoRep: 0n, localUnresolvedTotalAttoRep: 0n, depositCount: 0n }
			case 'getDepositCount':
				return 0n
			default:
				throw new Error(`Unexpected ancestry read ${name}`)
		}
	}
	expect((await sampleClaimPositions(game(31), read, state)).status).toBe('available')
	await expect(sampleClaimPositions(game(32), read, state)).rejects.toThrow('32-generation limit')
	expect((await sampleClaimPositions(game(32), read, state, { maxReads: 1024, maxGenerations: 33, maxLeaves: 256 })).status).toBe('available')
	await expect(sampleClaimPositions(game(0), read, state, { maxReads: 1, maxGenerations: 33, maxLeaves: 256 })).rejects.toThrow('1-read budget')
})

test('rejects deposit lists larger than the operator deposit budget', async () => {
	await expect(sampleClaimPositions(child, fixtureRead(), state, { maxReads: 1024, maxGenerations: 32, maxLeaves: 1 })).rejects.toThrow('1-deposit limit')
})

test('carried claims need no ancestor preparation', async () => {
	const result = await sampleClaimPositions(child, fixtureRead(), state)
	expect(result.positions).toHaveLength(3)
	expect(result.basis).toContain('Payouts transfer REP to the depositor’s wallet')
	for (const position of result.positions) {
		expect(position['status']).toBe('claimable')
		expect(position['source_principal_atto_rep']).toBe(position['principal_atto_rep'])
		expect(position['retained_principal_atto_rep']).toBe(position['principal_atto_rep'])
		expect(position['reward_amount_atto_rep']).toBe(position['principal_atto_rep'])
		expect(position['payout_atto_rep']).toBeDefined()
	}
})
