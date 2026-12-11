import { join } from 'node:path'
import { getContractOutput, loadContractsJson, normalizeStorageLayout } from '../contractArtifactHelpers'
import { loadSecurityPoolPriceSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { describe, expect, test } from 'bun:test'
import { decodeEventLog, parseAbiItem, toEventSelector, getAddress, zeroAddress, encodeFunctionData, isHex, createPublicClient, custom, type Hash, keccak256, encodeAbiParameters, parseAbiParameters, toHex } from '@zoltar/core-shared/evm/ethereum'
import { getOpenOracleGameTuple, getOpenOracleHelperTuple } from '@zoltar/open-oracle-shared/openOracle/openOracle'
import {
	statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact,
	statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed as coordinatorArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
	statoblast_openOracle_OpenOracle_OpenOracle as oracleArtifact,
} from '../../types/contractArtifact'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { fundCoordinatorInitialReport, getOpenOracleReportMeta, getOpenOracleReportStatus, getPendingReportId, getRequestPriceCostAttoEth, loadOpenOracleEventState, openOracleSettle, openOracleSettleWithGasPrice, requestPriceWithValue, wrapWeth } from '../../testSupport/simulator/utils/contracts/statoblast'
import { approveToken } from '../../testSupport/simulator/utils/utilities'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const priceCandidateAccepted = parseAbiItem('event PriceCandidateAccepted(uint256 indexed reportId, uint256 candidatePrice, uint256 canonicalPrice, uint256 observationTimestamp, bool canonicalUpdated)')

describe('Statoblast: central capital shared price feed', () => {
	const fixture = useSecurityPoolFixture()
	const feed = () => fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })

	test('#1624 recovery rejects a settled positive price with a zero liquidation bound', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const bounty = await owner.readContract({ ...target, functionName: 'getRequestPriceCostAttoEth' })
		await requestPriceWithValue(owner, target.address, bounty, unit)
		const id = await owner.readContract({ ...target, functionName: 'pendingReportId' })
		const [, ceiling] = await owner.readContract({ ...target, functionName: 'reportCandidates', args: [id] })
		await fixture.base.mockWindow.advanceTime(481n)
		await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: [toHex(ceiling + 1n)] })
		await openOracleSettleWithGasPrice(owner, id, ceiling + 1n)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [id] })).toBe(0n)
		const oracle = getInfraContractAddresses().openOracle
		const [, amount2] = await owner.readContract({ abi: oracleArtifact.abi, address: oracle, functionName: 'storedGame', args: [id] })
		const amount1 = amount2 * unit
		expect(amount1).toBeLessThan(1n << 128n)
		const layout = normalizeStorageLayout(getContractOutput(loadContractsJson(join(import.meta.dir, '..')), 'contracts/statoblast/openOracle/OpenOracle.sol', 'OpenOracle'))
		const field = layout.find(entry => entry.label === 'storedGame')
		if (field === undefined) throw new Error('Missing oracle game storage')
		const slot = keccak256(encodeAbiParameters(parseAbiParameters('uint256,uint256'), [id, BigInt(field.slot)]))
		// Retain the actual settled candidate and clocks while controlling only
		// its final report ratio, including the independently sufficient REP side.
		await fixture.base.mockWindow.request({ method: 'anvil_setStorageAt', params: [oracle, slot, toHex(amount1 | (amount2 << 128n), { size: 32 })] })
		const priceBefore = await owner.readContract({ ...target, functionName: 'lastPrice' })
		await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: ['0x0'] })
		await writeContractAndWait(owner, () => owner.writeContract({ ...target, functionName: 'recoverReport', args: [id], gasPrice: ceiling }))
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [id] })).toBe(2n)
		expect(await owner.readContract({ ...target, functionName: 'lastPrice' })).toBe(priceBefore)
	})

	test('#1624 positive prices whose liquidation bound is zero cannot be quoted', async () => {
		await fixture.prepare()
		const target = { abi: feedArtifact.abi, address: await feed() }
		await expect(fixture.owner().readContract({ ...target, functionName: 'minimumToken1ReportAttoEthForPrice', args: [1n] })).rejects.toThrow('Oracle liquidation price is zero')
		expect(await fixture.owner().readContract({ ...target, functionName: 'minimumToken1ReportAttoEthForPrice', args: [2n] })).toBeGreaterThan(0n)
	})

	test('#1503 questions use the canonical shared feed directly without individual adapters', async () => {
		await fixture.prepare()
		const canonical = await feed()
		expect(getAddress(fixture.poolFor(fixture.base.questionId).priceFeed)).toBe(getAddress(canonical))
		expect(getAddress(fixture.poolFor(fixture.secondQuestionId).priceFeed)).toBe(getAddress(canonical))
	})

	test('#1503 direct report funding passes through the feed to OpenOracle and names its sponsor as reporter', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const bounty = await getRequestPriceCostAttoEth(owner, target.address)
		const hash = await requestPriceWithValue(owner, target.address, bounty, unit)
		const report = await getPendingReportId(owner, target.address)
		const [sponsor] = await owner.readContract({ ...target, functionName: 'reportCandidates', args: [report] })
		expect(sponsor).toBe(owner.account.address)
		const { game } = (await loadOpenOracleEventState(owner, report)).latest
		expect(getAddress(game.currentReporter)).toBe(owner.account.address)
		expect(getAddress(game.callbackContract)).toBe(getAddress(await owner.readContract({ ...target, functionName: 'reportCallback' })))
		const receipt = await owner.getTransactionReceipt({ hash })
		const rep = await owner.readContract({ ...target, functionName: 'reputationToken' })
		const collateral = await owner.readContract({ ...target, functionName: 'collateralToken' })
		for (const token of [rep, collateral]) {
			const outgoing = receipt.logs
				.filter(log => getAddress(log.address) === getAddress(token))
				.flatMap(log => {
					const event = decodeEventLog({ abi: tokenArtifact.abi, topics: log.topics, data: log.data })
					return event.eventName === 'Transfer' && getAddress(event.args.from) === owner.account.address ? [event.args] : []
				})
			expect(outgoing).toHaveLength(1)
			expect(getAddress(outgoing[0]?.to ?? zeroAddress)).toBe(getAddress(target.address))
			expect(await owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'allowance', args: [target.address, getInfraContractAddresses().openOracle] })).toBe(0n)
		}
	})

	test('#1252 the public settlement bounty covers its callback gas at the configured priority fee', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const bounty = await owner.readContract({ ...target, functionName: 'getRequestPriceCostAttoEth' })
		const gas = await owner.readContract({ ...target, functionName: 'getSettlementCallbackGasLimit' })
		const priority = await owner.readContract({ ...target, functionName: 'initialReportPriorityFeeAttoEthPerGas' })
		expect(bounty).toBeGreaterThanOrEqual(gas * priority)
	})

	test('#1252 a public RPC client quotes the actual nonzero block base fee', async () => {
		await fixture.prepare()
		await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: ['0x7'] })
		await fixture.base.mockWindow.request({ method: 'evm_mine', params: [] })
		const client = createPublicClient({ transport: custom(fixture.base.mockWindow) })
		const snapshot = await loadSecurityPoolPriceSnapshot({ client, securityPool: fixture.securityPool, owner: fixture.owner().account.address, universeId: fixture.base.genesisUniverse })
		const priority = await client.readContract({ abi: feedArtifact.abi, address: snapshot.feed, functionName: 'initialReportPriorityFeeAttoEthPerGas' })
		const authoritative = await fixture.owner().readContract({ abi: feedArtifact.abi, address: snapshot.feed, functionName: 'getRequestPriceCostAttoEth', gasPrice: 7n, account: fixture.owner().account.address })
		expect(snapshot.observation?.bounty).toBe(authoritative)
		expect(authoritative).toBe(15_804_573n * (7n + priority) + 101n)
	})

	test.each([
		{ reverse: false, recover: false },
		{ reverse: true, recover: false },
		{ reverse: false, recover: true },
		{ reverse: true, recover: true },
	])('#1553 preserves first same-time price (reverse: $reverse, recovery: $recover)', async ({ reverse, recover }) => {
		// Both price orders must leave enough backing for the requested health increase.
		await fixture.prepare(3_000n * unit, 200n * unit)
		const owner = fixture.owner()
		const other = fixture.other()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const bounty = 3n * (await owner.readContract({ ...target, functionName: 'getRequestPriceCostAttoEth' }))
		const deadline = (await owner.getBlock()).timestamp + 5_000n
		const token = await owner.readContract({ ...target, functionName: 'weth' })
		const rep = await owner.readContract({ ...target, functionName: 'reputationToken' })
		for (const sponsor of [owner, other]) {
			await wrapWeth(sponsor, 200n * unit)
			await approveToken(sponsor, token, target.address)
			await approveToken(sponsor, rep, target.address)
		}
		const prices = [unit, 2n * unit]
		let index = 0
		const hashes: Hash[] = []
		await fixture.base.mockWindow.requestRaw({ method: 'evm_setAutomine', params: [false] })
		try {
			for (const sponsor of [owner, other]) {
				const price = prices[index++]
				if (price === undefined) throw new Error('Missing report price')
				const data = encodeFunctionData({
					...target,
					functionName: 'requestSecurityPoolPriceWithOperations',
					args: [price, 100n * unit, bounty, { gasLimit: 600_000n, minimumPrice: unit, maximumPrice: 2n * unit, deadline, operations: [{ gasLimit: 500_000n, data: encodeFunctionData({ abi: capitalArtifact.abi, functionName: 'setHealthTarget', args: [15_000n] }) }] }],
				})
				const hash = await fixture.base.mockWindow.requestRaw({ method: 'eth_sendTransaction', params: [{ from: sponsor.account.address, to: target.address, data, value: `0x${bounty.toString(16)}`, gas: '0x7a1200' }] })
				if (typeof hash !== 'string' || !isHex(hash) || hash.length !== 66) throw new Error('Missing report transaction hash')
				hashes.push(`0x${hash.slice(2)}`)
			}
			await fixture.base.mockWindow.requestRaw({ method: 'evm_mine', params: [] })
		} finally {
			await fixture.base.mockWindow.requestRaw({ method: 'evm_setAutomine', params: [true] })
		}
		for (const hash of hashes) expect((await owner.getTransactionReceipt({ hash })).status).toBe('success')
		const second = await owner.readContract({ ...target, functionName: 'pendingReportId' })
		await fixture.base.mockWindow.advanceTime(481n)
		const first = reverse ? second : second - 1n
		const firstSettlement = await openOracleSettle(owner, first)
		const firstPrice = await owner.readContract({ ...target, functionName: 'lastPrice' })
		const observationTimestamp = await owner.readContract({ ...target, functionName: 'lastSettlementTimestamp' })
		const acceptedCandidate = async (hash: Hash) => {
			const receipt = await owner.getTransactionReceipt({ hash })
			const log = receipt.logs.find(log => getAddress(log.address) === getAddress(target.address) && log.topics[0] === toEventSelector(priceCandidateAccepted))
			return log === undefined ? undefined : decodeEventLog({ abi: [priceCandidateAccepted], data: log.data, topics: log.topics }).args
		}
		expect(await acceptedCandidate(firstSettlement)).toEqual({ reportId: first, candidatePrice: firstPrice, canonicalPrice: firstPrice, observationTimestamp, canonicalUpdated: true })
		const epoch = await owner.readContract({ ...target, functionName: 'acceptedEpoch' })
		const limits = await owner.readContract({ ...target, functionName: 'acceptedRepExposureLimitAttoRep' })
		const later = reverse ? second - 1n : second
		let completion: Hash
		if (recover) {
			const [, ceiling] = await owner.readContract({ ...target, functionName: 'reportCandidates', args: [later] })
			await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: [`0x${(ceiling + 1n).toString(16)}`] })
			await openOracleSettleWithGasPrice(owner, later, ceiling + 1n)
			expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [later] })).toBe(0n)
			await fixture.base.mockWindow.request({ method: 'anvil_setNextBlockBaseFeePerGas', params: ['0x0'] })
			completion = await writeContractAndWait(owner, () => owner.writeContract({ ...target, functionName: 'recoverReport', args: [later], gasPrice: ceiling }))
		} else completion = await openOracleSettle(owner, later)
		const receipt = await owner.getTransactionReceipt({ hash: completion })
		const events = receipt.logs.filter(log => log.address.toLowerCase() === target.address.toLowerCase()).map(log => decodeEventLog({ abi: feedArtifact.abi, data: log.data, topics: log.topics }))
		expect(events.some(event => event.eventName === 'PriceReported' && event.args.reportId === later && event.args.price === firstPrice)).toBe(true)
		expect(await acceptedCandidate(completion)).toEqual({ reportId: later, candidatePrice: reverse ? unit : 2n * unit, canonicalPrice: firstPrice, observationTimestamp, canonicalUpdated: false })
		expect(await owner.readContract({ ...target, functionName: 'lastPrice' })).toBe(firstPrice)
		expect(await owner.readContract({ ...target, functionName: 'acceptedEpoch' })).toBe(epoch)
		expect(await owner.readContract({ ...target, functionName: 'acceptedRepExposureLimitAttoRep' })).toBe(limits)
		for (const sponsor of [owner, other]) expect((await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'ownerAccount', args: [sponsor.account.address] })).targetHealthFactorBps).toBe(15_000n)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [second] })).toBe(1n)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [second - 1n] })).toBe(1n)
	})

	test('a question coordinator respects the sponsor’s signed collateral budget (#1351)', async () => {
		await fixture.prepare(1_000n * unit, 100n * unit)
		const owner = fixture.owner()
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		const { minimumToken1ReportAttoEth: minimum } = await fundCoordinatorInitialReport(owner, coordinator, unit)
		const bounty = await getRequestPriceCostAttoEth(owner, coordinator)
		const request = { abi: coordinatorArtifact.abi, address: coordinator, functionName: 'requestSecurityPoolPrice', value: bounty } as const
		const pendingBefore = await getPendingReportId(owner, coordinator)

		await expect(owner.simulateContract({ ...request, args: [unit, minimum - 1n, bounty] })).rejects.toThrow('Report funding below minimum')
		expect(await getPendingReportId(owner, coordinator)).toBe(pendingBefore)
		await writeContractAndWait(owner, () => owner.writeContract({ ...request, args: [unit, minimum, bounty] }))
		const reportId = await getPendingReportId(owner, coordinator)
		expect((await loadOpenOracleEventState(owner, reportId)).latest.game.currentAmount1).toBe(minimum)
	})

	test('an accurate small report cannot veto an independently funded growth report', async () => {
		await fixture.deposit(1_000n * unit)
		await fixture.refreshPrice(fixture.base.questionId, unit, fixture.securityPool, 2n * unit)
		await fixture.authorize(100n * unit)
		const owner = fixture.owner()
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		const otherCoordinator = fixture.poolFor(fixture.secondQuestionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit)
		const smallReport = await getPendingReportId(owner, coordinator)
		await requestPriceWithValue(owner, otherCoordinator, await getRequestPriceCostAttoEth(owner, otherCoordinator), unit, 10n * unit)
		const growthReport = await getPendingReportId(owner, otherCoordinator)
		expect(growthReport).not.toBe(smallReport)
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, growthReport)
		await fixture.authorize(300n * unit)
		await openOracleSettle(owner, smallReport)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: await feed(), functionName: 'reportOutcome', args: [growthReport] })).toBe(1n)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: await feed(), functionName: 'reportOutcome', args: [smallReport] })).toBe(2n)
	})

	test('settled report funding is withdrawable only by its sponsor (#1409)', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const other = fixture.other()
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit)
		const id = await getPendingReportId(owner, coordinator)
		const { game } = (await loadOpenOracleEventState(owner, id)).latest
		const oracle = { abi: oracleArtifact.abi, address: getInfraContractAddresses().openOracle }
		const credit = (holder: `0x${string}`, token: `0x${string}`) => owner.readContract({ ...oracle, functionName: 'tokenHolder', args: [holder, token] })
		const creditBefore = [await credit(owner.account.address, game.token1), await credit(owner.account.address, game.token2)] as const
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, id)
		expect(await credit(owner.account.address, game.token1)).toBe(creditBefore[0] + game.currentAmount1)
		expect(await credit(owner.account.address, game.token2)).toBe(creditBefore[1] + game.currentAmount2)
		for (const [token, amount] of [
			[game.token1, game.currentAmount1],
			[game.token2, game.currentAmount2],
		] as const) {
			const balance = (address: `0x${string}`) => owner.readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [address] })
			const ownerBefore = await balance(owner.account.address)
			const ownerCredit = await credit(owner.account.address, token)
			// Another account's withdrawal only draws on its own internal balance.
			await writeContractAndWait(other, () => other.writeContract({ ...oracle, functionName: 'withdraw', args: [token, amount] }))
			expect(await credit(owner.account.address, token)).toBe(ownerCredit)
			await writeContractAndWait(owner, () => owner.writeContract({ ...oracle, functionName: 'withdraw', args: [token, amount] }))
			expect(await balance(owner.account.address)).toBe(ownerBefore + amount)
		}
		expect(await credit(owner.account.address, game.token1)).toBe(creditBefore[0])
		expect(await credit(owner.account.address, game.token2)).toBe(creditBefore[1])
	})

	test('concurrent sponsors cannot collect another candidate refund, including disputed funding', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const other = fixture.other()
		const firstCoordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		const secondCoordinator = fixture.poolFor(fixture.secondQuestionId).priceFeed
		const target = { abi: feedArtifact.abi, address: await feed() }
		await requestPriceWithValue(owner, firstCoordinator, await getRequestPriceCostAttoEth(owner, firstCoordinator), 2n * unit)
		const firstId = await getPendingReportId(owner, firstCoordinator)
		const first = (await loadOpenOracleEventState(owner, firstId)).latest
		const [firstSponsor] = await owner.readContract({ ...target, functionName: 'reportCandidates', args: [firstId] })
		expect(firstSponsor).toBe(owner.account.address)
		await requestPriceWithValue(other, secondCoordinator, await getRequestPriceCostAttoEth(other, secondCoordinator), unit)
		const secondId = await getPendingReportId(other, secondCoordinator)
		const second = (await loadOpenOracleEventState(other, secondId)).latest
		const [secondSponsor] = await owner.readContract({ ...target, functionName: 'reportCandidates', args: [secondId] })
		expect(secondSponsor).toBe(other.account.address)
		const oracle = getInfraContractAddresses().openOracle
		const credit = (holder: `0x${string}`) => owner.readContract({ abi: oracleArtifact.abi, address: oracle, functionName: 'tokenHolder', args: [holder, first.game.token1] })
		const ownerCreditBefore = await credit(owner.account.address)
		await wrapWeth(other, first.game.currentAmount1 * 3n)
		await approveToken(other, first.game.token1, oracle)
		await approveToken(other, first.game.token2, oracle)
		const nextAmount1 = (first.game.currentAmount1 * first.game.multiplier) / 100n
		await fixture.base.mockWindow.advanceTime(100n)
		await writeContractAndWait(other, () => other.writeContract({ abi: oracleArtifact.abi, address: oracle, functionName: 'dispute', args: [firstId, nextAmount1, nextAmount1, other.account.address, false, false, getOpenOracleGameTuple(first.game), getOpenOracleHelperTuple(first.helper), [0n, 0n, 0n, 0n]] }))
		// The dispute credits the displaced first sponsor directly, before its game settles.
		const firstCredit = (await credit(owner.account.address)) - ownerCreditBefore
		expect(firstCredit).toBeGreaterThan(0n)
		const otherCreditBefore = await credit(other.account.address)
		const otherWeth = await other.readContract({ abi: tokenArtifact.abi, address: second.game.token1, functionName: 'balanceOf', args: [other.account.address] })
		await fixture.base.mockWindow.advanceTime(381n)
		await openOracleSettle(other, secondId)
		expect(await credit(owner.account.address)).toBe(ownerCreditBefore + firstCredit)
		expect(await credit(other.account.address)).toBe(otherCreditBefore + second.game.currentAmount1)
		expect(await other.readContract({ abi: tokenArtifact.abi, address: second.game.token1, functionName: 'balanceOf', args: [other.account.address] })).toBe(otherWeth)
		// Neither sponsor can draw on the other's credit; each withdraws exactly its own.
		await writeContractAndWait(other, () => other.writeContract({ abi: oracleArtifact.abi, address: oracle, functionName: 'withdraw', args: [second.game.token1, second.game.currentAmount1] }))
		expect(await other.readContract({ abi: tokenArtifact.abi, address: second.game.token1, functionName: 'balanceOf', args: [other.account.address] })).toBe(otherWeth + second.game.currentAmount1)
		expect(await credit(owner.account.address)).toBe(ownerCreditBefore + firstCredit)
		const ownerWeth = await owner.readContract({ abi: tokenArtifact.abi, address: first.game.token1, functionName: 'balanceOf', args: [owner.account.address] })
		await writeContractAndWait(owner, () => owner.writeContract({ abi: oracleArtifact.abi, address: oracle, functionName: 'withdraw', args: [first.game.token1, firstCredit] }))
		expect(await owner.readContract({ abi: tokenArtifact.abi, address: first.game.token1, functionName: 'balanceOf', args: [owner.account.address] })).toBe(ownerWeth + firstCredit)
		expect(await credit(other.account.address)).toBe(otherCreditBefore)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [firstId] })).toBe(0n)
	})

	test('a newer report funds pledged REP while the growth proof keeps its owner collateral floor', async () => {
		await fixture.deposit(1_000n * unit)
		const owner = fixture.owner()
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		const otherCoordinator = fixture.poolFor(fixture.secondQuestionId).priceFeed
		const target = { abi: feedArtifact.abi, address: await feed() }
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), 2n * unit, 100n * unit)
		const largeReport = await getPendingReportId(owner, coordinator)
		await fixture.base.mockWindow.advanceTime(1n)
		// The candidate must fund all pledged REP, including principal now exposed to liquidation penalties.
		await requestPriceWithValue(owner, otherCoordinator, await getRequestPriceCostAttoEth(owner, otherCoordinator), unit, 10n * unit)
		const smallReport = await getPendingReportId(owner, otherCoordinator)
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, largeReport)
		await fixture.authorize(100n * unit)
		await openOracleSettle(owner, smallReport)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [smallReport] })).toBe(1n)
		expect(await owner.readContract({ ...target, functionName: 'acceptedExposureLimitAttoEth' })).toBe(999n * unit)
		const [protectedPrice, protectedEpoch] = await owner.readContract({ ...target, functionName: 'reportAuthorization', args: [largeReport, 200n * unit] })
		await writeContractAndWait(owner, () => owner.writeContract({ ...capital, functionName: 'setCommitmentWithReport', args: [largeReport, 200n * unit] }))
		expect(await owner.readContract({ ...capital, functionName: 'ownerConservativePrice', args: [owner.account.address] })).toBe(protectedPrice)
		// The growth proof records its conservative quote as the owner's funding floor for the accepted epoch, so withdrawals are checked at that price.
		expect(protectedEpoch).toBe(await owner.readContract({ ...capital, functionName: 'acceptedPriceEpoch' }))
		await expect(owner.writeContract({ ...capital, functionName: 'withdrawPrincipal', args: [200n * unit, owner.account.address] })).rejects.toThrow('Owner collateral too low')
		await writeContractAndWait(owner, () => owner.writeContract({ ...capital, functionName: 'withdrawPrincipal', args: [100n * unit, owner.account.address] }))
		await fixture.refreshPrice()
		expect(await owner.readContract({ ...capital, functionName: 'ownerConservativePrice', args: [owner.account.address] })).toBeLessThan(protectedPrice)
		await writeContractAndWait(owner, () => owner.writeContract({ ...capital, functionName: 'withdrawPrincipal', args: [200n * unit, owner.account.address] }))
	})

	test('report exposure follows direct capital authorizations without a question synchronization transaction', async () => {
		await fixture.deposit(1_000n * unit)
		await fixture.refreshPrice()
		const shared = await feed()
		const exposure = () => fixture.owner().readContract({ abi: feedArtifact.abi, address: shared, functionName: 'aggregateExposureAttoEth' })
		const minimum = () => fixture.owner().readContract({ abi: feedArtifact.abi, address: shared, functionName: 'minimumToken1ReportAttoEth' })
		expect(await exposure()).toBe(0n)
		await fixture.authorize(100n * unit)
		expect(await exposure()).toBe(100n * unit)
		const firstMinimum = await minimum()
		expect(firstMinimum).toBeGreaterThan(unit)
		await fixture.authorize(200n * unit)
		expect(await exposure()).toBe(200n * unit)
		expect(await minimum()).toBeGreaterThan(firstMinimum)
		// Every coordinator quotes the same current security pool exposure.
		for (const question of [fixture.base.questionId, fixture.secondQuestionId]) {
			const coordinator = fixture.poolFor(question).priceFeed
			expect(await fixture.owner().readContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'minimumToken1ReportAttoEth' })).toBe(await minimum())
		}
		expect(await exposure()).toBe(200n * unit)
	})

	test('one accepted report sets the same price and expiry for capital and every question', async () => {
		const owner = fixture.owner()
		const shared = { abi: feedArtifact.abi, address: await feed() }
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		expect(await owner.readContract({ ...shared, functionName: 'lastPrice' })).toBe(0n)
		expect(await owner.readContract({ ...capital, functionName: 'acceptedPrice' })).toBe(0n)
		for (const functionName of ['conservativePrice', 'liquidationPrice'] as const) {
			expect(await owner.readContract({ ...shared, functionName })).toBe(0n)
			expect(await owner.readContract({ ...capital, functionName })).toBe(0n)
		}

		const price = 2n * unit
		await fixture.refreshPrice(fixture.secondQuestionId, price)
		expect(await owner.readContract({ ...shared, functionName: 'lastPrice' })).toBe(price)
		expect(await owner.readContract({ ...capital, functionName: 'acceptedPrice' })).toBe(price)
		const precision = 10_000_000n
		const uncertainty = await owner.readContract({ ...shared, functionName: 'targetPriceErrorForDispute' })
		const scaled = price * precision
		const conservativeDenominator = precision - uncertainty
		const liquidationDenominator = precision + uncertainty
		expect(scaled % conservativeDenominator).toBeGreaterThan(0n)
		expect(scaled % liquidationDenominator).toBeGreaterThan(0n)
		const conservativePrice = scaled / conservativeDenominator + 1n
		const liquidationPrice = scaled / liquidationDenominator
		expect(liquidationPrice).toBeLessThan(price)
		expect(conservativePrice).toBeGreaterThan(price)
		expect(await owner.readContract({ ...shared, functionName: 'conservativePrice' })).toBe(conservativePrice)
		expect(await owner.readContract({ ...capital, functionName: 'conservativePrice' })).toBe(conservativePrice)
		expect(await owner.readContract({ ...shared, functionName: 'liquidationPrice' })).toBe(liquidationPrice)
		expect(await owner.readContract({ ...capital, functionName: 'liquidationPrice' })).toBe(liquidationPrice)
		const settled = await owner.readContract({ ...shared, functionName: 'lastSettlementTimestamp' })
		for (const question of [fixture.base.questionId, fixture.secondQuestionId]) {
			const target = { abi: coordinatorArtifact.abi, address: fixture.poolFor(question).priceFeed }
			expect(await fixture.owner().readContract({ ...target, functionName: 'isPriceValid' })).toBe(true)
			expect(await fixture.owner().readContract({ ...target, functionName: 'lastSettlementTimestamp' })).toBe(settled)
		}
		expect(await owner.readContract({ ...capital, functionName: 'priceValidUntil' })).toBe(settled + 780n)
	})

	test('production challenge periods permit successive renewals without a stale capital interval', async () => {
		await fixture.deposit()
		await fixture.refreshPrice()
		await fixture.authorize()
		const owner = fixture.owner()
		const shared = await feed()
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		let previousExpiry = await owner.readContract({ ...capital, functionName: 'priceValidUntil' })
		for (const { question, price } of [
			{ question: fixture.base.questionId, price: unit + 1n },
			{ question: fixture.secondQuestionId, price: unit + 2n },
		]) {
			const coordinator = fixture.poolFor(question).priceFeed
			await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), price)
			const reportId = await getPendingReportId(owner, coordinator)
			const meta = await getOpenOracleReportMeta(owner, reportId)
			expect(meta.settlementTime).toBe(480n)
			await fixture.base.mockWindow.advanceTime(meta.settlementTime + 1n)
			expect((await owner.getBlock()).timestamp).toBeLessThan(previousExpiry)
			for (const currentQuestion of [fixture.base.questionId, fixture.secondQuestionId]) {
				expect(await owner.readContract({ abi: coordinatorArtifact.abi, address: fixture.poolFor(currentQuestion).priceFeed, functionName: 'isPriceValid' })).toBe(true)
			}
			await openOracleSettle(owner, reportId)
			expect(await owner.readContract({ abi: feedArtifact.abi, address: shared, functionName: 'lastPrice' })).toBe(price)
			const nextExpiry = await owner.readContract({ ...capital, functionName: 'priceValidUntil' })
			expect(nextExpiry).toBeGreaterThan(previousExpiry)
			previousExpiry = nextExpiry
		}
	})

	test('pending and disputed renewals preserve the challenge period and cannot extend exact-boundary freshness', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const shared = await feed()
		const target = { abi: feedArtifact.abi, address: shared }
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		const expiry = await owner.readContract({ ...capital, functionName: 'priceValidUntil' })
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit + 1n)
		const reportId = await getPendingReportId(owner, coordinator)
		await expect(openOracleSettle(owner, reportId)).rejects.toThrow()
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit)
		const challenger = fixture.other()
		const oracle = getInfraContractAddresses().openOracle
		const state = (await loadOpenOracleEventState(owner, reportId)).latest
		await wrapWeth(challenger, state.game.currentAmount1 * 3n)
		await approveToken(challenger, state.game.token1, oracle)
		await approveToken(challenger, state.game.token2, oracle)
		await fixture.base.mockWindow.advanceTime(100n)
		await writeContractAndWait(challenger, () =>
			challenger.writeContract({
				abi: oracleArtifact.abi,
				address: oracle,
				functionName: 'dispute',
				args: [reportId, (state.game.currentAmount1 * state.game.multiplier) / 100n, state.game.currentAmount2 * 2n, challenger.account.address, false, false, getOpenOracleGameTuple(state.game), getOpenOracleHelperTuple(state.helper), [0n, 0n, 0n, 0n]],
			}),
		)
		await expect(openOracleSettle(owner, reportId)).rejects.toThrow()
		expect(await owner.readContract({ ...capital, functionName: 'priceValidUntil' })).toBe(expiry)
		// The unsponsored question still uses the accepted price during renewal.
		await fixture.mint(unit, fixture.secondQuestionId)
		await fixture.base.mockWindow.setTime(expiry - 1n)
		expect(await owner.readContract({ ...target, functionName: 'isPriceValid' })).toBe(true)
		await fixture.base.mockWindow.setTime(expiry)
		expect(await owner.readContract({ ...target, functionName: 'isPriceValid' })).toBe(false)
		expect(await owner.readContract({ ...capital, functionName: 'isPriceValid' })).toBe(false)
		expect(await owner.readContract({ ...capital, functionName: 'priceValidUntil' })).toBe(expiry)
		await expect(fixture.mint()).rejects.toThrow()
	})

	test('accepted exposure remains a persistent cap even when no candidate is pending', async () => {
		await fixture.deposit(1_000n * unit)
		await fixture.refreshPrice(fixture.base.questionId, unit, fixture.securityPool, 2n * unit)
		await fixture.authorize(100n * unit)
		await expect(fixture.authorize(200n * unit)).rejects.toThrow('Accepted report exposure exceeded')
		const owner = fixture.owner()
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit, 10n * unit)
		const reportId = await getPendingReportId(owner, coordinator)
		await expect(fixture.authorize(200n * unit)).rejects.toThrow('Accepted report exposure exceeded')
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, reportId)
		await fixture.authorize(200n * unit)
		expect(await owner.readContract({ abi: feedArtifact.abi, address: await feed(), functionName: 'pendingReportId' })).toBe(0n)
	})

	test('oversized accepted capacity does not raise renewal funding while the price is fresh', async () => {
		await fixture.prepare(1_000n * unit, 100n * unit)
		const owner = fixture.owner()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		const minimum = 10n * unit
		expect(await owner.readContract({ ...target, functionName: 'isPriceValid' })).toBe(true)
		expect(await owner.readContract({ ...target, functionName: 'minimumToken1ReportAttoEth' })).toBe(unit + unit / 100n)
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit)
		const reportId = await getPendingReportId(owner, coordinator)
		expect((await loadOpenOracleEventState(owner, reportId)).latest.game.currentAmount1).toBe(minimum)
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, reportId)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [reportId] })).toBe(1n)
		expect(await owner.readContract({ ...target, functionName: 'acceptedExposureLimitAttoEth' })).toBe(999n * unit)
		expect(await owner.readContract({ ...target, functionName: 'isPriceValid' })).toBe(true)
	})

	test('growth beyond a pending renewal budget rejects it without changing accepted capacity', async () => {
		await fixture.prepare(1_000n * unit, 100n * unit)
		const owner = fixture.owner()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		const coverage = await owner.readContract({ ...target, functionName: 'acceptedExposureLimitAttoEth' })
		expect(await owner.readContract({ ...target, functionName: 'aggregateExposureAttoEth' })).toBeLessThan(coverage)
		// The sponsor asks for nothing above the quoted minimum.
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit)
		const reportId = await getPendingReportId(owner, coordinator)
		// Additional pledged REP exceeds the pending report’s REP budget, while the accepted report still secures growth.
		await fixture.deposit(unit)
		await fixture.authorize(100n * unit + 100n)
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, reportId)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [reportId] })).toBe(2n)
		expect(await owner.readContract({ ...target, functionName: 'acceptedExposureLimitAttoEth' })).toBe(coverage)
		// Expiry does not change sizing: only the live exposure matters.
		await fixture.base.mockWindow.advanceTime(BigInt(await owner.readContract({ ...target, functionName: 'priceValidityWindowSeconds' })))
		expect(await owner.readContract({ ...target, functionName: 'isPriceValid' })).toBe(false)
		expect(await owner.readContract({ ...target, functionName: 'minimumToken1ReportAttoEth' })).toBe(unit + unit / 100n + 1n)
		expect(await owner.readContract({ ...target, functionName: 'minimumToken1ReportAttoEthForPrice', args: [unit] })).toBe(10_010_000_000_000_000_000n)
	})

	test('a pending smaller candidate cannot prevent currently secured growth or retirement', async () => {
		await fixture.prepare(1_000n * unit, 100n * unit)
		const owner = fixture.owner()
		const target = { abi: feedArtifact.abi, address: await feed() }
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit)
		const reportId = await getPendingReportId(owner, coordinator)
		await fixture.authorize(200n * unit)
		await fixture.deposit(unit)
		await writeContractAndWait(owner, () => owner.writeContract({ ...capital, functionName: 'setCommitment', args: [0n] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...capital, functionName: 'withdrawPrincipal', args: [1_001n * unit, owner.account.address] }))
		await fixture.base.mockWindow.advanceTime(481n)
		await openOracleSettle(owner, reportId)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [reportId] })).toBe(1n)
		// REP funding at request time also secures this collateral capacity; pending funding did not freeze growth.
		expect(await owner.readContract({ ...target, functionName: 'acceptedExposureLimitAttoEth' })).toBe(999n * unit)
	})

	test('delayed settlement cannot restart the security pool validity clock', async () => {
		await fixture.refreshPrice()
		const owner = fixture.owner()
		const shared = await feed()
		const target = { abi: feedArtifact.abi, address: shared }
		const acceptedAt = await owner.readContract({ ...target, functionName: 'lastSettlementTimestamp' })
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), 2n * unit)
		const reportId = await getPendingReportId(owner, coordinator)
		const report = await getOpenOracleReportStatus(owner, reportId)
		await fixture.base.mockWindow.setTime(report.reportTimestamp + 480n + 780n)
		await openOracleSettle(owner, reportId)
		expect(await owner.readContract({ ...target, functionName: 'reportOutcome', args: [reportId] })).toBe(2n)
		expect(await owner.readContract({ ...target, functionName: 'lastSettlementTimestamp' })).toBe(acceptedAt)
		expect(await owner.readContract({ ...target, functionName: 'isPriceValid' })).toBe(false)
	})

	test('a real oracle callback checkpoints 768 positions, 128 question histories and expired dual-token earnings within its gas budget', async () => {
		const owner = fixture.owner()
		const mock = fixture.base.mockWindow
		const universe = fixture.base.genesisUniverse
		await fixture.refreshPrice(fixture.base.questionId, unit + 127n)
		const settlement = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
		const book = await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'ledger' })
		const bookId = await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'bookIds', args: [universe] })
		const now = (await owner.getBlock()).timestamp
		const root = createWriteClient(mock, BigInt(fixture.securityPool))
		// Privileged setup creates a funded imported state through production APIs.
		// Only setup impersonates the authority; the measured report is fully native.
		await mock.impersonateAccount(fixture.securityPool)
		await mock.setBalance(fixture.securityPool, 1_000n * unit)
		const collateral = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'collateralToken' })
		await wrapWeth(root, 200n * unit)
		await approveToken(root, collateral, settlement)
		await approveToken(root, collateral, fixture.capitalLedger)
		await writeContractAndWait(root, () => root.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'beginForkImport' }))
		let backing = 0n
		let positionSetupGas = 0n
		for (let i = 0; i < 768; i++) {
			const rep = 2n * (unit + BigInt(i))
			const holder =
				i === 0
					? owner.account.address
					: getAddress(
							`0x${BigInt(10_000 + i)
								.toString(16)
								.padStart(40, '0')}`,
						)
			const position = { rep, commitment: unit, batch: BigInt(i % 3), remainingCommitment: 0n, retirementOrder: 0n }
			const hash = await writeContractAndWait(root, () => root.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'importChoice', args: [holder, position, 10_000n] }))
			positionSetupGas += (await root.waitForTransactionReceipt({ hash })).gasUsed
			backing += rep
		}
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: getRepTokenAddress(universe), functionName: 'transfer', args: [fixture.capitalLedger, backing] }))
		const bookAuthority = createWriteClient(mock, BigInt(settlement))
		await mock.impersonateAccount(settlement)
		await mock.setBalance(settlement, unit)
		for (let i = 0; i < 128; i++) {
			const pool = getAddress(
				`0x${BigInt(100_000 + i)
					.toString(16)
					.padStart(40, '0')}`,
			)
			const questionId = 1n << BigInt(i * 2)
			await writeContractAndWait(root, () => root.writeContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'registerQuestion', args: [pool, universe, questionId] }))
			// Services funds custody before minting; the authority mirrors that order here.
			await writeContractAndWait(root, () => root.writeContract({ abi: tokenArtifact.abi, address: collateral, functionName: 'transfer', args: [settlement, unit] }))
			await writeContractAndWait(bookAuthority, () => bookAuthority.writeContract({ abi: bookArtifact.abi, address: book, functionName: 'mint', args: [bookId, questionId, unit, now] }))
			if (i % 3 === 0) {
				await writeContractAndWait(bookAuthority, () => bookAuthority.writeContract({ abi: bookArtifact.abi, address: book, functionName: 'scheduleFinality', args: [bookId, questionId, now + 500n + (1n << BigInt(i % 47)), now, 0n] }))
			} else {
				await writeContractAndWait(bookAuthority, () => bookAuthority.writeContract({ abi: bookArtifact.abi, address: book, functionName: 'replaceFeeStream', args: [bookId, questionId, (1_000n + BigInt(i)) * 1_000_000_000n, now + 500n + (1n << BigInt(i % 47)), now] }))
			}
		}
		await writeContractAndWait(root, () => root.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'finishForkImport', args: [128n * unit] }))
		const validUntil = Number((await owner.getBlock()).timestamp + 1_000n)
		// Leave an older whole-tree observation above newer partial-range stamps.
		// Only the canonical feed delivers accepted prices, with its acceptance epoch and uncertainty.
		const canonicalFeed = await feed()
		const feedClient = createWriteClient(mock, BigInt(canonicalFeed))
		await mock.impersonateAccount(canonicalFeed)
		await mock.setBalance(canonicalFeed, unit)
		const epoch = await owner.readContract({ abi: feedArtifact.abi, address: canonicalFeed, functionName: 'acceptedEpoch' })
		const uncertainty = await owner.readContract({ abi: feedArtifact.abi, address: canonicalFeed, functionName: 'targetPriceErrorForDispute' })
		for (const price of [unit, unit + 127n]) await writeContractAndWait(feedClient, () => feedClient.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'acceptPrice', args: [price, validUntil, epoch, uncertainty] }))
		// A purchase pays its fee to the capital ledger before services asks the ledger to vest it.
		await writeContractAndWait(root, () => root.writeContract({ abi: tokenArtifact.abi, address: collateral, functionName: 'transfer', args: [fixture.capitalLedger, unit] }))
		const services = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
		await mock.impersonateAccount(services)
		await mock.setBalance(services, unit)
		const servicesClient = createWriteClient(mock, BigInt(services))
		await writeContractAndWait(servicesClient, () => servicesClient.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'fundVestedFees', args: [unit], value: 0n }))
		expect((await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'totals' }))[1]).toBe(768n * unit)
		expect((await owner.readContract({ abi: bookArtifact.abi, address: book, functionName: 'totals', args: [bookId] }))[0]).toBeGreaterThan(0n)
		// A sparse new expiry previously forced expensive cold expiry-tree writes.
		// The append-only schedule must preserve cheap shared recovery at this boundary.
		const sparseExpiry = (1n << 24n) + 1n
		await mock.setTime(sparseExpiry - 86_400n - 481n)
		const coordinator = fixture.poolFor(fixture.base.questionId).priceFeed
		await requestPriceWithValue(owner, coordinator, await getRequestPriceCostAttoEth(owner, coordinator), unit + 129n)
		const reportId = await getPendingReportId(owner, coordinator)
		const meta = await getOpenOracleReportMeta(owner, reportId)
		await mock.advanceTime(BigInt(meta.settlementTime) + 1n)
		const hash = await openOracleSettle(owner, reportId)
		const receipt = await owner.waitForTransactionReceipt({ hash })
		const shared = await feed()
		expect(await owner.readContract({ abi: feedArtifact.abi, address: shared, functionName: 'reportOutcome', args: [reportId] })).toBe(1n)
		expect(await owner.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'acceptedPrice' })).toBe(unit + 129n)
		const budget = await owner.readContract({ abi: feedArtifact.abi, address: shared, functionName: 'getSettlementCallbackGasLimit' })
		expect(receipt.gasUsed).toBeLessThan(budget)
		// Any capital transaction can resume the shared deferred budget outside
		// the oracle callback. This is one global insertion, not per-owner work.
		const resumeHash = await writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
		const resumeGas = (await owner.waitForTransactionReceipt({ hash: resumeHash })).gasUsed
		expect(resumeGas).toBeLessThan(1_600_000n)
		const claimHash = await writeContractAndWait(owner, () => owner.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'claimEarnings', args: [owner.account.address] }))
		const taggedOwnerClaimGas = (await owner.waitForTransactionReceipt({ hash: claimHash })).gasUsed
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ composedOracleSettlementGas: receipt.gasUsed, callbackGasBudget: budget, positionSetupGas, resumeGas, taggedOwnerClaimGas })
		// This full claim also checkpoints the live settlement book and fee clocks.
		// Each owner has one position, irrespective of the global owner and question count.
		expect(taggedOwnerClaimGas).toBeLessThan(1_600_000n)
	})

	test('a different security pool has its own price clock and cannot register into this namespace', async () => {
		await fixture.refreshPrice()
		const second = await fixture.deploySecurityPool()
		await fixture.register(fixture.base.questionId, second)
		const secondFeed = await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: second, functionName: 'priceFeed', args: [fixture.base.genesisUniverse] })
		expect(secondFeed).not.toBe(await feed())
		expect(await fixture.owner().readContract({ abi: feedArtifact.abi, address: secondFeed, functionName: 'lastPrice' })).toBe(0n)
		const factory = { abi: factoryArtifact.abi, address: getInfraContractAddresses().securityPoolFactory }
		// Both feeds clone the one shared implementation; each binds its own security pool.
		expect(await fixture.owner().readContract({ abi: feedArtifact.abi, address: secondFeed, functionName: 'securityPool' })).toBe(second)
		expect(await fixture.owner().readContract({ abi: feedArtifact.abi, address: await feed(), functionName: 'securityPool' })).toBe(fixture.securityPool)
		const implementation = getInfraContractAddresses().sharedPoolPriceFeedImplementation
		for (const address of [secondFeed, await feed()]) expect((await fixture.owner().getCode({ address }))?.slice(22, 62).toLowerCase()).toBe(implementation.slice(2).toLowerCase())
		await expect(fixture.other().writeContract({ ...factory, functionName: 'ensurePriceFeed', args: [fixture.other().account.address, fixture.base.genesisUniverse] })).rejects.toThrow('Security pool is not canonical')
		const ownNamespace = await fixture.other().readContract({ ...factory, functionName: 'sharedPriceFeeds', args: [fixture.other().account.address, fixture.base.genesisUniverse] })
		expect(ownNamespace).toBe(zeroAddress)
		expect(await fixture.owner().readContract({ ...factory, functionName: 'sharedPriceFeeds', args: [fixture.securityPool, fixture.base.genesisUniverse] })).toBe(await feed())
	})
})
