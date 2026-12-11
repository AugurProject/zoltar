import { describe, expect, test } from 'bun:test'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_tokens_ShareToken_ShareToken as sharesArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_escalation_EscalationGame_EscalationGame as gameArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as servicesArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
	test_statoblast_SecurityPoolPurchaseReceiver_SecurityPoolPurchaseReceiver as receiverArtifact,
} from '../../types/contractArtifact'
import { securityPoolEconomics, unit, useSecurityPoolFixture } from './securityPoolFixture'
import { collateralBalance, burnedCollateralBalance, receiptBurns } from './burnEvidence'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { approveToken, getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { redeemCompleteSet } from '../../testSupport/simulator/utils/contracts/questionLedger'
import { balanceOfShares } from '../../testSupport/simulator/utils/contracts/statoblast'
import { decodeEventLog, zeroAddress, encodeDeployData } from '@zoltar/core-shared/evm/ethereum'
import { deployContract } from '../../testSupport/deployContract'
import { loadSecurityPoolCapitalSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { settlementOf } from '../../testSupport/securityPoolModules'

describe('Statoblast: reporting and unresolved capital compensation', () => {
	const fixture = useSecurityPoolFixture({})
	const securityPool = () => ({ abi: securityPoolArtifact.abi, address: fixture.securityPool })
	const pool = () => ({ abi: poolArtifact.abi, address: fixture.poolFor(fixture.base.questionId).questionLedger })
	const service = async () => ({ abi: servicesArtifact.abi, address: await fixture.owner().readContract({ ...securityPool(), functionName: 'settlement' }) })
	const streams = async () => ({ abi: streamsArtifact.abi, address: await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'feeStreams' }) })
	// The fee streams vest purchase fees in schedule 0 and resolution fees in schedule 1.
	const schedules = { purchase: 0, resolution: 1 } as const
	const outstanding = async (schedule: keyof typeof schedules) => fixture.owner().readContract({ ...(await streams()), functionName: 'outstandingEth', args: [schedules[schedule]] })
	const yearBps = 10_000n * 365n * 86_400n
	const questionState = async () => {
		const client = fixture.owner()
		const engine = await client.readContract({ ...securityPool(), functionName: 'settlement' })
		const book = await client.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'ledger' })
		const bookId = await client.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'bookIds', args: [fixture.base.genesisUniverse] })
		return (await client.readContract({ abi: bookArtifact.abi, address: book, functionName: 'question', args: [bookId, fixture.base.questionId] }))[0]
	}
	const report = async (sender: WriteClient, outcome: number, amount = 100n * unit) => {
		await approveToken(sender, getRepTokenAddress(fixture.base.genesisUniverse), pool().address)
		await writeContractAndWait(sender, () => sender.writeContract({ ...pool(), functionName: 'depositWalletRepToEscalationGame', args: [outcome, amount] }))
		return sender.readContract({ ...pool(), functionName: 'escalationGame' })
	}
	const mature = async (game: `0x${string}`) => {
		const deadline = await fixture.owner().readContract({ abi: gameArtifact.abi, address: game, functionName: 'getEscalationGameEndDate' })
		// The inverse attrition curve rounds independently of its forward value.
		await fixture.base.mockWindow.setTime(deadline + 60n)
	}
	test('purchases pay only the purchase fee, with nothing prepaid for reporting', async () => {
		await fixture.prepare()
		const cash = 10n * unit
		const quote = await fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), securityPool().address)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, cash] })
		// A fresh question's principal is the minted cash; the purchase-fee period is one day here.
		expect(quote).toBe((cash * securityPoolEconomics.annualFeeBps * securityPoolEconomics.purchaseFeePeriod + yearBps - 1n) / yearBps)
		await fixture.mint(cash)
		expect(await outstanding('resolution')).toBe(0n)
		const shares = await balanceOfShares(fixture.other(), fixture.poolFor(fixture.base.questionId).shareToken, fixture.base.genesisUniverse, fixture.other().account.address)
		expect((await questionState()).outcomeSupplyAttoShares).toBe(shares[0])
	})
	test('purchase quotes round the period fee up at dust boundaries and apply the minimum after rounding', async () => {
		await fixture.prepare()
		for (const minimum of [0n, 3n]) {
			// A 100% annual fee for 1 day charges principal / 365, rounded up.
			const created = await fixture.deploySecurityPool(undefined, { ...securityPoolEconomics, annualFeeBps: 10_000n, purchaseFeePeriod: 86_400n, minimumPurchaseFeeAttoEth: minimum }, { securityMultiplierBps: 10_500n })
			for (const [cash, expected] of [
				[1n, 1n],
				[365n, 1n],
				[366n, 2n],
				[730n, 2n],
				[731n, 3n],
				[1_096n, 4n],
			]) {
				if (cash === undefined || expected === undefined) throw new Error('Missing rounding case')
				const quote = await fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), created)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, cash] })
				expect(quote).toBe(expected > minimum ? expected : minimum)
			}
			// These read-only quotes leave the settlement book empty, so basis equals cash.
			const quoteCash = async (cash: bigint) => fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), created)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, cash] })
			for (const [a, b] of [
				[1n, 1n],
				[365n, 1n],
				[5_000_000n, 5_000_000n],
			] as const) {
				expect((await quoteCash(a)) + (await quoteCash(b))).toBeGreaterThanOrEqual(await quoteCash(a + b))
			}
		}
	})
	test('an unreported question keeps paying for occupied underwriting after its calendar end', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		const question = await questionState()
		expect(BigInt(question.feeEnd)).toBeGreaterThan(fixture.base.questionData.endTime)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		expect((await questionState()).feeRateAttoEthPerSecond).toBeGreaterThan(0n)
		await report(fixture.other(), 1)
		expect((await questionState()).feeRateAttoEthPerSecond).toBe(0n)
	})
	test('purchases above healthy capacity fail atomically', async () => {
		await fixture.prepare()
		const capacity = await fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), securityPool().address)), functionName: 'availableMintCapacity', args: [fixture.base.genesisUniverse] })
		await expect(fixture.mint(capacity + 1n)).rejects.toThrow('Purchase exceeds healthy capacity')
		expect((await questionState()).outcomeSupplyAttoShares).toBe(0n)
		expect(await outstanding('purchase')).toBe(0n)
	})
	test('every purchase pays its whole fee to underwriters', async () => {
		await fixture.prepare()
		const amount = 10n * unit
		const quote = async () => fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), securityPool().address)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, amount] })
		const paidFor = async (expected: bigint, drift = 0n) => {
			const buyer = fixture.other()
			const before = await collateralBalance(buyer, fixture.securityPool, buyer.account.address)
			const burnedBefore = await burnedCollateralBalance(buyer, fixture.securityPool)
			const outstandingBefore = await outstanding('purchase')
			const hash = await fixture.mint(amount)
			const receipt = await buyer.getTransactionReceipt({ hash })
			expect(receipt.status).toBe('success')
			const paid = before - (await collateralBalance(buyer, fixture.securityPool, buyer.account.address))
			expect(paid).toBeGreaterThanOrEqual(amount + expected)
			expect(paid).toBeLessThanOrEqual(amount + expected + drift)
			// The entire fee vests to underwriters; no part funds a service budget or is burned.
			// Earlier streams may vest a few seconds during the purchase checkpoint.
			const funded = (await outstanding('purchase')) - outstandingBefore
			expect(funded).toBeLessThanOrEqual(paid - amount)
			expect(funded).toBeGreaterThan(paid - amount - outstandingBefore / 1_000n - 1n)
			expect(await burnedCollateralBalance(buyer, fixture.securityPool)).toBe(burnedBefore)
		}
		const first = await quote()
		expect(first).toBeGreaterThan(0n)
		await paidFor(first)
		// Holding fees change the principal basis between the quote and mined purchase.
		await paidFor(await quote(), unit / 100_000_000n)
	})
	test('recipient callbacks observe complete purchase accounting and fee funding', async () => {
		await fixture.prepare()
		const receiver = await deployContract(fixture.owner(), encodeDeployData({ abi: receiverArtifact.abi, bytecode: `0x${receiverArtifact.evm.bytecode.object}`, args: [(await streams()).address] }))
		await fixture.mint(10n * unit, fixture.base.questionId, { recipient: receiver })
		const observed = await fixture.owner().readContract({ abi: receiverArtifact.abi, address: receiver, functionName: 'observedFeeBudget' })
		expect(observed).toBeGreaterThan(0n)
		expect(observed).toBe(await outstanding('purchase'))
		expect(await fixture.owner().readContract({ abi: receiverArtifact.abi, address: receiver, functionName: 'observedCompleteAccounting' })).toBe(true)
	})
	test('recipient rejection rolls back purchase books, local accounting, fees and buyer funds', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const receiver = await deployContract(owner, encodeDeployData({ abi: receiverArtifact.abi, bytecode: `0x${receiverArtifact.evm.bytecode.object}`, args: [(await streams()).address] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: receiverArtifact.abi, address: receiver, functionName: 'setRejectPurchase', args: [true] }))
		const state = async () => ({
			snapshot: await owner.readContract({ ...(await service()), functionName: 'snapshotQuestion', args: [pool().address] }),
			localSupply: await owner.readContract({ ...pool(), functionName: 'shareTokenSupplyAttoShares' }),
			localCash: await owner.readContract({ ...pool(), functionName: 'settlementCollateralAttoEth' }),
			localTime: await owner.readContract({ ...pool(), functionName: 'lastSettlementSecurityPoolTime' }),
			demand: await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'demandAttoEth' }),
			fees: await outstanding('purchase'),
			buyer: await collateralBalance(owner, fixture.securityPool, fixture.other().account.address),
			custody: await collateralBalance(owner, fixture.securityPool, (await service()).address),
			capital: await collateralBalance(owner, fixture.securityPool, fixture.capitalLedger),
		})
		const before = await state()
		await expect(fixture.mint(10n * unit, fixture.base.questionId, { recipient: receiver })).rejects.toThrow('ERC1155: receiver rejected tokens during batch-transfer acceptance check')
		expect(await state()).toEqual(before)
		expect(await owner.readContract({ abi: receiverArtifact.abi, address: receiver, functionName: 'observedCompleteAccounting' })).toBe(false)
		await fixture.mint(unit)
	})
	test('ended-question rejection stays within an early-validation gas budget', async () => {
		await fixture.prepare()
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await fixture.refreshPrice()
		const buyer = fixture.other()
		const collateral = await buyer.readContract({ ...securityPool(), functionName: 'collateralToken' })
		await approveToken(buyer, collateral, (await service()).address)
		await expect(buyer.writeContract({ ...securityPool(), functionName: 'createCompleteSet', args: [fixture.base.genesisUniverse, fixture.base.questionId, unit, buyer.account.address, 0n, unit], gas: 500_000n })).rejects.toThrow('Question ended')
	})
	test('#1536 mints directly to the recipient without temporary Services custody', async () => {
		await fixture.prepare()
		const hash = await fixture.mint(10n * unit)
		const token = await fixture.owner().readContract({ ...pool(), functionName: 'shareToken' })
		const transfers = []
		for (const log of (await fixture.owner().getTransactionReceipt({ hash })).logs) {
			if (log.address.toLowerCase() !== token.toLowerCase()) continue
			const decoded = decodeEventLog({ abi: sharesArtifact.abi, topics: log.topics, data: log.data })
			if (decoded.eventName === 'TransferBatch') transfers.push(decoded.args)
		}
		expect(transfers).toHaveLength(1)
		expect(transfers[0]?.from).toBe(zeroAddress)
		expect(transfers[0]?.to?.toLowerCase()).toBe(fixture.other().account.address.toLowerCase())
		expect(transfers[0]?.values).toHaveLength(3)
	})

	test('returning all trader complete sets before reporting leaves no reporting charge to cancel', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		const native = fixture.poolFor(fixture.base.questionId)
		const shares = await balanceOfShares(fixture.other(), native.shareToken, fixture.base.genesisUniverse, fixture.other().account.address)
		const hash = await redeemCompleteSet(fixture.other(), native.questionLedger, shares[0])
		expect((await receiptBurns(fixture.owner(), hash)).unassignedEth).toBe(0n)
		expect(await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'pendingBurnCash' })).toBe(0n)
		expect(await outstanding('resolution')).toBe(0n)
		expect((await questionState()).outcomeSupplyAttoShares).toBe(0n)
	})

	test('reporting charges one fixed resolution fee that vests over the resolution-fee period, whatever the resolution time', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await fixture.refreshPrice()
		const before = await questionState()
		const reportBlock = (await fixture.owner().getBlockNumber()) + 1n
		const game = await report(fixture.owner(), 1)
		const after = await questionState()
		const services = await service()
		const charges = (await fixture.owner().getLogs({ address: services.address, fromBlock: reportBlock })).map(log => decodeEventLog({ abi: servicesArtifact.abi, topics: log.topics, data: log.data })).filter(event => event.eventName === 'ResolutionFeeCharged')
		expect(after.feeRateAttoEthPerSecond).toBe(0n)
		expect(after.resolutionFeeCharged).toBe(true)
		const charged = await outstanding('resolution')
		// The resolution-fee period of holding fee on the question's principal, within rounding.
		const expected = (before.feePrincipalAttoEth * securityPoolEconomics.annualFeeBps * securityPoolEconomics.resolutionFeePeriod) / yearBps
		expect(charged).toBeGreaterThanOrEqual(expected - 2n)
		expect(charged).toBeLessThanOrEqual(expected + 2n)
		expect(charges.map(log => log.args)).toEqual([{ universeId: fixture.base.genesisUniverse, questionId: fixture.base.questionId, amountAttoEth: charged }])
		expect(BigInt(await fixture.owner().readContract({ ...(await streams()), functionName: 'rewardDuration', args: [schedules.resolution] }))).toBe(securityPoolEconomics.resolutionFeePeriod)
		// Later finality changes neither recharge the question nor restart its stream.
		await report(fixture.other(), 2, 200n * unit)
		expect((await questionState()).resolutionFeeCharged).toBe(true)
		expect(await outstanding('resolution')).toBeLessThanOrEqual(charged)
		// Undisputed finality comes before the stream ends; the fee keeps vesting and nothing is burned.
		await mature(game)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
		expect(await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'pendingBurnCash' })).toBe(0n)
		await fixture.base.mockWindow.advanceTime(securityPoolEconomics.resolutionFeePeriod)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
		expect(await outstanding('resolution')).toBe(0n)
	})

	test('a minimum-size newcomer earns only its time share of a vesting resolution fee', async () => {
		await fixture.prepare()
		await fixture.mint(100n * unit)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		const game = await report(fixture.owner(), 1)
		await mature(game)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'setCommitment', args: [0n] }))
		await fixture.refreshPrice()
		await fixture.deposit(10n * unit, fixture.other())
		await fixture.authorize(unit, fixture.other())
		const resolutionFee = await outstanding('resolution')
		await fixture.base.mockWindow.advanceTime(60n)
		await writeContractAndWait(fixture.other(), () => fixture.other().writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
		const newcomer = await loadSecurityPoolCapitalSnapshot({ client: fixture.other(), owner: fixture.other().account.address, securityPool: fixture.securityPool })
		// The fee releases at the holding rate, so a minute of sole commitment earns about a minute of it.
		expect(newcomer.accruedFeesAttoEth).toBeLessThanOrEqual((resolutionFee * 62n) / securityPoolEconomics.resolutionFeePeriod + 1n)
	})

	test('#1334 stale-price reporting preserves REP claims without paying the reporter a collateral subsidy', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		expect(await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'isPriceValid' })).toBe(false)
		const game = await report(fixture.other(), 1)
		await mature(game)
		const reporter = fixture.other()
		const rep = getRepTokenAddress(fixture.base.genesisUniverse)
		const before = await getERC20Balance(reporter, rep, reporter.account.address)
		const ethBefore = await collateralBalance(reporter, fixture.securityPool, reporter.account.address)
		const hash = await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ ...pool(), functionName: 'withdrawFromEscalationGame', args: [1, [0n]] }))
		expect(await getERC20Balance(reporter, rep, reporter.account.address)).toBeGreaterThan(before)
		expect(await collateralBalance(reporter, fixture.securityPool, reporter.account.address)).toBe(ethBefore)
		expect((await fixture.owner().getTransactionReceipt({ hash })).status).toBe('success')
	})

	test('a sub-bond threshold fill cannot restore an ordinary winner after a leader change', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await fixture.refreshPrice()
		const game = await report(fixture.other(), 1)
		const threshold = await fixture.owner().readContract({ abi: gameArtifact.abi, address: game, functionName: 'nonDecisionThresholdAttoRep' })
		const bond = await fixture.owner().readContract({ abi: gameArtifact.abi, address: game, functionName: 'startBondAttoRep' })
		await report(fixture.owner(), 1, threshold - 100n * unit - 1n)
		await report(fixture.owner(), 2, threshold - bond / 2n)
		await report(fixture.owner(), 2, bond)
		await report(fixture.other(), 1, bond)
		expect(await fixture.owner().readContract({ abi: gameArtifact.abi, address: game, functionName: 'hasReachedNonDecision' })).toBe(true)
	})
})

describe('Security pool zero-fee purchase delivery', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n, minimumPurchaseFeeAttoEth: 0n })
	test('zero-fee purchases complete all accounting before recipient callbacks', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const settlement = await settlementOf(owner, fixture.securityPool)
		expect(await owner.readContract({ ...settlement, functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, 10n * unit] })).toBe(0n)
		const streams = await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'feeStreams' })
		const address = await deployContract(owner, encodeDeployData({ abi: receiverArtifact.abi, bytecode: `0x${receiverArtifact.evm.bytecode.object}`, args: [streams] }))
		await fixture.mint(10n * unit, fixture.base.questionId, { recipient: address })
		expect(await owner.readContract({ abi: receiverArtifact.abi, address, functionName: 'observedFeeBudget' })).toBe(0n)
		expect(await owner.readContract({ abi: receiverArtifact.abi, address, functionName: 'observedCompleteAccounting' })).toBe(true)
	})
})
