import { describe, expect, test } from 'bun:test'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
} from '../../types/contractArtifact'
import { securityPoolEconomics, unit, useSecurityPoolFixture } from './securityPoolFixture'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { approveToken } from '../../testSupport/simulator/utils/utilities'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { loadSecurityPoolCapitalSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { settlementOf } from '../../testSupport/securityPoolModules'

const DAY = 86_400n
const HOUR = 3_600n
const yearBps = 10_000n * 365n * DAY

/** Reads the question's settlement state in collateral units. */
const useQuestionState = (fixture: ReturnType<typeof useSecurityPoolFixture>) => async () => {
	const client = fixture.owner()
	const engine = await client.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
	const book = await client.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'ledger' })
	const bookId = await client.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'bookIds', args: [fixture.base.genesisUniverse] })
	return (await client.readContract({ abi: bookArtifact.abi, address: book, functionName: 'question', args: [bookId, fixture.base.questionId] }))[0]
}

// One fee streams module vests purchase fees (schedule 0) and resolution fees (schedule 1).
const RESOLUTION_FEES = 1
const useStreams = (fixture: ReturnType<typeof useSecurityPoolFixture>) => async () => ({ abi: streamsArtifact.abi, address: await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'feeStreams' }) })

describe('Statoblast: fees release no faster than the holding rate (#1824)', () => {
	const purchaseFeePeriod = 7n * DAY
	const fixture = useSecurityPoolFixture({ purchaseFeePeriod, minimumPurchaseFeeAttoEth: 0n })
	const streams = useStreams(fixture)

	test('capital that commits just before a large purchase and leaves an hour later earns only its hour of holding-rate income', async () => {
		await fixture.prepare(1_000n * unit, 200n * unit)
		const newcomer = fixture.other()
		await fixture.deposit(1_000n * unit, newcomer)
		await fixture.authorize(200n * unit, newcomer)
		const cash = 300n * unit
		const fee = await fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), fixture.securityPool)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, cash] })
		// The purchase fee is the purchase-fee period of holding fee on the minted principal.
		expect(fee).toBe((cash * securityPoolEconomics.annualFeeBps * purchaseFeePeriod + yearBps - 1n) / yearBps)
		await fixture.mint(cash, fixture.base.questionId, { sender: fixture.owner() })
		const purchaseStreams = await streams()
		const start = await fixture.base.mockWindow.getTime()
		// It vests at exactly the holding rate on that principal.
		const hourOfFee = await fixture.owner().readContract({ ...purchaseStreams, functionName: 'preview', args: [Number(start + HOUR)] })
		expect(hourOfFee).toBeLessThanOrEqual((fee * HOUR) / purchaseFeePeriod + 1n)
		await fixture.base.mockWindow.setTime(start + HOUR)
		await writeContractAndWait(newcomer, () => newcomer.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
		const earned = (await loadSecurityPoolCapitalSnapshot({ client: newcomer, owner: newcomer.account.address, securityPool: fixture.securityPool })).accruedFeesAttoEth
		// Half of the healthy commitment for a little over an hour: half of an hour of the purchase fee
		// and of the holding fee, both at the annual rate on 300 ETH of principal.
		const hourAtHoldingRate = (cash * securityPoolEconomics.annualFeeBps * (HOUR + 60n)) / yearBps
		expect(earned).toBeGreaterThan(0n)
		expect(earned).toBeLessThanOrEqual(hourAtHoldingRate + 2n)
		// Before #1824 a one-day lump paid the whole purchase fee in a day, about 7x the holding rate here.
		expect(earned * 4n).toBeLessThan(fee)
	})
})

describe('Statoblast: a rounded-up purchase fee leads the holding accrual by less than one raw unit (#1899)', () => {
	// A 100% annual fee over a one-day period makes 93,840 raw units of principal pay 257.09... rounded up to 258.
	const annualFeeBps = 10_000n
	const fixture = useSecurityPoolFixture({ annualFeeBps, purchaseFeePeriod: DAY, minimumPurchaseFeeAttoEth: 1n })
	const streams = useStreams(fixture)

	test('purchase-fee vesting stays within one raw unit of the exact holding accrual at every observed second', async () => {
		await fixture.prepare()
		const cash = 93_840n
		const fee = await fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), fixture.securityPool)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, cash] })
		expect(fee).toBe(258n)
		await fixture.mint(cash, fixture.base.questionId, { sender: fixture.owner() })
		expect((await useQuestionState(fixture)()).feePrincipalAttoEth).toBe(cash)
		const purchaseStreams = await streams()
		const start = await fixture.base.mockWindow.getTime()
		const released = async (elapsed: bigint) => fixture.owner().readContract({ ...purchaseStreams, functionName: 'preview', args: [Number(start + elapsed)] })
		// Exact holding accrual on the principal, as a numerator over yearBps.
		const holdingNumerator = (elapsed: bigint) => cash * annualFeeBps * elapsed
		// After 28 twelve-second slots the rounded-up fee has released a whole unit before the holding rate has.
		expect(await released(336n)).toBe(1n)
		expect(holdingNumerator(336n) / yearBps).toBe(0n)
		for (const elapsed of [1n, 335n, 336n, 337n, HOUR, DAY / 2n, DAY - 1n, DAY]) {
			const purchase = await released(elapsed)
			expect(purchase * yearBps).toBeLessThan(holdingNumerator(elapsed) + yearBps)
		}
		expect(await released(DAY)).toBe(fee)
	})
})

describe('Statoblast: the holding stream reserves the resolution fee', () => {
	// Ten days of a 10% annual fee sit above the backing floor.
	const minimumOutcomeRate = unit - (unit * 1_000n * 10n) / (10_000n * 365n)
	const fixture = useSecurityPoolFixture({ minimumOutcomeRate, minimumPurchaseFeeAttoEth: 0n })
	const questionState = useQuestionState(fixture)
	const streams = useStreams(fixture)

	test('the holding fee stops early enough that reporting still charges the whole resolution fee', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		const minted = await fixture.base.mockWindow.getTime()
		const question = await questionState()
		// Ten days of budget, less seven days reserved, leaves at most three days of holding fee.
		expect(BigInt(question.feeEnd)).toBeGreaterThan(minted + DAY)
		expect(BigInt(question.feeEnd)).toBeLessThanOrEqual(minted + 3n * DAY)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await fixture.refreshPrice()
		const before = await questionState()
		const pool = fixture.poolFor(fixture.base.questionId).questionLedger
		await approveToken(fixture.owner(), getRepTokenAddress(fixture.base.genesisUniverse), pool)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [1, 100n * unit] }))
		const charged = await fixture.owner().readContract({ ...(await streams()), functionName: 'outstandingEth', args: [RESOLUTION_FEES] })
		const expected = (before.feePrincipalAttoEth * securityPoolEconomics.annualFeeBps * securityPoolEconomics.resolutionFeePeriod) / yearBps
		expect(charged).toBeGreaterThanOrEqual(expected - 2n)
		expect(charged).toBeLessThanOrEqual(expected + 2n)
		// The charge never takes cash below the backing floor.
		expect(await fixture.owner().readContract({ abi: poolArtifact.abi, address: pool, functionName: 'attoSharesToAttoEth', args: [unit] })).toBeGreaterThanOrEqual(minimumOutcomeRate - 1n)
	})
})
