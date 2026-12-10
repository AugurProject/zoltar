import { describe, expect, test } from 'bun:test'
import { decodeEventLog, encodeDeployData, encodeFunctionData, maxUint256, parseAbi, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import {
	test_statoblast_CollateralTestToken_CollateralTestToken as tokenArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	trading_TwoWayConstantProductFactory_TwoWayConstantProductFactory as factoryArtifact,
	trading_TwoWayConstantProductRouter_TwoWayConstantProductRouter as routerArtifact,
	trading_TwoWayConstantProductPair_TwoWayConstantProductPair as pairArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
	statoblast_openOracle_OpenOracle_OpenOracle as oracleArtifact,
} from '../../types/contractArtifact'
import { deployContract } from '../../testSupport/deployContract'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { ensureChild, forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { openOracleSettle, openOracleSettleWithGasPrice } from '../../testSupport/simulator/utils/contracts/statoblast'
import { securityPoolEconomics, unit, useSecurityPoolFixture } from './securityPoolFixture'
import { servicesOf } from '../../testSupport/securityPoolModules'

describe('ERC20 security pool collateral', () => {
	const fixture = useSecurityPoolFixture()
	test.each(['callback', 'recovery'] as const)('#1502 blocked sponsor refunds cannot roll back %s acceptance', async mode => {
		const owner = fixture.owner()
		const other = fixture.other()
		const token = await deployContract(owner, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [18] }))
		const securityPool = await fixture.deploySecurityPool(undefined, securityPoolEconomics, { collateralToken: token })
		await fixture.register(fixture.base.questionId, securityPool)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [owner.account.address, 1_000_000n * unit] }))
		const address = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		const feed = { abi: feedArtifact.abi, address }
		const rep = getRepTokenAddress(fixture.base.genesisUniverse)
		await approveToken(owner, token, address)
		await approveToken(owner, rep, address)
		const batchAbi = parseAbi(['function requestSecurityPoolPriceWithOperations(uint256 price,uint256 weth,uint256 bounty,(uint32 gasLimit,uint256 minimumPrice,uint256 maximumPrice,uint48 deadline,(uint32 gasLimit,bytes data)[] operations) batch) payable returns(uint256)'])
		const bounty = 3n * (await owner.readContract({ ...feed, functionName: 'getRequestPriceCostAttoEth' }))
		const timestamp = (await owner.getBlock()).timestamp
		const minimum = await owner.readContract({ ...feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [unit] })
		await writeContractAndWait(owner, () =>
			owner.writeContract({
				abi: batchAbi,
				address,
				functionName: 'requestSecurityPoolPriceWithOperations',
				args: [unit, minimum + 100n * unit, bounty, { gasLimit: 600_000n, minimumPrice: unit, maximumPrice: unit, deadline: timestamp + 2_000n, operations: [{ gasLimit: 500_000n, data: encodeFunctionData({ abi: capitalArtifact.abi, functionName: 'setHealthTarget', args: [15_000n] }) }] }],
				value: bounty,
			}),
		)
		const report = await owner.readContract({ ...feed, functionName: 'pendingReportId' })
		const [sponsor, ceiling] = await owner.readContract({ ...feed, functionName: 'reportCandidates', args: [report] })
		expect(sponsor).toBe(owner.account.address)
		const openOracle = { abi: oracleArtifact.abi, address: getInfraContractAddresses().openOracle }
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setBlocked', args: [owner.account.address, true] }))
		await fixture.base.mockWindow.advanceTime(481n)
		if (mode === 'recovery') await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: [`0x${(ceiling + 1n).toString(16)}`] })
		await openOracleSettleWithGasPrice(other, report, mode === 'recovery' ? ceiling + 1n : ceiling)
		if (mode === 'recovery') {
			expect(await owner.readContract({ ...feed, functionName: 'reportOutcome', args: [report] })).toBe(0n)
			await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: ['0x0'] })
			await writeContractAndWait(other, () => other.writeContract({ ...feed, functionName: 'recoverReport', args: [report], gasPrice: ceiling }))
		}
		expect(await owner.readContract({ ...feed, functionName: 'reportOutcome', args: [report] })).toBe(1n)
		expect(await owner.readContract({ ...feed, functionName: 'lastPrice' })).toBe(unit)
		const capital = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'capitalLedger', args: [fixture.base.genesisUniverse] })
		expect((await owner.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'ownerAccount', args: [owner.account.address] })).targetHealthFactorBps).toBe(15_000n)
		const credit = (asset: typeof token) => owner.readContract({ ...openOracle, functionName: 'tokenHolder', args: [owner.account.address, asset] })
		const withdraw = (sender: typeof owner, asset: typeof token, recipient: typeof token) => writeContractAndWait(sender, () => sender.writeContract({ ...openOracle, functionName: 'withdrawTo', args: [asset, maxUint256, recipient] }))
		const balance = (asset: typeof token, holder: typeof token) => owner.readContract({ abi: tokenArtifact.abi, address: asset, functionName: 'balanceOf', args: [holder] })
		const reportedCollateral = minimum + 100n * unit
		expect(await credit(token)).toBe(reportedCollateral + 1n)
		// Only the sponsor can move its OpenOracle credit; another account withdraws nothing.
		const otherBefore = await balance(token, other.account.address)
		await withdraw(other, token, other.account.address)
		expect(await balance(token, other.account.address)).toBe(otherBefore)
		expect(await credit(token)).toBe(reportedCollateral + 1n)
		await expect(withdraw(owner, token, zeroAddress)).rejects.toThrow()
		// A blocked sponsor's failed withdrawal keeps its credit and does not block the other token.
		await expect(withdraw(owner, token, owner.account.address)).rejects.toThrow()
		expect(await credit(token)).toBe(reportedCollateral + 1n)
		const repBefore = await balance(rep, owner.account.address)
		await withdraw(owner, rep, owner.account.address)
		expect(await balance(rep, owner.account.address)).toBeGreaterThan(repBefore)
		// The sponsor can redirect the blocked token's credit to another recipient.
		await withdraw(owner, token, other.account.address)
		expect(await balance(token, other.account.address)).toBe(otherBefore + reportedCollateral)
		expect(await credit(token)).toBe(1n)
		await withdraw(owner, token, other.account.address)
		expect(await balance(token, other.account.address)).toBe(otherBefore + reportedCollateral)
	})

	test('rejects canonical REP collateral before deploying an unusable security pool', async () => {
		await expect(fixture.deploySecurityPool(undefined, undefined, { collateralToken: getRepTokenAddress(fixture.base.genesisUniverse) })).rejects.toThrow('REP cannot be security pool collateral')
	})
	test('rejects a different existing child REP token as collateral', async () => {
		const owner = fixture.owner()
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), getZoltarAddress())
		await forkUniverse(owner, fixture.base.genesisUniverse, fixture.base.questionId)
		await ensureChild(owner, fixture.base.genesisUniverse, 1n)
		await ensureChild(owner, fixture.base.genesisUniverse, 2n)
		const origin = getChildUniverseId(fixture.base.genesisUniverse, 1)
		const collateralUniverse = getChildUniverseId(fixture.base.genesisUniverse, 2)
		await expect(fixture.deploySecurityPool(undefined, undefined, { universeId: origin, collateralToken: getRepTokenAddress(collateralUniverse) })).rejects.toThrow('REP cannot be security pool collateral')
	})

	test.each(['paused', 'burn-blocked'] as const)('#1336/#1337 REP disputes and fee accounting survive %s collateral', async mode => {
		const owner = fixture.owner()
		const other = fixture.other()
		const token = await deployContract(owner, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [18] }))
		const securityPool = await fixture.deploySecurityPool(undefined, securityPoolEconomics, { collateralToken: token })
		await fixture.register(fixture.base.questionId, securityPool)
		for (const recipient of [owner.account.address, other.account.address]) await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [recipient, 1_000_000n * unit] }))
		await fixture.deposit(1_000n * unit, owner, securityPool)
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		await approveToken(owner, token, feed)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), feed)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		const minimum = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [unit] })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [unit, minimum + 100n * unit, bounty], value: bounty }))
		const report = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, report)
		await fixture.authorize(200n * unit, owner, securityPool)
		await fixture.mint(100n * unit, fixture.base.questionId, { namespace: securityPool })
		if (mode === 'burn-blocked') {
			// Distressed backing leaves subsequent prepaid income unassigned, exercising
			// the capital burn queue.
			await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [4n * unit, 100n * unit, bounty], value: bounty }))
			const adverseReport = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
			await fixture.base.mockWindow.advanceTime(481n)
			await openOracleSettle(owner, adverseReport)
		}
		const pool = fixture.poolFor(fixture.base.questionId, undefined, undefined, securityPool).questionLedger
		for (const sender of [owner, other]) await approveToken(sender, getRepTokenAddress(fixture.base.genesisUniverse), pool)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		if (mode === 'paused') await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setPaused', args: [true] }))
		else await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setBlocked', args: ['0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF', true] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [1, 2n * unit] }))
		await fixture.base.mockWindow.advanceTime(86_400n)
		await writeContractAndWait(other, () => other.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [2, 10n * unit] }))
		expect(await owner.readContract({ abi: poolArtifact.abi, address: pool, functionName: 'escalationGame' })).not.toBe('0x0000000000000000000000000000000000000000')
		if (mode === 'burn-blocked') await expect(fixture.deposit(unit, owner, securityPool)).rejects.toThrow('Capital price stale')
		await fixture.deposit(unit, mode === 'burn-blocked' ? other : owner, securityPool)
		const capital = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'capitalLedger', args: [fixture.base.genesisUniverse] })
		await fixture.base.mockWindow.advanceTime(5n * 86_400n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'checkpoint' }))
		// Reporting charged the resolution fee without moving the paused or blocked collateral.
		const streams = await owner.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'feeStreams' })
		const settlement = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'settlement' })
		expect((await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'universes', args: [fixture.base.genesisUniverse] }))[2]).toBeGreaterThan(0n)
		// Schedule 1 vests resolution fees.
		expect(await owner.readContract({ abi: streamsArtifact.abi, address: streams, functionName: 'outstandingEth', args: [1] })).toBeGreaterThan(0n)
		if (mode === 'burn-blocked') expect(await owner.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'pendingBurnCash' })).toBeGreaterThan(0n)
		const claim = () => writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimEarnings', args: [owner.account.address] }))
		if (mode === 'paused') await expect(claim()).rejects.toThrow('SafeERC20Ops token call reverted')
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setPaused', args: [false] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setBlocked', args: ['0xDeaDbeefdEAdbeefdEadbEEFdeadbeEFdEaDbeeF', false] }))
		const before = await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [owner.account.address] })
		await claim()
		await writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'flushBurn' }))
		expect(await owner.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'pendingBurnCash' })).toBe(0n)
		const after = await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [owner.account.address] })
		expect(after).toBeGreaterThan(before)
		await claim()
		// A repeat claim pays only the few seconds of resolution fee that vested in between.
		const again = await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [owner.account.address] })
		expect(again).toBeGreaterThanOrEqual(after)
		expect(again - after).toBeLessThan(unit / 1_000_000n)
	})
	test('#1567 a provider the collateral token blocks still claims its collateral earnings to another recipient', async () => {
		const owner = fixture.owner()
		const other = fixture.other()
		const token = await deployContract(owner, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [18] }))
		const securityPool = await fixture.deploySecurityPool(undefined, securityPoolEconomics, { collateralToken: token })
		await fixture.register(fixture.base.questionId, securityPool)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [owner.account.address, 1_000_000n * unit] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [other.account.address, 1_000_000n * unit] }))
		await fixture.deposit(1_000n * unit, owner, securityPool)
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		await approveToken(owner, token, feed)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), feed)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		const minimum = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [unit] })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [unit, minimum + 100n * unit, bounty], value: bounty }))
		const report = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, report)
		await fixture.authorize(200n * unit, owner, securityPool)
		await fixture.mint(100n * unit, fixture.base.questionId, { namespace: securityPool })
		await fixture.base.mockWindow.advanceTime(600n)
		const capital = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'capitalLedger', args: [fixture.base.genesisUniverse] })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'checkpoint' }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setBlocked', args: [owner.account.address, true] }))
		const claimTo = (recipient: `0x${string}`) => writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'claimEarnings', args: [recipient] }))
		await expect(claimTo(owner.account.address)).rejects.toThrow('SafeERC20Ops token call reverted')
		await expect(claimTo(zeroAddress)).rejects.toThrow('Invalid earnings recipient')
		const before = await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [other.account.address] })
		await claimTo(other.account.address)
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [other.account.address] })).toBeGreaterThan(before)
	})

	test('#1870 creation accepts only collateral that reports 6 to 18 decimals', async () => {
		const owner = fixture.owner()
		const token = (decimals: number) => deployContract(owner, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [decimals] }))
		for (const decimals of [0, 5, 19, 30]) await expect(fixture.deploySecurityPool(undefined, securityPoolEconomics, { collateralToken: await token(decimals) })).rejects.toThrow('Collateral decimals out of range')
		// A contract without decimals() cannot describe its raw units.
		await expect(fixture.deploySecurityPool(undefined, securityPoolEconomics, { collateralToken: getZoltarAddress() })).rejects.toThrow('Collateral decimals unavailable')
		for (const decimals of [6, 18]) await fixture.deploySecurityPool(undefined, securityPoolEconomics, { collateralToken: await token(decimals) })
	})

	test('#1870 a purchase whose holding-fee rate exceeds 96 bits succeeds within capacity', async () => {
		const owner = fixture.owner()
		const buyer = fixture.other()
		const token = await deployContract(owner, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [18] }))
		// At a 100% annual fee, 18-decimal principal above about 2.5e9 tokens needs a per-second rate above 2^96.
		const securityPool = await fixture.deploySecurityPool(undefined, { ...securityPoolEconomics, annualFeeBps: 10_000n }, { collateralToken: token })
		await fixture.register(fixture.base.questionId, securityPool)
		for (const recipient of [owner.account.address, buyer.account.address]) await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [recipient, 10n ** 30n] }))
		await fixture.deposit(1_000n * unit, owner, securityPool)
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		await approveToken(owner, token, feed)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), feed)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		// One REP backs 1e9 collateral tokens, so 1,000 REP can underwrite a multi-billion-token purchase.
		const price = 10n ** 9n
		const minimum = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [price] })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [price, minimum + 10n ** 28n, bounty], value: bounty }))
		const report = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, report)
		const cash = 3n * 10n ** 27n
		await fixture.authorize(2n * cash, owner, securityPool)
		expect(await owner.readContract({ ...(await servicesOf(owner, securityPool)), functionName: 'availableMintCapacity', args: [fixture.base.genesisUniverse] })).toBeGreaterThanOrEqual(cash)
		await fixture.mint(cash, fixture.base.questionId, { namespace: securityPool })
		const services = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'services' })
		const [rate] = await owner.readContract({ abi: servicesArtifact.abi, address: services, functionName: 'feeStream', args: [fixture.poolFor(fixture.base.questionId, undefined, undefined, securityPool).questionLedger] })
		expect(rate).toBeGreaterThan(2n ** 96n)
	})

	test.each([false, true])('six-decimal collateral funds direct reports and round trips (LP recipient is lock: %s)', async recipientIsLock => {
		const owner = fixture.owner()
		const buyer = fixture.other()
		const token = await deployContract(owner, encodeDeployData({ abi: tokenArtifact.abi, bytecode: `0x${tokenArtifact.evm.bytecode.object}`, args: [6] }))
		const floor = 10_000n
		const securityPool = await fixture.deploySecurityPool(undefined, { ...securityPoolEconomics, minimumCommitmentAttoEth: 1_000_000n, minimumPurchaseFeeAttoEth: 100n }, { collateralToken: token, minimumReportCollateral: floor })
		await fixture.register(fixture.base.questionId, securityPool)
		for (const recipient of [owner.account.address, buyer.account.address]) await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'mint', args: [recipient, 1_000_000_000n] }))
		await fixture.deposit(1_000n * unit, owner, securityPool)
		const feed = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'collateralToken' })).toBe(token)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEth' })).toBe(floor)
		await approveToken(owner, token, feed)
		await approveToken(owner, getRepTokenAddress(fixture.base.genesisUniverse), feed)
		const bounty = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'getRequestPriceCostAttoEth' })
		const price = 10n ** 30n // 1 REP per whole six-decimal token, scaled raw-unit ratio.
		await writeContractAndWait(owner, () => owner.writeContract({ abi: feedArtifact.abi, address: feed, functionName: 'requestSecurityPoolPrice', args: [price, 2_000_000n + floor, bounty], value: bounty }))
		const report = await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'pendingReportId' })
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, report)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'lastPrice' })).toBe(price)
		await fixture.authorize(100_000_000n, owner, securityPool)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'aggregateExposureAttoEth' })).toBe(100_000_000n)
		// Unused accepted capacity does not raise renewal funding in this collateral.
		expect(await owner.readContract({ abi: feedArtifact.abi, address: feed, functionName: 'minimumToken1ReportAttoEth' })).toBe(floor + 1_000_000n)
		const cash = 10_000_000n
		const quote = await buyer.readContract({ ...(await servicesOf(buyer, securityPool)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, cash] })
		// Nothing has been minted in this settlement book: the principal basis equals cash.
		const denominator = 10_000n * 365n * 86_400n
		const linearFee = (cash * securityPoolEconomics.annualFeeBps * securityPoolEconomics.purchaseFeePeriod + denominator - 1n) / denominator
		expect(quote).toBe(linearFee > 100n ? linearFee : 100n)
		expect(quote).toBe(2_740n)
		expect(await buyer.readContract({ ...(await servicesOf(buyer, securityPool)), functionName: 'purchaseQuote', args: [fixture.base.genesisUniverse, fixture.base.questionId, 1n] })).toBe(100n)
		const balance = () => buyer.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [buyer.account.address] })
		const snapshot = await fixture.base.mockWindow.anvilSnapshot()
		try {
			const beforeTiny = await balance()
			await expect(fixture.mint(1n, fixture.base.questionId, { namespace: securityPool, budget: 99n })).rejects.toThrow('Purchase fee exceeds budget')
			expect(await balance()).toBe(beforeTiny)
			await fixture.mint(1n, fixture.base.questionId, { namespace: securityPool, budget: 100n })
			expect(beforeTiny - (await balance())).toBe(101n)
		} finally {
			await fixture.base.mockWindow.anvilRevert(snapshot)
		}
		const before = await balance()
		await expect(fixture.mint(cash, fixture.base.questionId, { namespace: securityPool, budget: quote - 1n })).rejects.toThrow('Purchase fee exceeds budget')
		expect(await balance()).toBe(before)
		const mintHash = await fixture.mint(cash, fixture.base.questionId, { namespace: securityPool, budget: quote })
		const settlement = await owner.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'settlement' })
		const mintReceipt = await buyer.getTransactionReceipt({ hash: mintHash })
		const transfers = mintReceipt.logs
			.filter(log => log.address.toLowerCase() === token.toLowerCase())
			.flatMap(log => {
				const event = decodeEventLog({ abi: tokenArtifact.abi, data: log.data, topics: log.topics })
				return event.eventName === 'Transfer' ? [event.args] : []
			})
		expect(transfers.some(transfer => transfer.from === buyer.account.address && transfer.to === settlement && transfer.amount === cash)).toBe(true)
		const services = await buyer.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'services' })
		const capital = await buyer.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'capitalLedger', args: [fixture.base.genesisUniverse] })
		// The purchase fee goes straight to the capital ledger that vests it; services never holds collateral.
		expect(transfers.some(transfer => transfer.from === buyer.account.address && transfer.to === capital && transfer.amount === quote)).toBe(true)
		expect(transfers.some(transfer => transfer.from === services || transfer.to === services)).toBe(false)
		expect(before - (await balance())).toBe(cash + quote)
		const pool = fixture.poolFor(fixture.base.questionId, undefined, undefined, securityPool).questionLedger
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setFee', args: [100n] }))
		await expect(writeContractAndWait(buyer, () => buyer.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'redeemCompleteSet', args: [cash] }))).rejects.toThrow('Collateral transfer amount mismatch')
		expect(await balance()).toBe(before - cash - quote)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setFee', args: [0n] }))
		await writeContractAndWait(buyer, () => buyer.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'redeemCompleteSet', args: [cash] }))
		expect(await balance()).toBe(before - quote)
		const factory = await deployContract(owner, encodeDeployData({ abi: factoryArtifact.abi, bytecode: `0x${factoryArtifact.evm.bytecode.object}`, args: [getInfraContractAddresses().securityPoolFactory, 30n] }))
		const router = await deployContract(owner, encodeDeployData({ abi: routerArtifact.abi, bytecode: `0x${routerArtifact.evm.bytecode.object}`, args: [factory] }))
		await approveToken(buyer, token, router)
		const deadline = fixture.base.questionData.endTime - 1n
		const beforeRouter = await balance()
		await expect(buyer.writeContract({ abi: routerArtifact.abi, address: router, functionName: 'provideLiquidity', args: [pool, cash, 5_000n, maxUint256, maxUint256, 0n, 0n, 1n, buyer.account.address, deadline, 0n] })).rejects.toThrow('Invalid budget')
		await expect(buyer.writeContract({ abi: routerArtifact.abi, address: router, functionName: 'provideLiquidity', args: [pool, cash, 5_000n, maxUint256, maxUint256, 0n, 0n, 1n, buyer.account.address, deadline, cash] })).rejects.toThrow('Purchase fee exceeds budget')
		expect(await balance()).toBe(beforeRouter)
		const lock = '0x0000000000000000000000000000000000000001'
		const recipient = recipientIsLock ? lock : buyer.account.address
		const initializeRequest = { abi: routerArtifact.abi, address: router, functionName: 'provideLiquidity', args: [pool, cash, 5_000n, maxUint256, maxUint256, 0n, 0n, 1n, recipient, deadline, 2n * cash] } as const
		const initial = (await buyer.simulateContract(initializeRequest)).result
		expect(initial.liquidity).toBe(initial.yesUsed - 1_000n)
		expect(initial.yesUsed).toBe(initial.noUsed)
		await writeContractAndWait(buyer, () => buyer.writeContract(initializeRequest))
		expect(await buyer.readContract({ abi: pairArtifact.abi, address: initial.pair, functionName: 'MINIMUM_LIQUIDITY_LOCK' })).toBe(lock)
		expect(await buyer.readContract({ abi: pairArtifact.abi, address: initial.pair, functionName: 'totalSupply' })).toBe(initial.yesUsed)
		expect(await buyer.readContract({ abi: pairArtifact.abi, address: initial.pair, functionName: 'balanceOf', args: [lock] })).toBe(recipientIsLock ? initial.yesUsed : 1_000n)
		expect(await buyer.readContract({ abi: pairArtifact.abi, address: initial.pair, functionName: 'balanceOf', args: [recipient] })).toBe(recipientIsLock ? initial.yesUsed : initial.liquidity)
		expect(await buyer.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [router] })).toBe(0n)
		expect(await buyer.getBalance({ address: router })).toBe(0n)
		const pair = await buyer.readContract({ abi: factoryArtifact.abi, address: factory, functionName: 'getPair', args: [pool] })
		// Every token-funded route uses its own budget; a failed or successful call
		// must not affect the funding mode of the next operation.
		await writeContractAndWait(buyer, () => buyer.writeContract({ abi: routerArtifact.abi, address: router, functionName: 'provideLiquidity', args: [pool, cash, 5_000n, maxUint256, maxUint256, 0n, 0n, 1n, buyer.account.address, deadline, 2n * cash] }))
		await writeContractAndWait(buyer, () => buyer.writeContract({ abi: routerArtifact.abi, address: router, functionName: 'provideLiquidity', args: [pool, cash, 0n, maxUint256, maxUint256, 0n, 0n, 1n, buyer.account.address, deadline, 2n * cash] }))
		await writeContractAndWait(buyer, () => buyer.writeContract({ abi: routerArtifact.abi, address: router, functionName: 'enterPosition', args: [pair, cash, 1, 1n, buyer.account.address, deadline, 2n * cash] }))
		await expect(buyer.writeContract({ abi: routerArtifact.abi, address: router, functionName: 'enterPosition', args: [pair, cash, 1, 1n, buyer.account.address, deadline, 2n * cash], value: 2n * cash })).rejects.toThrow('Send no ETH for non-WETH collateral')
		expect(await buyer.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [router] })).toBe(0n)
		expect(await buyer.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'allowance', args: [router, services] })).toBe(0n)
		expect(await buyer.getBalance({ address: router })).toBe(0n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'setFee', args: [100n] }))
		const taxedBalance = await balance()
		await expect(fixture.mint(cash, fixture.base.questionId, { namespace: securityPool })).rejects.toThrow('Collateral transfer amount mismatch')
		expect(await balance()).toBe(taxedBalance)
	})
})
