import { expect, test } from 'bun:test'
import { keccak256, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { createBlockWithTimestamp, createMulticallStub } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { testDouble } from '@zoltar/ui-core-shared/tests/testUtils/testDouble.js'
import { MAINNET_NETWORK_PROFILE } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { decodeWatchlistRows, loadWatchlistRows, type WatchlistEntity } from '@zoltar/ui-statoblast-shared/protocol/watchlistRows.js'
import { getInfraContractAddresses } from '@zoltar/ui-statoblast-shared/protocol/deploymentHelpers.js'

const pool: Address = '0x1111111111111111111111111111111111111111'
const secondPool: Address = '0x2222222222222222222222222222222222222222'
const foreign: Address = '0x3333333333333333333333333333333333333333'
const controller: Address = '0x4444444444444444444444444444444444444444'
const secondController: Address = '0x5555555555555555555555555555555555555555'
const ledger: Address = '0x6666666666666666666666666666666666666666'
const otherLedger: Address = '0x7777777777777777777777777777777777777777'
const owner: Address = '0x8888888888888888888888888888888888888888'
const hash = keccak256('0x01')

test('saved questions and pools share a block-pinned fork read before reading each pool coordinator’s window and the wallet’s selected branch', async () => {
	const batches: string[][] = []
	const entries: WatchlistEntity[] = [
		{ kind: 'pool', id: pool, pool },
		{ kind: 'pool', id: secondPool, pool: secondPool },
		{ kind: 'pool', id: foreign, pool: foreign },
		{ kind: 'question', id: `${pool}:1`, pool, questionId: 1n },
		{ kind: 'question', id: `${pool}:2`, pool, questionId: 2n },
	]
	const infrastructure = getInfraContractAddresses(MAINNET_NETWORK_PROFILE)
	const client = testDouble<Parameters<typeof loadWatchlistRows>[0]>({
		getBlock: async () => ({ ...createBlockWithTimestamp(10n), number: 15n, hash }),
		getCode: async (request: { address: Address }) => {
			expect(request.address).toBe(foreign)
			return undefined
		},
		multicall: createMulticallStub(({ blockNumber, contracts }) => {
			expect(blockNumber).toBe(15n)
			batches.push(contracts.map(call => call.functionName))
			const result = (value: unknown) => ({ status: 'success', result: value })
			return contracts.map(call => {
				expect(call.address).not.toBe(foreign)
				switch (call.functionName) {
					case 'isSecurityPool':
						expect(call.address).toBe(getInfraContractAddresses().securityPoolFactory)
						return result(call.args?.[0] !== foreign)
					case 'getQuestionLedger':
						expect(call.address).toBe(pool)
						return result(call.args?.[0] === 1n ? ledger : otherLedger)
					case 'universes':
						expect(call.address).toBe(infrastructure.zoltar)
						return result([8n, 1n, 0n, zeroAddress, 0n])
					case 'getForkChoiceDeadline':
						// The second pool's own branch is not ready yet, so its coordinator reports no window.
						expect([controller, secondController]).toContain(call.address)
						expect(call.args).toEqual([0n])
						return result(call.address === controller ? 20n : 0n)
					case 'forkController':
						return result(call.address === pool ? controller : secondController)
					case 'choices':
						expect(call.args).toEqual([0n, owner])
						return result([2n, call.address === controller])
					case 'getAnswerOptionName':
						expect(call.args).toEqual([1n, 2n])
						return result('No')
					case 'getChildUniverseId':
						return result(7n)
					case 'branches':
						expect(call.address).toBe(controller)
						return result([0n, 2n, 0n, 0n, 0n, true, false, zeroAddress, 0n])
					case 'isReady':
						expect(call.address).toBe(controller)
						return result(false)
					case 'annualFeeBps':
					case 'minimumPurchaseFeeAttoEth':
						return result(0n)
					case 'purchaseFeePeriod':
						return result(7 * 86_400)
					case 'questions':
						return result(['Saved question', '', 0n, 4n])
					case 'getQuestionOutcome':
						return result(call.args?.[0] === ledger ? 3 : 2)
					default:
						return result(zeroAddress)
				}
			})
		}),
	})
	const rows = await loadWatchlistRows(client, entries, 0n, owner, MAINNET_NETWORK_PROFILE)
	expect(rows).toMatchObject([
		{ forkedAt: 8n, forkChoiceDeadline: 20n, forkChoiceRecorded: true, forkChoiceOutcome: 'No', forkChildUniverse: 7n, forkBranchStarted: false, forkBranchReady: false },
		{ forkedAt: 8n, forkChoiceRecorded: false },
		{ status: 'invalid-pool' },
		{ forkedAt: 8n, forkQuestionId: 1n, question: { universeHasForked: true, questionOutcome: 'none' } },
		{ forkedAt: 8n, forkQuestionId: 1n, question: { universeHasForked: true, questionOutcome: 'no' } },
	])
	expect(batches.flat().filter(call => call === 'universes')).toHaveLength(1)
	expect(rows[1]?.forkChoiceDeadline).toBeUndefined()
	expect(batches.flat().filter(call => call === 'getForkChoiceDeadline')).toHaveLength(2)
	expect(batches.findIndex(batch => batch.includes('getForkChoiceDeadline'))).toBe(batches.findIndex(batch => batch.includes('choices')))
	expect(batches.findIndex(batch => batch.includes('forkController'))).toBeGreaterThan(batches.findIndex(batch => batch.includes('isSecurityPool')))
	expect(batches.findIndex(batch => batch.includes('choices'))).toBeGreaterThan(batches.findIndex(batch => batch.includes('forkController')))
	expect(decodeWatchlistRows(rows)?.[0]).toMatchObject({ forkChoiceOutcome: 'No', forkChildUniverse: 7n, forkBranchStarted: false })
})

for (const state of ['fresh', 'stale', 'owner-failed', 'public', 'idle', 'position-failed', 'pool-partial', 'rounding'] as const) {
	test(`pool watchlist uses lean pinned capital reads with ${state} state`, async () => {
		const calls: string[] = []
		const batches: string[][] = []
		const client = testDouble<Parameters<typeof loadWatchlistRows>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(10n), number: 15n, hash }),
			multicall: createMulticallStub(({ blockNumber, contracts }) => {
				expect(blockNumber).toBe(15n)
				batches.push(contracts.map(call => call.functionName))
				return contracts.map(call => {
					calls.push(call.functionName)
					const success = (result: unknown) => ({ status: 'success', result })
					switch (call.functionName) {
						case 'isSecurityPool':
							return success(true)
						case 'capitalLedger':
							return success(ledger)
						case 'ownerAccount':
							return state === 'owner-failed' ? { status: 'failure', error: new Error('RPC failed') } : success({ freeAttoRep: 0n, feesAttoEth: 3n, targetHealthFactorBps: 10000n, positionId: state === 'idle' ? 0n : 1n })
						case 'commitmentIndex':
							return success(otherLedger)
						case 'accountOf':
							expect(call.address).toBe(otherLedger)
							expect(call.args).toEqual([1n])
							return state === 'position-failed' ? { status: 'failure', error: new Error('RPC failed') } : success({ owner, rep: state === 'rounding' ? 20n : 40n, commitment: state === 'rounding' ? 4n : 20n, releasedRep: 60n })
						case 'ownerConservativePrice':
							expect(call.args).toEqual([owner])
							return success(state === 'rounding' ? 10n ** 18n / 3n + 1n : 10n ** 18n)
						case 'securityMultiplierBps':
							return success(state === 'rounding' ? 10500n : 10000n)
						case 'totals':
							return success([40n, 20n, 50n])
						case 'demandAttoEth':
							return success(30n)
						case 'isPriceValid':
							return state === 'pool-partial' ? { status: 'failure', error: new Error('RPC failed') } : success(state !== 'stale')
						case 'universes':
							return success([0n, 0n, 0n, zeroAddress, 0n])
						default:
							return { status: 'failure', error: new Error('Unused metadata') }
					}
				})
			}),
		})
		const [row] = await loadWatchlistRows(client, [{ kind: 'pool', id: pool, pool }], 0n, state === 'public' ? undefined : owner, MAINNET_NETWORK_PROFILE)
		expect(row).toMatchObject({ capacity: 50n, demand: 30n })
		expect(row?.priceValid).toBe(state === 'pool-partial' ? undefined : state !== 'stale')
		if (state === 'public' || state === 'owner-failed' || state === 'position-failed') expect(row?.commitment).toBeUndefined()
		else if (state === 'idle') expect(row).toMatchObject({ earnedCollateral: 3n, commitment: 0n, pledged: 0n })
		else if (state === 'rounding') expect(row).toMatchObject({ earnedCollateral: 3n, commitment: 4n, pledged: 20n, healthBps: 66666n })
		else {
			expect(row).toMatchObject({ earnedCollateral: 3n, commitment: 20n, pledged: 40n })
			expect(row?.healthBps).toBe(state === 'stale' || state === 'pool-partial' ? undefined : 20000n)
		}
		expect(calls).not.toContain('lens')
		expect(calls).not.toContain('poolState')
		expect(calls).not.toContain('ownerState')
		expect(calls).not.toContain('ownerCollateral')
		expect(calls.filter(name => name === 'totals')).toHaveLength(1)
		const capitalBatch = batches.find(batch => batch.includes('totals'))
		expect(capitalBatch).toHaveLength(state === 'public' ? 3 : 5)
		expect(capitalBatch?.includes('ownerAccount')).toBe(state !== 'public')
		const needsHealth = state === 'fresh' || state === 'rounding' || state === 'position-failed'
		expect(calls.filter(name => name === 'ownerConservativePrice')).toHaveLength(needsHealth ? 1 : 0)
		expect(calls.filter(name => name === 'securityMultiplierBps')).toHaveLength(needsHealth ? 1 : 0)
		expect(calls.filter(name => name === 'accountOf')).toHaveLength(state === 'public' || state === 'owner-failed' || state === 'idle' ? 0 : 1)
	})
}
