import { describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { buildSecurityPoolPricePreparationRequest, buildSecurityPoolPriceRequest, loadSecurityPoolPriceSnapshot, quoteSecurityPoolPriceFunding } from '@zoltar/statoblast-shared/statoblast/securityPool'
import {
	statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact,
	statoblast_SharedPoolReportEscrow_SharedPoolReportEscrow as escrowArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { openOracleSettle, wrapWeth } from '../../testSupport/simulator/utils/contracts/statoblast'
import { addRepToMigrationBalance, forkUniverse, getRepTokenAddress, getUniverseData, getZoltarAddress, getZoltarForkThreshold, splitMigrationRep } from '../../testSupport/simulator/utils/contracts/zoltar'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

describe('Statoblast: child security pool price preparation', () => {
	const fixture = useSecurityPoolFixture()
	const prepare = async (question = fixture.base.questionId, useSdk = false) => {
		const owner = fixture.owner()
		await fixture.prepare()
		await fixture.mint(10n * unit, question)
		const source = fixture.base.genesisUniverse
		const forks = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'forkController' })
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await approveToken(owner, getRepTokenAddress(source), getZoltarAddress())
		await forkUniverse(owner, source, fixture.base.questionId)
		const forkTime = (await getUniverseData(owner, source)).forkTime
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkArtifact.abi, address: forks, functionName: 'choose', args: [source, 1n] }))
		const child = getChildUniverseId(source, 1)
		if (useSdk) {
			const missing = await loadSecurityPoolPriceSnapshot({ client: owner, securityPool: fixture.securityPool, owner: owner.account.address, universeId: child })
			expect(missing.observation).toBeUndefined()
			expect(missing.sourcePool).toBe(fixture.poolFor(fixture.base.questionId).questionLedger)
			await writeContractAndWait(owner, () => owner.sendTransaction(buildSecurityPoolPricePreparationRequest(missing)))
		} else {
			await writeContractAndWait(owner, () => owner.writeContract({ abi: factoryArtifact.abi, address: getInfraContractAddresses().securityPoolFactory, functionName: 'prepareSecurityPoolPriceFeed', args: [fixture.poolFor(fixture.base.questionId).questionLedger, child] }))
		}
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [child] })
		const capital = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'capitalLedger', args: [child] })
		await addRepToMigrationBalance(owner, source, 100n * unit)
		await splitMigrationRep(owner, source, 100n * unit, [1])
		const token = getRepTokenAddress(child)
		const weth = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'weth' })
		await wrapWeth(owner, 100n * unit)
		await approveToken(owner, weth, feed)
		await approveToken(owner, token, feed)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		const request = async (price = unit) => {
			await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [price, 10n * unit, bounty], value: bounty }))
			return owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		}
		const start = async () => {
			await fixture.base.mockWindow.setTime(forkTime + 56n * DAY)
			await writeContractAndWait(owner, () => owner.writeContract({ abi: forkArtifact.abi, address: forks, functionName: 'startBranch', args: [source, 1n] }))
		}
		const balance = (address: Address) => owner.readContract({ abi: tokenArtifact.abi, address, functionName: 'balanceOf', args: [owner.account.address] })
		return { owner, source, child, forks, feed, capital, token, weth, bounty, request, start, balance, deadline: forkTime + 63n * DAY }
	}

	test('the SDK authenticates a production child feed before and after preparation and settlement', async () => {
		const context = await prepare(fixture.base.questionId, true)
		const load = () => loadSecurityPoolPriceSnapshot({ client: context.owner, securityPool: fixture.securityPool, owner: context.owner.account.address, universeId: context.child })
		const closed = await load()
		expect(closed).toMatchObject({ feed: context.feed, repToken: context.token, reportingOpen: false })
		expect(closed.observation?.minimumWethAttoEth).toBeUndefined()
		await context.start()
		const open = await load()
		expect(open.reportingOpen).toBe(true)
		expect(open.observation?.weth).toBe(context.weth)
		const funding = quoteSecurityPoolPriceFunding(open, unit, 10n * unit)
		expect(funding).toMatchObject({ weth: 10n * unit, rep: 10n * unit, wrap: 0n })
		expect(open.observation).toMatchObject({ bounty: context.bounty, nextBlockBounty: funding.bounty })
		expect(funding.bounty).toBeGreaterThan(context.bounty)
		await writeContractAndWait(context.owner, () => context.owner.sendTransaction(buildSecurityPoolPriceRequest(open, unit, 10n * unit)))
		const pending = await load()
		const reportId = pending.observation?.pendingReportId
		if (reportId === undefined || reportId === 0n) throw new Error('SDK report ID missing')
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(context.owner, reportId)
		expect((await load()).observation?.lastPrice).toBe(unit)
		await fixture.base.mockWindow.setTime(context.deadline)
		const expired = await load()
		expect(expired.reportingOpen).toBe(false)
		expect(expired.observation?.minimumWethAttoEth).toBeUndefined()
		expect(expired.observation?.lastPrice).toBe(unit)
	})

	test('a sponsor can price a started child without materializing any child question or enabling fees', async () => {
		const context = await prepare()
		await context.start()
		const wethBefore = await context.balance(context.weth)
		const repBefore = await context.balance(context.token)
		const report = await context.request()
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(context.owner, report)
		expect(await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'reportOutcome', args: [report] })).toBe(1n)
		expect(await context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'acceptedPrice' })).toBe(unit)
		expect(await context.owner.readContract({ abi: servicesArtifact.abi, address: await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'services' }), functionName: 'feesEnabled', args: [context.child] })).toBe(false)
		expect((await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'clocks', args: [context.child] }))[3]).toBe(false)
		await expect(context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'getQuestionLedger', args: [fixture.base.questionId, context.child] })).rejects.toThrow('Question pool unavailable')
		const [escrow] = await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'reportCandidates', args: [report] })
		await writeContractAndWait(context.owner, () => context.owner.writeContract({ abi: escrowArtifact.abi, address: escrow, functionName: 'withdrawFunding' }))
		expect(await context.balance(context.weth)).toBe(wethBefore)
		expect(await context.balance(context.token)).toBe(repBefore)
	})

	test('closing the fixed preparation window freezes its accepted quote and refunds a late candidate', async () => {
		const context = await prepare()
		await context.start()
		await fixture.base.mockWindow.setTime(context.deadline - 1_000n)
		const report = await context.request()
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(context.owner, report)
		const expiry = await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'priceValidUntil' })
		expect(expiry).toBeGreaterThan(context.deadline)
		const wethBefore = await context.balance(context.weth)
		const repBefore = await context.balance(context.token)
		const late = await context.request(2n * unit)
		await fixture.base.mockWindow.setTime(context.deadline)
		await openOracleSettle(context.owner, late)
		const [escrow] = await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'reportCandidates', args: [late] })
		await writeContractAndWait(context.owner, () => context.owner.writeContract({ abi: escrowArtifact.abi, address: escrow, functionName: 'withdrawFunding' }))
		expect(await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'reportOutcome', args: [late] })).toBe(2n)
		expect(await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'lastPrice' })).toBe(unit)
		expect(await context.balance(context.weth)).toBe(wethBefore)
		expect(await context.balance(context.token)).toBe(repBefore)
		await expect(context.request()).rejects.toThrow('Security pool reporting window closed')
		await fixture.base.mockWindow.setTime(expiry + 1n)
		expect(await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'isPriceValid' })).toBe(false)
		expect(await context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'acceptedPrice' })).toBe(unit)
		expect(await context.owner.readContract({ abi: feedArtifact.abi, address: context.feed, functionName: 'priceValidUntil' })).toBe(expiry)
		await writeContractAndWait(context.owner, () => context.owner.writeContract({ abi: forkArtifact.abi, address: context.forks, functionName: 'finalizeBranch', args: [context.child] }))
		expect(await context.owner.readContract({ abi: servicesArtifact.abi, address: await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'services' }), functionName: 'feesEnabled', args: [context.child] })).toBe(false)
	})

	test('a still-fresh preparation quote enables holding fees when the branch actually activates', async () => {
		const context = await prepare(fixture.secondQuestionId)
		await context.start()
		const settlement = await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
		const book = await context.owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'ledger' })
		expect(await context.owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'bookIds', args: [context.child] })).toBe(0n)
		const before = (await context.owner.readContract({ abi: forkArtifact.abi, address: context.forks, functionName: 'branches', args: [context.child] })).parentCash
		await fixture.base.mockWindow.setTime(context.deadline - 1_000n)
		const report = await context.request()
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(context.owner, report)
		await fixture.base.mockWindow.setTime(context.deadline + 100n)
		await writeContractAndWait(context.owner, () => context.owner.writeContract({ abi: forkArtifact.abi, address: context.forks, functionName: 'finalizeBranch', args: [context.child] }))
		const bookId = await context.owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'bookIds', args: [context.child] })
		expect(bookId).not.toBe(0n)
		const cash = async () => (await context.owner.readContract({ abi: bookArtifact.abi, address: book, functionName: 'totals', args: [bookId] }))[0]
		expect(await context.owner.readContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'isPriceValid' })).toBe(true)
		expect(await context.owner.readContract({ abi: servicesArtifact.abi, address: await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'services' }), functionName: 'feesEnabled', args: [context.child] })).toBe(true)
		expect(await cash()).toBe(before)
		await fixture.base.mockWindow.advanceTime(100n)
		await writeContractAndWait(context.owner, () => context.owner.writeContract({ abi: capitalArtifact.abi, address: context.capital, functionName: 'checkpoint' }))
		expect(await cash()).toBeLessThan(before)
	})

	test('direct requests cannot bypass branch start or a native fork', async () => {
		const context = await prepare()
		await expect(context.request()).rejects.toThrow('Security pool reporting window closed')
		const sourceFeed = await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [context.source] })
		await expect(context.owner.simulateContract({ abi: feedArtifact.abi, address: sourceFeed, functionName: 'requestSecurityPoolPrice', args: [unit, 10n * unit, context.bounty], value: context.bounty })).rejects.toThrow('Security pool reporting window closed')
	})

	test('a child that natively forked before activation still closes with fees disabled', async () => {
		const context = await prepare()
		await context.start()
		const report = await context.request()
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(context.owner, report)
		const threshold = await getZoltarForkThreshold(context.owner, context.child)
		await addRepToMigrationBalance(context.owner, context.source, threshold)
		await splitMigrationRep(context.owner, context.source, threshold, [1])
		// Zoltar lets the child fork while its branch is still in preparation.
		await forkUniverse(context.owner, context.child, fixture.base.questionId)
		const activation = await context.owner.readContract({ abi: forkArtifact.abi, address: context.forks, functionName: 'getForkRecapitalizationDeadline', args: [context.source] })
		expect(activation).toBeGreaterThan(0n)
		if ((await fixture.base.mockWindow.getTime()) < activation) await fixture.base.mockWindow.setTime(activation)
		await writeContractAndWait(context.owner, () => context.owner.writeContract({ abi: forkArtifact.abi, address: context.forks, functionName: 'finalizeBranch', args: [context.child] }))
		expect((await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'clocks', args: [context.child] }))[3]).toBe(true)
		expect(await context.owner.readContract({ abi: servicesArtifact.abi, address: await context.owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'services' }), functionName: 'feesEnabled', args: [context.child] })).toBe(false)
		await expect(context.request()).rejects.toThrow('Security pool reporting window closed')
	})

	test('a direct report cannot spend above its signed funding budget when the required funding grows', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		const weth = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'weth' })
		const rep = getRepTokenAddress(fixture.base.genesisUniverse)
		await wrapWeth(owner, 10n * unit)
		await approveToken(owner, weth, feed)
		await approveToken(owner, rep, feed)
		const budget = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEth' })
		// Actual commitment growth raises the required funding after the sponsor quotes.
		await fixture.authorize(300n * unit)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEth' })).toBeGreaterThan(budget)
		const balance = (token: Address) => owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [owner.account.address] })
		const wethBefore = await balance(weth)
		const repBefore = await balance(rep)
		const pendingBefore = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		await expect(writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [unit, budget, bounty], value: bounty }))).rejects.toThrow('Report funding below minimum')
		expect(await balance(weth)).toBe(wethBefore)
		expect(await balance(rep)).toBe(repBefore)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })).toBe(pendingBefore)
	})

	test('the direct sponsor path also renews an active origin feed with isolated funding', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		const weth = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'weth' })
		// At two REP per ETH, the renewal's pledged-REP budget exceeds its collateral floor.
		const budget = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [2n * unit] })
		const floor = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumReportCollateral' })
		expect(budget).toBe(5n * unit)
		expect(budget).toBeGreaterThan(floor + 2n * unit)
		await wrapWeth(owner, budget)
		await approveToken(owner, weth, feed)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), feed)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [2n * unit, budget, bounty], value: bounty }))
		const report = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		const [escrow, sponsor] = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'reportCandidates', args: [report] })
		expect(sponsor).toBe(owner.account.address)
		expect(escrow).not.toBe(feed)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportSponsor' })).toBe(sponsor)
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, report)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'reportOutcome', args: [report] })).toBe(1n)
		expect(await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'acceptedPrice' })).toBe(2n * unit)
	})
})
