import { testDouble } from '@zoltar/ui-core-shared/tests/testUtils/testDouble.js'
import type { ReadClient } from '@zoltar/ui-core-shared/types/contracts.js'
import { getAddress, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { getOpenOracleGameTuple, hashOpenOracleStatePreimage, OPEN_ORACLE_FLAG_STORE_ALL, OPEN_ORACLE_FLAG_TRACK_DISPUTES, OPEN_ORACLE_FLAG_TIME_TYPE, type OpenOracleStatePreimage } from '@zoltar/open-oracle-shared/openOracle/openOracle'
import { loadSecurityPoolForkSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { createMockReadClient } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { installActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { securityPoolReadClient } from '@zoltar/ui-statoblast-shared/protocol/securityPool.js'
import { capitalClient, expectForkCoordinatorDeadlineRead } from './capitalClient.js'
import { capitalSnapshot, owner, securityPool, token, unit, collateralToken } from './capitalFixture.js'

export const priceFeed = getAddress('0x0000000000000000000000000000000000000081')
export const priceWeth = collateralToken
export const priceOracle = getAddress('0x0000000000000000000000000000000000000083')
/** The settlement relay every report of the feed names as its OpenOracle callback. */
export const priceReportCallback = getAddress('0x0000000000000000000000000000000000000084')
export function priceFixture(account = capitalSnapshot({ forkTime: 100n })) {
	const source = capitalClient(account)
	const values: Record<string, unknown> = {
		getForkChoiceDeadline: 500n,
		getForkRecapitalizationDeadline: 3_000n,
		forks: [100n * unit, 20n * unit, 10n * unit, 10n * unit, 0n, 0n, 0n, true, false, true],
		choices: [1n, true],
		getChildUniverseId: 42n,
		branches: [0n, 1n, 0n, 0n, 0n, true, true, false, zeroAddress, 0n],
		seedPool: token,
		getQuestions: [123n],
		getQuestionLedger: token,
		securityPoolOf: securityPool,
		getQuestionLedgerOriginId: `0x${'11'.repeat(32)}`,
		priceFeed,
		sharedPriceFeeds: priceFeed,
		isPriceReportingOpen: true,
		reputationToken: token,
		weth: priceWeth,
		collateralToken: priceWeth,
		openOracle: priceOracle,
		oracleExposure: 100n * unit,
		minimumReportCollateral: unit,
		escalationHaltMultiplierBps: 30000n,
		minimumToken1ReportAttoEth: 2n * unit,
		minimumToken2ReportAttoRep: 0n,
		initialReportPriorityFeeAttoEthPerGas: 10_000_000_000n,
		getSettlementCallbackGasLimit: 4_000_000n,
		maxSettlementBaseFeeMultiplierBps: 30_000n,
		lastPrice: unit,
		lastSettlementTimestamp: 800n,
		priceValidityWindowSeconds: 600n,
		settlementTime: 300n,
		pendingReportId: 0n,
		reportCandidates: [owner, 1n],
		reportCallback: priceReportCallback,
		reportOutcome: 0n,
	}
	const scoped = new Map<string, unknown>()
	let wethBalanceAttoEth = 0n
	// OpenOracle balances include the virtual one-unit sentinel.
	let collateralHolding = 2n * unit + 1n
	let repHolding = 4n * unit + 1n
	let wethAllowanceAttoEth = 0n
	let repAllowanceAttoRep = 0n
	let baseFeePerGas = 0n
	let head: bigint | undefined
	let ethBalanceAttoEth: bigint | undefined
	let recoveryCallFailure: Error | undefined
	const recoveryCalls: Parameters<ReadClient['simulateContract']>[0][] = []
	const game: OpenOracleStatePreimage['game'] = {
		callbackContract: priceReportCallback,
		callbackGasLimit: 1_000_000n,
		currentAmount1: 2n * unit,
		currentAmount2: 4n * unit,
		currentReporter: owner,
		disputeDelay: 0n,
		escalationHalt: 0n,
		feePercentage: 0n,
		flags: OPEN_ORACLE_FLAG_TIME_TYPE | OPEN_ORACLE_FLAG_STORE_ALL | OPEN_ORACLE_FLAG_TRACK_DISPUTES,
		lastReportOppoTime: 1n,
		multiplier: 100n,
		numReports: 1n,
		protocolFee: 0n,
		protocolFeeRecipient: zeroAddress,
		reportTimestamp: 800n,
		settlementTime: 300n,
		settlementTimestamp: 0n,
		settlerRewardAttoEth: 101n,
		token1: priceWeth,
		token2: token,
	}
	const reads: { functionName: string; blockNumber?: bigint | undefined; address: Address; args?: readonly unknown[] | undefined }[] = []
	const client = source.client.extend(() =>
		createMockReadClient(async request => {
			reads.push(request)
			expectForkCoordinatorDeadlineRead(request)
			const override = `${request.address}:${request.functionName}`
			if (scoped.has(override)) return scoped.get(override)
			if (request.functionName === 'securityPoolFactory') return source.client.readContract({ ...request, address: securityPool, functionName: 'factory' })
			if (request.functionName === 'universeId') return request.address === priceFeed ? 42n : 0n
			if (request.functionName === 'balanceOf' && request.address === priceWeth) return wethBalanceAttoEth
			if (request.functionName === 'allowance') return request.address === priceWeth ? wethAllowanceAttoEth : repAllowanceAttoRep
			if (request.functionName === 'tokenHolder') return request.args?.[1] === priceWeth ? collateralHolding : repHolding
			const id = typeof request.args?.[0] === 'bigint' ? request.args[0] : 9n
			const preimage = { game, helper: { creator: priceFeed, blockTimestamp: 800n, blockNumber: 8n, reportId: id } }
			if (request.functionName === 'storedGame') return getOpenOracleGameTuple(game)
			if (request.functionName === 'storedHelper') return [priceFeed, 800n, 8n]
			if (request.functionName === 'oracleGame') return hashOpenOracleStatePreimage(preimage)
			if (request.functionName === 'disputeHistory') return [2n * unit, 4n * unit, 0n, 800n]
			if (request.functionName in values) return values[request.functionName]
			return source.client.readContract(request)
		}),
	)
	const pricedClient = client.extend(() => ({
		simulateContract: testDouble<ReadClient['simulateContract']>(async (request: Parameters<ReadClient['simulateContract']>[0]) => {
			recoveryCalls.push(request)
			if (recoveryCallFailure !== undefined) throw recoveryCallFailure
			return { result: undefined }
		}),
		getBalance: async (args: Parameters<ReadClient['getBalance']>[0]) => ethBalanceAttoEth ?? (await client.getBalance(args)),
		getBlock: async () => {
			const block = await client.getBlock()
			return { ...block, number: head ?? block.number, baseFeePerGas }
		},
	}))
	const backend = { ...source.backend, createReadClient: () => pricedClient }
	installActiveEnvironmentForTesting(backend)
	return {
		source,
		values,
		game,
		reads,
		client: pricedClient,
		backend,
		fork: () => loadSecurityPoolForkSnapshot({ client: securityPoolReadClient(client), securityPool, owner, universeId: 0n, outcomeIndex: 1n }),
		/** Sets the funder's OpenOracle balances, including the one-unit sentinel. */
		setHoldings: (collateral: bigint, rep: bigint) => {
			collateralHolding = collateral
			repHolding = rep
		},
		setWeth: (amount: bigint) => {
			wethBalanceAttoEth = amount
		},
		setAllowances: (weth: bigint, rep: bigint) => {
			wethAllowanceAttoEth = weth
			repAllowanceAttoRep = rep
		},
		recoveryCalls,
		setRecoveryCallFailure: (failure: Error | undefined) => {
			recoveryCallFailure = failure
		},
		setEth: (balance: bigint) => {
			ethBalanceAttoEth = balance
		},
		setHead: (blockNumber: bigint, fee: bigint) => {
			head = blockNumber
			baseFeePerGas = fee
		},
		setBaseFee: (fee: bigint) => {
			baseFeePerGas = fee
		},
		set: (address: Address, name: string, value: unknown) => {
			scoped.set(`${address}:${name}`, value)
		},
	}
}
