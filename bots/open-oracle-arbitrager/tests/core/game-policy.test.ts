import { describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/bot-shared/ethereum'
import { OPEN_ORACLE_FLAG_STORE_ALL, OPEN_ORACLE_FLAG_TIME_TYPE, OPEN_ORACLE_FLAG_TRACK_DISPUTES, type OpenOracleStatePreimage } from '@zoltar/open-oracle-shared/openOracle/openOracle'
import { OPEN_ORACLE_FLAG_FEES_ONLY_AT_HALT, OPEN_ORACLE_FLAG_FLEXIBLE_ESCALATION, OPEN_ORACLE_FLAG_STORE_SETTLEMENT_ELIGIBILITY } from '../../../../solidity/ts/testSupport/openOracle/statePreimage.ts'
import { gamePolicyMismatch, retainedReportIds, type CoordinatorGamePolicy } from '#core/game-policy'

const coordinator = '0x0000000000000000000000000000000000000001' as Address
const other = '0x0000000000000000000000000000000000000002' as Address
const openOracle = '0x0000000000000000000000000000000000000003' as Address
const weth = '0x0000000000000000000000000000000000000004' as Address
const rep = '0x0000000000000000000000000000000000000005' as Address
const feeRecipient = '0x0000000000000000000000000000000000000006' as Address
const relay = '0x0000000000000000000000000000000000000007' as Address

const policy = {
	callbackGasLimit: 4_000_000n,
	coordinator,
	disputeDelay: 60n,
	feePercentage: 10_000n,
	flags: OPEN_ORACLE_FLAG_TIME_TYPE | OPEN_ORACLE_FLAG_TRACK_DISPUTES | OPEN_ORACLE_FLAG_STORE_ALL,
	multiplier: 140n,
	openOracle,
	protocolFee: 20_000n,
	protocolFeeRecipient: feeRecipient,
	settlementTime: 86_400n,
	token1: weth,
	token2: rep,
} satisfies CoordinatorGamePolicy

const report = {
	game: {
		callbackContract: coordinator,
		callbackGasLimit: policy.callbackGasLimit,
		currentAmount1: 1_000_000n,
		currentAmount2: 2_000_000n,
		currentReporter: other,
		disputeDelay: policy.disputeDelay,
		escalationHalt: 10_000_000n,
		feePercentage: policy.feePercentage,
		flags: policy.flags,
		lastReportOppoTime: 99n,
		multiplier: policy.multiplier,
		numReports: 2n,
		protocolFee: policy.protocolFee,
		protocolFeeRecipient: policy.protocolFeeRecipient,
		reportTimestamp: 100n,
		settlementTime: policy.settlementTime,
		settlementTimestamp: 0n,
		settlerRewardAttoEth: 1n,
		token1: weth,
		token2: rep,
	},
	helper: {
		blockNumber: 90n,
		blockTimestamp: 95n,
		creator: coordinator,
		reportId: 7n,
	},
} satisfies OpenOracleStatePreimage

describe('trusted coordinator game policy', () => {
	test('authenticates each shared candidate only for its canonical report id', () => {
		const sharedPolicy = { ...policy, reportCallback: relay, reportSponsors: { '7': other } }
		const sharedReport = { ...report, game: { ...report.game, callbackContract: relay } }
		expect(gamePolicyMismatch(sharedReport, [sharedPolicy], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch({ ...sharedReport, helper: { ...sharedReport.helper, reportId: 8n } }, [sharedPolicy], openOracle)).toBe('Report creator is not an approved coordinator')
		expect(gamePolicyMismatch({ ...sharedReport, helper: { ...sharedReport.helper, creator: other } }, [sharedPolicy], openOracle)).toBe('Report creator is not an approved coordinator')
		// A shared feed settles only through its callback relay, never a callback naming the feed itself.
		expect(gamePolicyMismatch(report, [sharedPolicy], openOracle)).toBe('Settlement callback is not the report coordinator')
		expect(gamePolicyMismatch({ ...sharedReport, game: { ...sharedReport.game, callbackContract: other } }, [sharedPolicy], openOracle)).toBe('Settlement callback is not the report coordinator')
	})
	test('accepts only the exact safe coordinator template', () => {
		expect(gamePolicyMismatch(report, [policy], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch({ ...report, helper: { ...report.helper, creator: other } }, [policy], openOracle)).toBe('Report creator is not an approved coordinator')
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, callbackContract: other } }, [policy], openOracle)).toBe('Settlement callback is not the report coordinator')
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, callbackGasLimit: 4_000_001n } }, [policy], openOracle)).toBe('Callback gas limit differs from the approved coordinator template')
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, multiplier: 141n } }, [policy], openOracle)).toBe('Multiplier differs from the approved coordinator template')
	})

	test('a shared-feed report may add sponsor operation gas to the template, up to the feed callback cap', () => {
		const sharedPolicy = { ...policy, reportCallback: relay, reportSponsors: { '7': other } }
		const sharedReport = (callbackGasLimit: bigint) => ({ ...report, game: { ...report.game, callbackContract: relay, callbackGasLimit } })
		const outside = 'Callback gas limit is outside the approved shared-feed range'
		expect(gamePolicyMismatch(sharedReport(policy.callbackGasLimit), [sharedPolicy], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch(sharedReport(policy.callbackGasLimit + 3_100_000n), [sharedPolicy], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch(sharedReport(10_000_000n), [sharedPolicy], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch(sharedReport(policy.callbackGasLimit - 1n), [sharedPolicy], openOracle)).toBe(outside)
		expect(gamePolicyMismatch(sharedReport(10_000_001n), [sharedPolicy], openOracle)).toBe(outside)
	})
	test('a coordinator that is not a shared feed still needs the exact template callback gas', () => {
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, callbackGasLimit: policy.callbackGasLimit + 3_100_000n } }, [policy], openOracle)).toBe('Callback gas limit differs from the approved coordinator template')
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, callbackGasLimit: policy.callbackGasLimit - 1n } }, [policy], openOracle)).toBe('Callback gas limit differs from the approved coordinator template')
		expect(gamePolicyMismatch(report, [policy], openOracle)).toBeUndefined()
	})

	test('accepts coordinator flag templates 6 and 7 while rejecting every unexpected optional bit', () => {
		const blockPolicy = {
			...policy,
			flags: OPEN_ORACLE_FLAG_TRACK_DISPUTES | OPEN_ORACLE_FLAG_STORE_ALL,
			settlementTime: 480n,
		}
		const blockReport = {
			...report,
			game: { ...report.game, flags: blockPolicy.flags, settlementTime: blockPolicy.settlementTime },
		}
		expect(gamePolicyMismatch(report, [policy], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch(blockReport, [blockPolicy], openOracle)).toBeUndefined()

		for (const optionalFlag of [OPEN_ORACLE_FLAG_STORE_SETTLEMENT_ELIGIBILITY, OPEN_ORACLE_FLAG_FEES_ONLY_AT_HALT, OPEN_ORACLE_FLAG_FLEXIBLE_ESCALATION]) {
			expect(gamePolicyMismatch({ ...report, game: { ...report.game, flags: report.game.flags | optionalFlag } }, [policy], openOracle)).toBe('Flags differs from the approved coordinator template')
			expect(gamePolicyMismatch({ ...blockReport, game: { ...blockReport.game, flags: blockReport.game.flags | optionalFlag } }, [blockPolicy], openOracle)).toBe('Flags differs from the approved coordinator template')
		}
	})

	test('rejects unsafe parameters even when a configured coordinator exposes them', () => {
		const unsafeCallback = { ...policy, callbackGasLimit: 2n ** 32n - 1n }
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, callbackGasLimit: unsafeCallback.callbackGasLimit } }, [unsafeCallback], openOracle)).toBe('Callback gas limit exceeds the arbitrager safety bound')
		const unsafeSettlement = { ...policy, settlementTime: 604_801n }
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, settlementTime: unsafeSettlement.settlementTime } }, [unsafeSettlement], openOracle)).toBe('Settlement time exceeds the arbitrager safety bound')
		const unsafeMultiplier = { ...policy, multiplier: 201n }
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, multiplier: unsafeMultiplier.multiplier } }, [unsafeMultiplier], openOracle)).toBe('Multiplier exceeds the arbitrager safety bound')
		const noStoredState = { ...policy, flags: policy.flags & ~OPEN_ORACLE_FLAG_STORE_ALL }
		expect(gamePolicyMismatch({ ...report, game: { ...report.game, flags: noStoredState.flags } }, [noStoredState], openOracle)).toBe('Stored OpenOracle state is required for durable lifecycle recovery')
	})

	test('#1274: accepts operator-allowlisted collateral as token1 and names any other token1', () => {
		const usdc = '0x0000000000000000000000000000000000000007' as Address
		const usdcReport = { ...report, game: { ...report.game, token1: usdc } }
		expect(gamePolicyMismatch(usdcReport, [{ ...policy, collateralTokens: [usdc] }], openOracle)).toBeUndefined()
		expect(gamePolicyMismatch(usdcReport, [policy], openOracle)).toBe(`Report token1 ${usdc} is neither WETH nor an allowlisted collateral token`)
		expect(gamePolicyMismatch({ ...usdcReport, game: { ...usdcReport.game, token2: other } }, [{ ...policy, collateralTokens: [usdc] }], openOracle)).toBe('Token pair differs from the approved coordinator template')
	})

	test('retains only approved reports in execution mode and bounds diagnostic reports', () => {
		const reports = new Map([
			[1n, { latest: report }],
			[2n, { latest: { ...report, helper: { ...report.helper, creator: other, reportId: 2n } } }],
			[3n, { latest: { ...report, helper: { ...report.helper, creator: other, reportId: 3n } } }],
		])
		expect([...retainedReportIds(reports, [policy], openOracle, 2)]).toEqual([1n])
		expect([...retainedReportIds(reports, [], openOracle, 2)]).toEqual([3n, 2n])
	})
})
