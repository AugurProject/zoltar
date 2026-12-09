import { afterEach, expect, mock, spyOn, test } from 'bun:test'
import { decodeFunctionData, encodeAbiParameters, encodeEventTopics, maxUint256, parseAbi, parseAbiParameters, zeroAddress, zeroHash, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { getOpenOracleGameTuple, OPEN_ORACLE_FLAG_STORE_ALL, OPEN_ORACLE_FLAG_TIME_TYPE } from '@zoltar/open-oracle-shared/openOracle/openOracle'
import { acceptedSecurityPoolPriceReport, buildSecurityPoolPriceFundingWithdrawal, buildSecurityPoolPriceTokenWithdrawal, loadSecurityPoolBranchPrice, loadSecurityPoolPriceFunds, loadSecurityPoolPriceReport, submittedSecurityPoolPriceReport } from '@zoltar/ui-statoblast-shared/protocol/securityPoolPrice.js'
import { sendSecurityPoolTransaction } from '@zoltar/ui-statoblast-shared/protocol/securityPool.js'
import { createReviewedClient } from '@zoltar/ui-statoblast-shared/protocol/reviewedClient.js'
import { transactionSteps } from '@zoltar/ui-core-shared/transactions/transactionSteps.js'
import { createDeferred } from '@zoltar/ui-core-shared/tests/testUtils/deferred.js'
import { waitFor } from '@zoltar/ui-core-shared/tests/testUtils/queries.js'
import { asWriteClient, createMockWriteClient, createMulticallStub } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { resetActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { MAINNET_NETWORK_PROFILE } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { priceFixture, priceFeed, priceOracle, priceWeth } from './priceFixture.js'
import * as priceCopy from '@zoltar/ui-statoblast-shared/copy/securityPoolPrice.js'
import { capital, owner, securityPool, token, unit } from './capitalFixture.js'

afterEach(resetActiveEnvironmentForTesting)

test('price funds find the funder’s latest operation report without a device record or global scan', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'sponsorOperationReport', 9n)
	const branch = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	fixture.reads.length = 0
	const client = {
		getBlock: fixture.client.getBlock,
		multicall: createMulticallStub(({ blockNumber, contracts }) => Promise.all(contracts.map(contract => fixture.client.readContract({ ...contract, blockNumber })))),
	}
	const snapshot = { ...branch, priceFeed, collateralToken: priceWeth }
	const result = await loadSecurityPoolPriceFunds(client, MAINNET_NETWORK_PROFILE, snapshot, owner)
	expect(result).toEqual([{ reportId: 9n, funder: owner }])
	expect(fixture.reads.find(request => request.functionName === 'sponsorOperationReport')?.args).toEqual([owner])
	expect(fixture.reads.some(request => request.functionName === 'nextReportId')).toBe(false)
	expect(new Set(fixture.reads.map(request => request.blockNumber))).toEqual(new Set([branch.blockNumber]))
})

test('a funder’s pooled OpenOracle balance is counted once across its reports', async () => {
	const fixture = priceFixture()
	fixture.set(priceFeed, 'sponsorOperationReport', 8n)
	fixture.values['pendingReportId'] = 9n
	const branch = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	const settled = new Set<bigint>([8n, 9n])
	const client = {
		getBlock: fixture.client.getBlock,
		multicall: createMulticallStub(({ blockNumber, contracts }) =>
			Promise.all(
				contracts.map(contract => {
					// Report 8 was returned long ago; report 9 locks funds until it settles.
					if (contract.functionName === 'storedGame' && Array.isArray(contract.args) && typeof contract.args[0] === 'bigint') return getOpenOracleGameTuple({ ...fixture.game, settlementTimestamp: settled.has(contract.args[0]) ? 1_100n : 0n })
					return fixture.client.readContract({ ...contract, blockNumber })
				}),
			),
		),
	}
	const snapshot = { ...branch, priceFeed, collateralToken: priceWeth }
	const funds = () => loadSecurityPoolPriceFunds(client, MAINNET_NETWORK_PROFILE, snapshot, owner)
	fixture.reads.length = 0
	expect(await funds()).toEqual([{ reportId: 9n, funder: owner }])
	expect(fixture.reads.filter(request => request.functionName === 'tokenHolder')).toHaveLength(2)
	settled.delete(9n)
	expect(await funds()).toEqual([{ reportId: 9n, funder: owner }])
	settled.add(9n)
	fixture.setHoldings(1n, 1n)
	expect(await funds()).toEqual([])
})

test('direct report authentication pins stored preimages and subtracts oracle credit sentinels', async () => {
	const fixture = priceFixture()
	const snapshot = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	fixture.reads.length = 0
	const report = await loadSecurityPoolPriceReport(fixture.client, snapshot, 9n)
	expect(report).toMatchObject({ reportId: 9n, sponsor: owner, outcome: 0n, eligibleAt: 1_100n, wethCredit: 2n * unit, repCredit: 4n * unit })
	expect(new Set(fixture.reads.map(request => request.blockNumber))).toEqual(new Set([snapshot.blockNumber]))
	expect(fixture.reads.length).toBeLessThan(16)
	fixture.set(priceOracle, 'tokenHolder', 1n)
	expect(await loadSecurityPoolPriceReport(fixture.client, snapshot, 9n)).toMatchObject({ wethCredit: 0n, repCredit: 0n })
})
test('the funder withdraws each released token from its OpenOracle balance to itself or a chosen recipient', async () => {
	const fixture = priceFixture()
	const snapshot = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	const report = await loadSecurityPoolPriceReport(fixture.client, snapshot, 9n)
	const abi = parseAbi(['function withdrawTo(address token,uint256 amount,address to) returns (uint256)'])
	const rep = buildSecurityPoolPriceTokenWithdrawal(snapshot, report, 'rep', owner)
	const collateral = buildSecurityPoolPriceTokenWithdrawal(snapshot, report, 'collateral', securityPool)
	expect(rep).toMatchObject({ account: owner, to: priceOracle, value: 0n })
	expect(decodeFunctionData({ abi, data: rep.data })).toEqual({ functionName: 'withdrawTo', args: [token, maxUint256, owner] })
	expect(decodeFunctionData({ abi, data: collateral.data })).toEqual({ functionName: 'withdrawTo', args: [priceWeth, maxUint256, securityPool] })
	expect(() => buildSecurityPoolPriceTokenWithdrawal({ ...snapshot, owner: securityPool }, report, 'rep', owner)).toThrow(priceCopy.withdrawalRequiresFunder)
	expect(() => buildSecurityPoolPriceTokenWithdrawal(snapshot, report, 'rep', priceOracle)).toThrow('Enter a valid recipient address other than OpenOracle.')
	expect(() => buildSecurityPoolPriceTokenWithdrawal(snapshot, report, 'rep', zeroAddress)).toThrow('Enter a valid recipient address other than OpenOracle.')
})
test('returning the funder’s OpenOracle balance withdraws the collateral first and then the REP', async () => {
	const fixture = priceFixture()
	const snapshot = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	const report = await loadSecurityPoolPriceReport(fixture.client, snapshot, 9n)
	const abi = parseAbi(['function withdrawTo(address token,uint256 amount,address to) returns (uint256)'])
	expect(decodeFunctionData({ abi, data: buildSecurityPoolPriceFundingWithdrawal(snapshot, report).data })).toEqual({ functionName: 'withdrawTo', args: [priceWeth, maxUint256, owner] })
	expect(decodeFunctionData({ abi, data: buildSecurityPoolPriceFundingWithdrawal(snapshot, { ...report, wethCredit: 0n }).data })).toEqual({ functionName: 'withdrawTo', args: [token, maxUint256, owner] })
	expect(() => buildSecurityPoolPriceFundingWithdrawal({ ...snapshot, owner: securityPool }, report)).toThrow(priceCopy.withdrawalRequiresFunder)
})
test.each(['funder', 'token', 'callback', 'feed as callback', 'relay', 'stored flags', 'time flag', 'state hash', 'block hash'])('report authentication rejects mismatched %s', async mismatch => {
	const fixture = priceFixture()
	const snapshot = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	if (mismatch === 'funder') fixture.set(priceFeed, 'reportCandidates', [zeroAddress, 1n])
	if (mismatch === 'token') fixture.game.token2 = priceWeth
	if (mismatch === 'callback') fixture.game.callbackContract = token
	if (mismatch === 'feed as callback') fixture.game.callbackContract = priceFeed
	if (mismatch === 'relay') fixture.set(priceFeed, 'reportCallback', token)
	if (mismatch === 'stored flags') fixture.game.flags &= ~OPEN_ORACLE_FLAG_STORE_ALL
	if (mismatch === 'time flag') fixture.game.flags &= ~OPEN_ORACLE_FLAG_TIME_TYPE
	if (mismatch === 'state hash') fixture.set(priceOracle, 'oracleGame', zeroHash)
	const captured = mismatch === 'block hash' ? { ...snapshot, blockHash: `0x${'11'.repeat(32)}` satisfies Hex } : snapshot
	await expect(loadSecurityPoolPriceReport(fixture.client, captured, 9n)).rejects.toThrow()
})
test('receipt captures an indexed report ID while ignoring unrelated feed logs', () => {
	const abi = parseAbi(['event PriceRequested(uint256 indexed reportId,uint256 pendingReportMaxSettlementBaseFeeAttoEthPerGas)', 'event UnrelatedFeedEvent(uint256 indexed reportId,uint256 amount)'])
	const base = { address: priceFeed, blockHash: zeroHash, blockNumber: 10n, transactionHash: zeroHash, transactionIndex: 0n, logIndex: 0n, removed: false }
	const receipt = {
		logs: [
			{ ...base, topics: encodeEventTopics({ abi, eventName: 'UnrelatedFeedEvent', args: { reportId: 9n } }).filter(topic => topic !== null), data: encodeAbiParameters(parseAbiParameters('uint256'), [100n]) },
			{ ...base, logIndex: 1n, topics: encodeEventTopics({ abi, eventName: 'PriceRequested', args: { reportId: 9n } }).filter(topic => topic !== null), data: encodeAbiParameters(parseAbiParameters('uint256'), [1n]) },
		],
	}
	expect(submittedSecurityPoolPriceReport(receipt, priceFeed)).toBe(9n)
	expect(submittedSecurityPoolPriceReport(receipt, token)).toBeUndefined()
})

test('an accepted report ID requires the verified ledger’s canonical price checkpoint in the same receipt', () => {
	const abi = parseAbi(['event CapitalPriceAccepted(uint256 price,uint48 validUntil)', 'event PriceReported(uint256 indexed reportId,uint256 price,uint256 lastSettlementTimestamp)'])
	const base = { blockHash: zeroHash, blockNumber: 10n, transactionHash: zeroHash, transactionIndex: 0n, logIndex: 0n, removed: false }
	const checkpoint = {
		...base,
		address: capital,
		topics: encodeEventTopics({ abi, eventName: 'CapitalPriceAccepted' }).filter(topic => topic !== null),
		data: encodeAbiParameters(parseAbiParameters('uint256,uint48'), [unit, 1_700]),
	}
	const reported = {
		...base,
		address: priceFeed,
		logIndex: 1n,
		topics: encodeEventTopics({ abi, eventName: 'PriceReported', args: { reportId: 9n } }).filter(topic => topic !== null),
		data: encodeAbiParameters(parseAbiParameters('uint256,uint256'), [unit, 1_100n]),
	}
	expect(acceptedSecurityPoolPriceReport({ logs: [checkpoint, reported] }, priceFeed, capital, 600n)).toEqual({ reportId: 9n, price: unit, observedAt: 1_100n })
	expect(acceptedSecurityPoolPriceReport({ logs: [reported] }, priceFeed, capital, 600n)).toBeUndefined()
	expect(acceptedSecurityPoolPriceReport({ logs: [{ ...checkpoint, address: token }, reported] }, priceFeed, capital, 600n)).toBeUndefined()
	expect(acceptedSecurityPoolPriceReport({ logs: [checkpoint, reported] }, token, capital, 600n)).toBeUndefined()
	expect(acceptedSecurityPoolPriceReport({ logs: [checkpoint, reported] }, priceFeed, capital, 599n)).toBeUndefined()
})
test('security pool sender preserves explicit callback gas for simulation, review and sending', async () => {
	const observed: (bigint | undefined)[] = []
	const writer = asWriteClient(createMockWriteClient(request => observed.push(request.gas)))
	await sendSecurityPoolTransaction(
		{
			...writer,
			account: { address: owner, type: 'json-rpc' },
			chain: MAINNET_NETWORK_PROFILE.chain,
			call: async request => {
				observed.push(request.gas)
				return { data: undefined }
			},
			onTransactionPlan: requests => {
				const step = requests[0]
				const gas = step === undefined ? undefined : Reflect.get(step, 'gas')
				if (gas !== undefined && typeof gas !== 'bigint') throw new Error('Invalid review gas')
				observed.push(gas)
			},
		},
		{ account: owner, to: priceOracle, data: '0x', gas: 2_000_000n },
		'Settle report',
	)
	expect(observed).toEqual([2_000_000n, 2_000_000n, 2_000_000n])
})

test('Capital review allows successive slow validation and simulation requests', async () => {
	const requests: Hex[] = []
	const writer = asWriteClient(
		createMockWriteClient(request => {
			if (request.data !== undefined) requests.push(request.data)
		}),
	)
	const shortened = new Proxy(globalThis.setTimeout, {
		apply(schedule, receiver, [handler, delay, ...args]) {
			return Reflect.apply(schedule, receiver, [handler, delay === 15_000 ? 40 : delay, ...args])
		},
	})
	const timer = spyOn(globalThis, 'setTimeout').mockImplementation(shortened)
	try {
		const client = {
			...writer,
			account: { address: owner, type: 'json-rpc' },
			chain: MAINNET_NETWORK_PROFILE.chain,
			call: async () => {
				await Bun.sleep(25)
				return { data: undefined }
			},
		}
		await sendSecurityPoolTransaction(client, { account: owner, to: priceOracle, data: '0x' }, 'Review', async () => {
			await Bun.sleep(25)
		})
		expect(requests).toEqual(['0x'])
	} finally {
		timer.mockRestore()
	}
})

test('Capital opens review while its preflight is still reading', async () => {
	const abort = new AbortController()
	const reading = createDeferred<void>()
	const sent = mock(() => undefined)
	const call = mock(async () => ({ data: undefined }))
	const client = createReviewedClient({ ...asWriteClient(createMockWriteClient(sent)), account: { address: owner, type: 'json-rpc' }, chain: MAINNET_NETWORK_PROFILE.chain, call }, undefined, abort.signal, undefined, true)
	const sending = sendSecurityPoolTransaction(client, { account: owner, to: priceOracle, data: '0x', validateBeforeSubmit: () => reading.promise }, 'Claim earnings')
	const settled = sending.catch(() => undefined)
	try {
		await waitFor(() => expect(transactionSteps.value?.reviewCheck?.status).toBe('checking'), { timeout: 300 })
		expect(call).not.toHaveBeenCalled()
		expect(sent).not.toHaveBeenCalled()
		reading.resolve()
		await waitFor(() => expect(transactionSteps.value?.reviewCheck).toBeUndefined())
		expect(call).toHaveBeenCalledTimes(1)
		transactionSteps.value?.confirmStep(0)
		await sending
		expect(sent).toHaveBeenCalledTimes(1)
	} finally {
		abort.abort()
		reading.resolve()
		await settled
	}
})

test('#1252 the UI security pool adapter preserves the base fee for bounty quotes', async () => {
	const fixture = priceFixture()
	fixture.setBaseFee(7n)
	const snapshot = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	expect(snapshot.observation?.bounty).toBe(15_804_573n * (10_000_000_000n + 7n) + 101n)
})

test('released report funding is read from the funder’s own OpenOracle balance', async () => {
	const fixture = priceFixture()
	const snapshot = await loadSecurityPoolBranchPrice(fixture.client, securityPool, owner, 42n)
	fixture.reads.length = 0
	await loadSecurityPoolPriceReport(fixture.client, snapshot, 9n)
	const holders = fixture.reads.filter(request => request.functionName === 'tokenHolder')
	expect(holders.map(request => request.args)).toEqual([
		[owner, priceWeth],
		[owner, token],
	])
	expect(holders.every(request => request.address === priceOracle)).toBe(true)
})
