import { MAINNET_NETWORK_PROFILE } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { expect, mock, spyOn, test } from 'bun:test'
import { act } from 'preact/test-utils'
import { createWalletClient, custom, decodeFunctionData, parseAbi, publicActions, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { installDomTestLifecycle } from '@zoltar/ui-core-shared/tests/testUtils/domTestLifecycle.js'
import { installActiveEnvironmentForTesting, resetActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { createDeferred } from '@zoltar/ui-core-shared/tests/testUtils/deferred.js'
import { waitFor } from '@zoltar/ui-core-shared/tests/testUtils/queries.js'
import { unscopedTransaction } from '@zoltar/ui-core-shared/transactions/transactionScope.js'
import { transactionSteps } from '@zoltar/ui-core-shared/transactions/transactionSteps.js'
import { currentStateCheckFailed } from '@zoltar/ui-core-shared/copy/transaction.js'
import { mockTransactionHash } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { accountPriceTarget, branchPriceTarget, useSecurityPoolPrice, type SecurityPoolPriceParameters } from '@zoltar/ui-statoblast-shared/features/security-pools/hooks/useSecurityPoolPrice.js'
import type { SecurityPoolAccountSnapshot, SecurityPoolTransaction } from '@zoltar/ui-statoblast-shared/protocol/securityPool.js'
import * as priceCopy from '@zoltar/ui-statoblast-shared/copy/securityPoolPrice.js'
import { createReviewedClient } from '@zoltar/ui-statoblast-shared/protocol/reviewedClient.js'
import { renderHookWithProps } from '../../support/renderHook.js'
import { capitalSnapshot, owner, token, unit } from './capitalFixture.js'
import { priceFixture, priceFeed, priceWeth } from './priceFixture.js'
const lifecycle = installDomTestLifecycle({ afterTest: resetActiveEnvironmentForTesting })
const abi = parseAbi([
	'function prepareSecurityPoolPriceFeed(address source,uint248 universeId) returns (address)',
	'function requestSecurityPoolPrice(uint256 proposedRepPerEthPrice,uint256 requestedInitialAttoWeth,uint256 bountyAttoEth) payable returns (uint256)',
	'function approve(address spender,uint256 amount) returns (bool)',
	'function deposit() payable',
])
/** Without an account the hook prices the fixture's fork branch; with one, the account's own universe. */
async function setup(configure: (fixture: ReturnType<typeof priceFixture>) => void = () => undefined, account?: SecurityPoolAccountSnapshot) {
	const fixture = priceFixture()
	configure(fixture)
	const fork = await fixture.fork()
	if (account !== undefined) fixture.set(priceFeed, 'universeId', account.universeId)
	const target = account === undefined ? branchPriceTarget(fork) : accountPriceTarget(account)
	if (target === undefined) throw new Error('Missing price target')
	const requests: SecurityPoolTransaction[] = []
	const labels: string[] = []
	const actionIds: string[] = []
	const actions: SecurityPoolPriceParameters['actions'] = {
		scope: unscopedTransaction,
		busy: undefined,
		ownerReason: undefined,
		runSecurityPoolAction: async (_a, label, build) => {
			actionIds.push(_a)
			labels.push(label)
			requests.push(await build())
		},
	}
	const parameters: SecurityPoolPriceParameters = account === undefined ? { scope: 'branch', target, actions } : { scope: 'universe', target, actions, bidder: owner }
	const hook = await renderHookWithProps(useSecurityPoolPrice, parameters)
	lifecycle.trackRendered(hook)
	await waitFor(() => expect(hook.state().loading).toBe(false))
	return { ...fixture, fork, target, actions, requests, labels, actionIds, hook }
}
const usdc = MAINNET_NETWORK_PROFILE.usdcAddress

/** Reports in the stablecoin `collateral`, whose minimum report is 2 units, with `balance` of it in the wallet. */
function reportInStablecoin(fixture: ReturnType<typeof priceFixture>, collateral: typeof usdc, balance: bigint) {
	fixture.values['collateralToken'] = collateral
	fixture.values['minimumToken1ReportAttoEth'] = 2_000_000n
	fixture.set(collateral, 'balanceOf', balance)
}

function lastRequest(requests: SecurityPoolTransaction[]) {
	const request = requests.at(-1)
	if (request === undefined) throw new Error('Missing transaction')
	return request
}
test('price preparation blocks before start and creates only one explicit preparation transaction', async () => {
	const state = await setup(f => {
		f.values['priceFeed'] = zeroAddress
		f.values['sharedPriceFeeds'] = zeroAddress
		f.values['isPriceReportingOpen'] = false
	})
	expect(state.hook.state().prepareReason).toBeUndefined()
	await act(() => state.hook.state().prepare())
	expect(state.requests).toHaveLength(1)
	expect(decodeFunctionData({ abi, data: lastRequest(state.requests).data })).toEqual({ functionName: 'prepareSecurityPoolPriceFeed', args: [token, 42n] })
	await state.hook.setProps({ target: { ...state.target, started: false } })
	expect(state.hook.state().prepareReason).toContain('Start branch migration')
	await expect(state.hook.state().prepare()).rejects.toThrow('Start branch migration')
	expect(state.requests).toHaveLength(1)
})
test('wrapping and editable approvals remain independent from requesting a funded report', async () => {
	const state = await setup()
	await act(() => state.hook.state().setPrice('2'))
	expect(state.hook.state().wrapReason).toBeUndefined()
	expect(state.hook.state().requestReason).toContain('Insufficient collateral')
	await act(() => state.hook.state().wrap())
	expect(state.requests).toHaveLength(1)
	expect(lastRequest(state.requests)).toMatchObject({ to: priceWeth, value: (21n * unit) / 10n })
	await lastRequest(state.requests).validateBeforeSubmit?.()
	state.setWeth((21n * unit) / 10n)
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().funding?.wrap).toBe(0n))
	expect(state.hook.state().requestReason).toContain('Approve both')
	await act(() => state.hook.state().approve('weth', 9n * unit))
	expect(state.requests).toHaveLength(2)
	expect(decodeFunctionData({ abi, data: lastRequest(state.requests).data })).toEqual({ functionName: 'approve', args: [priceFeed, 9n * unit] })
	await act(() => state.hook.state().approve('rep', 8n * unit))
	expect(state.requests).toHaveLength(3)
	state.setAllowances(9n * unit, 8n * unit)
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().requestReason).toBeUndefined())
	await act(() => state.hook.state().request())
	expect(state.requests).toHaveLength(4)
	const request = lastRequest(state.requests)
	expect(request.reviewDescription).toContain('Disputes may change')
	expect(request.value).toBe(15_804_573n * 10_000_000_001n + 101n)
	expect(decodeFunctionData({ abi, data: request.data })).toEqual({ functionName: 'requestSecurityPoolPrice', args: [2n * unit, (21n * unit) / 10n, 15_804_573n * 10_000_000_001n + 101n] })
	expect(request.readReviewRows?.()).toEqual([])
	await request.validateBeforeSubmit?.()
	expect(request.readReviewRows?.()).toContainEqual({ label: 'Wallet WETH', value: '2.1 WETH → 0 WETH' })
	state.setAllowances(0n, 0n)
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('Approve both')
	expect(state.requests).toHaveLength(4)
})
test('a higher next-block bounty invalidates the price request but leaves token approvals valid', async () => {
	const state = await setup(fixture => {
		fixture.setWeth(10n * unit)
		fixture.setAllowances(10n * unit, 10n * unit)
		fixture.setHead(100n, 8n)
	})
	await act(() => state.hook.state().setPrice('2'))
	await act(() => state.hook.state().approve('weth', 12n * unit))
	const wethApproval = lastRequest(state.requests)
	await act(() => state.hook.state().approve('rep', 12n * unit))
	const repApproval = lastRequest(state.requests)
	await act(() => state.hook.state().request())
	const request = lastRequest(state.requests)
	await request.validateBeforeSubmit?.()
	state.setHead(101n, 9n)
	await wethApproval.validateBeforeSubmit?.()
	await repApproval.validateBeforeSubmit?.()
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('Review the updated amounts before trying again')
	await waitFor(() => expect(state.hook.state().funding?.bounty).toBeGreaterThan(request.value ?? 0n))
})

test('wrapping keeps enough wallet ETH for the fresh next-block bounty', async () => {
	const state = await setup(fixture => fixture.setHead(100n, 8n))
	await act(() => state.hook.state().setPrice('2'))
	await act(() => state.hook.state().wrap())
	const request = lastRequest(state.requests)
	const funding = state.hook.state().funding
	if (funding === undefined) throw new Error('Missing reviewed funding')
	state.setEth(funding.requiredEth)
	state.setHead(101n, 9n)
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('Wallet funding changed')
	state.setEth(funding.requiredEth + unit)
	await request.validateBeforeSubmit?.()
})

test('fresh approval checks reject changed identities, report sizing and closed deadlines', async () => {
	const state = await setup()
	await act(() => state.hook.state().setPrice('2'))
	await act(() => state.hook.state().approve('rep', 4n * unit))
	const request = lastRequest(state.requests)
	state.values['minimumToken1ReportAttoEth'] = 3n * unit
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('funding changed')
	state.values['minimumToken1ReportAttoEth'] = 2n * unit
	state.values['isPriceReportingOpen'] = false
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('closed')
	state.values['isPriceReportingOpen'] = true
	state.values['reputationToken'] = priceWeth
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('another security pool or branch')
})
test('persistent older report selection survives pending-report and transient snapshot reloads', async () => {
	const state = await setup()
	await act(() => {
		state.hook.state().setPrice('2')
		state.hook.state().setReportId('9')
	})
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	state.values['pendingReportId'] = 12n
	await state.hook.setProps({ target: undefined })
	expect(state.hook.state()).toMatchObject({ priceInput: '2', reportInput: '9' })
	await state.hook.setProps({ target: state.target })
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	await state.hook.setProps({ target: { ...state.target, owner: token } })
	expect(state.hook.state()).toMatchObject({ priceInput: '', reportInput: '' })
})
test('settlement and recovery remain independent after funding closes', async () => {
	const state = await setup(f => {
		f.values['isPriceReportingOpen'] = false
		f.values['pendingReportId'] = 9n
		f.source.setSnapshot(capitalSnapshot({ timestamp: 4_000n }))
	})
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	await act(() => state.hook.state().setPrice('2'))
	expect(state.hook.state().fundingReadError).toBeUndefined()
	expect(state.hook.state().requestReason).toContain('closed')
	expect(state.hook.state().settleReason).toBeUndefined()
	await act(() => state.hook.state().settle())
	expect(lastRequest(state.requests).gas).toBeGreaterThan(1_000_000n)
	await lastRequest(state.requests).validateBeforeSubmit?.()
	state.game.settlementTimestamp = 4_000n
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().recoverReason).toBeUndefined())
	await act(() => state.hook.state().recover())
	await lastRequest(state.requests).validateBeforeSubmit?.()
	state.values['reportOutcome'] = 2n
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().recoverReason).toBe('This report is already recovered.'))
	expect(state.hook.state().withdrawReason).toBeUndefined()
	await act(() => state.hook.state().withdraw())
	expect(state.requests).toHaveLength(3)
})

const settledAndRecovered = (fixture: ReturnType<typeof priceFixture>) => {
	fixture.game.settlementTimestamp = 1_200n
	fixture.values['reportOutcome'] = 1n
}

test('the current report returns the shared funder balance only after its own settlement and recovery', async () => {
	const state = await setup(f => {
		f.values['pendingReportId'] = 9n
	})
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	expect(state.hook.state().withdrawReason).toBe(priceCopy.notSettled)
	state.game.settlementTimestamp = 1_200n
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().withdrawReason).toBe(priceCopy.recoverFirst))
	state.values['reportOutcome'] = 1n
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().withdrawReason).toBeUndefined())
})

test('per-token returns name the empty token while the other still has a balance', async () => {
	const state = await setup(f => {
		f.values['pendingReportId'] = 9n
		settledAndRecovered(f)
		f.setHoldings(1n, 5n)
	})
	await waitFor(() => expect(state.hook.state().report?.repCredit).toBe(4n))
	expect(state.hook.state().withdrawCollateralReason).toBe(priceCopy.noTokenFunding('WETH'))
	expect(state.hook.state().withdrawRepReason).toBeUndefined()
	expect(state.hook.state().withdrawReason).toBeUndefined()
})

test('only the report funder can return released funding, one token per transaction', async () => {
	const state = await setup(f => {
		f.values['pendingReportId'] = 9n
		settledAndRecovered(f)
	})
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	expect(state.hook.state().withdrawReason).toBeUndefined()
	await act(() => state.hook.state().withdraw())
	const withdrawTo = parseAbi(['function withdrawTo(address token,uint256 amount,address to) returns (uint256)'])
	expect(decodeFunctionData({ abi: withdrawTo, data: lastRequest(state.requests).data }).args.slice(0, 1)).toEqual([priceWeth])
	await lastRequest(state.requests).validateBeforeSubmit?.()
	state.values['reportCandidates'] = [token, 1n]
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().report?.sponsor).toBe(token))
	expect(state.hook.state().withdrawReason).toBe(priceCopy.withdrawalRequiresFunder)
	expect(state.hook.state().withdrawCollateralReason).toBe(priceCopy.withdrawalRequiresFunder)
	expect(state.hook.state().canRedirectFunding).toBe(false)
})

test.each(['minimumToken1ReportAttoEth', 'reportCandidates'] as const)('retrying Review can recover a timed-out %s price read', async read => {
	const state = await setup(settledAndRecovered)
	await act(() => state.hook.state().setReportId('9'))
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	await act(() => state.hook.state().withdraw())
	const request = lastRequest(state.requests)
	const { validateBeforeSubmit } = request
	if (validateBeforeSubmit === undefined) throw new Error('Missing price review validation')
	const original = state.values[read]
	const pending = createDeferred<unknown>()
	state.values[read] = pending.promise
	const sendTransaction = mock(async (): Promise<typeof mockTransactionHash> => mockTransactionHash)
	const client = createWalletClient({
		account: owner,
		chain: MAINNET_NETWORK_PROFILE.chain,
		transport: custom({
			request: async () => {
				throw new Error('Unexpected wallet RPC')
			},
		}),
	}).extend(publicActions)
	const reviewed = createReviewedClient({ ...client, sendTransaction, call: async () => ({ data: '0x' }) }, undefined, undefined, undefined, true)
	const shortened = new Proxy(globalThis.setTimeout, {
		apply(schedule, receiver, [handler, delay, ...args]) {
			return Reflect.apply(schedule, receiver, [handler, delay === 15_000 ? 50 : delay, ...args])
		},
	})
	const timer = spyOn(globalThis, 'setTimeout').mockImplementation(shortened)
	try {
		reviewed.onTransactionPlan?.([{ functionName: 'Contract transaction', contractAddress: request.to, data: request.data, value: request.value, validateBeforeSubmit }])
		const sending = reviewed.sendTransaction({ to: request.to, data: request.data, value: request.value })
		void sending.catch(() => undefined)
		await waitFor(() => expect(transactionSteps.value?.reviewCheck?.status).toBe('failed'), { timeout: 400 })
		const failure = transactionSteps.value?.reviewCheck
		if (failure?.status !== 'failed') throw new Error('Expected a failed check')
		expect(failure.message).toBe(currentStateCheckFailed)
		expect(sendTransaction).not.toHaveBeenCalled()
		state.values[read] = original
		failure.retry()
		await waitFor(() => expect(transactionSteps.value?.reviewCheck).toBeUndefined())
		transactionSteps.value?.confirm()
		await expect(sending).resolves.toBe(mockTransactionHash)
		expect(sendTransaction).toHaveBeenCalledTimes(1)
	} finally {
		pending.resolve(original)
		timer.mockRestore()
		transactionSteps.value?.cancel()
	}
})

test('an older report remains readable on a cold open while its RPC reads are unavailable', async () => {
	const state = await setup()
	await act(() => state.hook.state().setReportId('9'))
	await waitFor(() => expect(state.hook.state().report?.wethCredit).toBe(2n * unit))
	const failedClient = state.client.extend(() => ({
		getBlock: async () => {
			throw new Error('RPC unavailable')
		},
	}))
	installActiveEnvironmentForTesting({ ...state.backend, createReadClient: () => failedClient })
	const restored = await renderHookWithProps(useSecurityPoolPrice, { scope: 'branch', target: state.target, actions: state.actions })
	lifecycle.trackRendered(restored)
	await act(() => restored.state().setReportId('9'))
	await waitFor(() => expect(restored.state().error).toContain('RPC unavailable'))
	expect(restored.state().report).toMatchObject({ reportId: 9n, wethCredit: 2n * unit, repCredit: 4n * unit })
	expect(restored.state().withdrawReason).toContain('RPC unavailable')
	await expect(restored.state().withdraw()).rejects.toThrow('RPC unavailable')
	expect(state.requests).toHaveLength(0)
})

test('settlement can complete OpenOracle above the price-acceptance ceiling', async () => {
	const state = await setup(fixture => {
		fixture.values['pendingReportId'] = 9n
		fixture.source.setSnapshot(capitalSnapshot({ timestamp: 1_200n }))
		fixture.setBaseFee(2n)
	})
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	expect(state.hook.state().settleReason).toBeUndefined()
	await act(() => state.hook.state().settle())
	const transaction = lastRequest(state.requests)
	expect(transaction.reviewDescription).toContain('base fee')
	await expect(transaction.validateBeforeSubmit?.()).resolves.toBeUndefined()
})

test('high-base-fee recovery follows the exact candidate simulation and rechecks before signing', async () => {
	const state = await setup(fixture => {
		fixture.values['pendingReportId'] = 9n
		fixture.game.settlementTimestamp = 1_200n
		fixture.source.setSnapshot(capitalSnapshot({ timestamp: 1_200n }))
		fixture.setBaseFee(2n)
	})
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	expect(state.hook.state().recoverReason).toBeUndefined()
	await act(() => state.hook.state().recover())
	const transaction = lastRequest(state.requests)
	await expect(transaction.validateBeforeSubmit?.()).resolves.toBeUndefined()
	expect(state.recoveryCalls).toContainEqual(expect.objectContaining({ address: priceFeed, blockNumber: 10n, gasPrice: 2n }))
	state.setRecoveryCallFailure(new Error('execution reverted: Base fee too high'))
	await expect(transaction.validateBeforeSubmit?.()).rejects.toThrow('ceiling')
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().recoverReason).toContain('ceiling'))
	state.setRecoveryCallFailure(new Error('RPC unavailable'))
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().recoverReason).toContain('RPC unavailable'))
})

test('new report funding stops one challenge period before the fixed preparation cutoff', async () => {
	const state = await setup()
	await act(() => state.hook.state().setPrice('2'))
	await act(() => state.hook.state().approve('rep', 4n * unit))
	const request = lastRequest(state.requests)
	state.source.setSnapshot(capitalSnapshot({ timestamp: 2_700n }))
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('Too little time')
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().snapshot?.timestamp).toBe(2_700n))
	expect(state.hook.state().requestReason).toContain('Too little time')
	expect(state.hook.state().fundingReason).toContain('Too little time')
})

test.each(['weth', 'rep'] as const)('the %s approval review names the exact selected allowance and branch feed spender', async tokenKind => {
	const state = await setup()
	await act(() => state.hook.state().setPrice('2'))
	const amount = 9_125_000_000_000_000_000n
	await act(() => state.hook.state().approve(tokenKind, amount))
	const request = lastRequest(state.requests)
	expect(state.labels.at(-1)).toBe(tokenKind === 'weth' ? 'Approve collateral for report' : 'Approve REP for report')
	expect(request.reviewDescription).toContain(tokenKind === 'weth' ? '9.125 WETH' : '9.125 branch REP')
	expect(request.reviewDescription).toContain(priceFeed)
	expect(decodeFunctionData({ abi, data: request.data })).toEqual({ functionName: 'approve', args: [priceFeed, amount] })
})

test('reports use the connected sponsor while another capital account is selected', async () => {
	const state = await setup()
	await state.hook.setProps({ target: { ...state.target, owner: token }, bidder: state.fork.owner, actions: { ...state.actions, ownerReason: 'Connect the selected owner account.' } })
	await waitFor(() => expect(state.hook.state().loading).toBe(false))
	await act(() => state.hook.state().setPrice('2'))
	expect(state.hook.state().fundingReason).toBeUndefined()
	expect(state.hook.state().snapshot?.owner).toBe(state.fork.owner)
	await act(() => state.hook.state().approve('rep', 4n * unit))
	expect(lastRequest(state.requests).account).toBe(state.fork.owner)
})

test('a sponsor change during fresh price validation invalidates the reviewed action', async () => {
	const state = await setup()
	await act(() => state.hook.state().setPrice('2'))
	await act(() => state.hook.state().approve('rep', 4n * unit))
	const pending = createDeferred<bigint>()
	state.values['minimumToken1ReportAttoEth'] = pending.promise
	const validation = lastRequest(state.requests).validateBeforeSubmit?.()
	if (validation === undefined) throw new Error('Missing pre-submit validation')
	await state.hook.setProps({ bidder: token })
	pending.resolve(2n * unit)
	await expect(validation).rejects.toThrow('wallet environment changed')
})

test('USDC reports require the actual collateral balance before review', async () => {
	const state = await setup(f => {
		reportInStablecoin(f, usdc, 1_999_999n)
		f.setAllowances(100n * unit, 100n * unit)
	})
	await act(() => state.hook.state().setPrice('1'))
	expect(state.hook.state().funding?.wrap).toBe(0n)
	expect(state.hook.state().requestReason).toContain('Insufficient collateral')
	await expect(state.hook.state().request()).rejects.toThrow('Insufficient collateral')
	expect(state.requests).toHaveLength(0)
})

test('USDC reports recheck collateral lost during transaction review', async () => {
	const state = await setup(f => {
		reportInStablecoin(f, usdc, 2_100_000n)
		f.setAllowances(100n * unit, 100n * unit)
	})
	await act(() => state.hook.state().setPrice('1'))
	expect(state.hook.state().requestReason).toBeUndefined()
	await act(() => state.hook.state().request())
	const request = lastRequest(state.requests)
	await request.validateBeforeSubmit?.()
	state.set(usdc, 'balanceOf', 2_099_999n)
	await expect(request.validateBeforeSubmit?.()).rejects.toThrow('Wallet report funding is insufficient')
	expect(state.requests).toHaveLength(1)
})
test("another environment never compares against the previous one's price", async () => {
	const state = await setup(fixture => {
		fixture.values['lastPrice'] = 900n * unit
		fixture.values['lastSettlementTimestamp'] = 1n
	})
	expect(state.hook.state().comparisonPrice).toBe(900n * unit)
	// The other environment's branch read never answers, so only the reset can remove the old reference.
	const pendingClient = { ...state.backend.createReadClient(), readContract: () => new Promise<never>(() => undefined) }
	installActiveEnvironmentForTesting({ ...state.backend, createReadClient: () => pendingClient })
	await state.hook.setProps({ actions: state.actions })
	expect(state.hook.state().comparisonPrice).toBeUndefined()
})

test('an open account funds its own universe price with no preparation step or branch deadline', async () => {
	const state = await setup(undefined, capitalSnapshot())
	expect(state.hook.state().snapshot?.universeId).toBe(0n)
	expect(state.hook.state().reportingDeadline).toBeUndefined()
	await act(() => state.hook.state().setPrice('2'))
	state.setWeth((21n * unit) / 10n)
	state.setAllowances(9n * unit, 8n * unit)
	// A branch would refuse this late report; the account's universe has no activation cutoff.
	state.source.setSnapshot(capitalSnapshot({ timestamp: 2_700n }))
	await act(() => state.hook.state().refresh())
	await waitFor(() => expect(state.hook.state().snapshot?.timestamp).toBe(2_700n))
	expect(state.hook.state().requestReason).toBeUndefined()
	await act(() => state.hook.state().request())
	const request = lastRequest(state.requests)
	expect(state.labels).toEqual([priceCopy.scopes.universe.request])
	expect(request.account).toBe(owner)
	expect(request.reviewDescription).toContain('renews the shared price for this universe')
	expect(request.reviewDescription).not.toContain('branch')
	expect(decodeFunctionData({ abi, data: request.data })).toEqual({ functionName: 'requestSecurityPoolPrice', args: [2n * unit, (21n * unit) / 10n, 15_804_573n * 10_000_000_001n + 101n] })
	await request.validateBeforeSubmit?.()
	await act(() => state.hook.state().approve('rep', 4n * unit))
	expect(lastRequest(state.requests).reviewDescription).toContain('4 REP')
	expect(lastRequest(state.requests).reviewDescription).not.toContain('branch')
})

test('a forked universe stops new reports for itself but still settles the pending one', async () => {
	const state = await setup(
		fixture => {
			fixture.values['isPriceReportingOpen'] = false
			fixture.values['pendingReportId'] = 9n
			fixture.source.setSnapshot(capitalSnapshot({ timestamp: 4_000n }))
		},
		capitalSnapshot({ forkTime: 100n }),
	)
	await waitFor(() => expect(state.hook.state().report?.reportId).toBe(9n))
	await act(() => state.hook.state().setPrice('2'))
	expect(state.hook.state().requestReason).toBe(priceCopy.scopes.universe.closed)
	expect(state.hook.state().settleReason).toBeUndefined()
	await act(() => state.hook.state().settle())
	expect(state.requests).toHaveLength(1)
})

test('a universe still importing its fork sends reporters to the branch, which knows the activation deadline', async () => {
	const state = await setup(undefined, capitalSnapshot({ importing: true }))
	await act(() => state.hook.state().setPrice('2'))
	expect(state.hook.state().requestReason).toBe(priceCopy.scopes.universe.waitForStart)
	await expect(state.hook.state().request()).rejects.toThrow(priceCopy.scopes.universe.waitForStart)
	expect(state.requests).toHaveLength(0)
})

test('with nothing to price, the report waits for a target instead of loading forever', async () => {
	const state = await setup()
	await state.hook.setProps({ target: undefined })
	expect(state.hook.state().loading).toBe(false)
	expect(state.hook.state().refreshReason).toBe(priceCopy.scopes.branch.missingTarget)
	await state.hook.setProps({ scope: 'universe' })
	expect(state.hook.state().loading).toBe(false)
	expect(state.hook.state().refreshReason).toBe(priceCopy.scopes.universe.missingTarget)
})

test('a collateral approval over an existing allowance is one approval with the requested amount', async () => {
	const state = await setup(f => {
		reportInStablecoin(f, usdc, 2_100_000n)
		f.set(usdc, 'allowance', 1n)
		f.setAllowances(1n, 0n)
	}, capitalSnapshot())
	await act(() => state.hook.state().setPrice('1'))
	await act(() => state.hook.state().approve('weth', 2_000_000n))
	await lastRequest(state.requests).validateBeforeSubmit?.()
	expect(state.actionIds).toEqual(['approveSecurityPoolPriceWeth:universe'])
	expect(decodeFunctionData({ abi, data: lastRequest(state.requests).data }).args).toEqual([priceFeed, 2_000_000n])
})
