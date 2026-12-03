import { describe, expect, test } from 'bun:test'
import { decodeEventLog, encodeDeployData } from '@zoltar/core-shared/evm/ethereum'
import { buildSecurityPoolDeploymentRequest, buildSecurityPoolPrepareNextRequest, securityPoolAddressFromDeploymentLogs } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { DEFAULT_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS } from '@zoltar/statoblast-shared/initialReport/oracleInitialReport'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import {
	Zoltar_Zoltar as zoltarArtifact,
	ZoltarQuestionData_ZoltarQuestionData as questionArtifact,
	GenesisReputationToken_GenesisReputationToken as repArtifact,
	statoblast_WETH9_WETH9 as wethArtifact,
	statoblast_SecurityPoolOpenAdmissionPolicy_SecurityPoolOpenAdmissionPolicy as policyArtifact,
	statoblast_SecurityPool_SecurityPool as poolArtifact,
	statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
} from '../../../../solidity/ts/types/contractArtifact'
import { createWriteClient, writeContractAndWait } from '../../../../solidity/ts/testSupport/simulator/utils/clients'
import { approveToken } from '../../../../solidity/ts/testSupport/simulator/utils/utilities'
import { getOpenOracleReportMeta, getOpenOracleReportStatus, openOracleSettle } from '../../../../solidity/ts/testSupport/simulator/utils/contracts/statoblast'
import { makeQuestion } from '../../../../solidity/ts/testSupport/simulator/utils/contracts/zoltarQuestionData'
import { deployContract } from '../../../../solidity/ts/testSupport/deployContract'
import { useIsolatedAnvilNode } from '../../../../solidity/ts/testSupport/simulator/useIsolatedAnvilNode'
import { DAY, MAX_UINT256, STATOBLAST_SECURITY_MULTIPLIER_BPS } from '../../../../solidity/ts/testSupport/simulator/utils/constants'
import { maximumQuestionHorizonSeconds, securityPoolEconomics, unit } from '../../../../solidity/ts/tests/statoblast/securityPoolFixture'
import { MAINNET_NETWORK_PROFILE, type NetworkProfile } from '../../../../ui/coreShared/ts/wallet/networkProfile'
import { getDeploymentSteps } from '../../../../ui/statoblastShared/ts/protocol/deployment'
import { getInfraContractAddresses } from '../../../../ui/statoblastShared/ts/protocol/deploymentHelpers'

describe('INV-12 canonical execution', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()

	test('first recovery funds the whole neutral basket after one ordinary choice', async () => {
		const chain = getAnvilWindowEthereum()
		// The first two funded accounts of the isolated Anvil genesis.
		const chosen = createWriteClient(chain, 0xf39fd6e51aad88f6f4ce6ab8827279cfffb92266n)
		const unchosen = createWriteClient(chain, 0x70997970c51812dc3a010c7d01b50e0d17dc79c8n)
		const source = 0n
		const genesisRep = await deployContract(
			chosen,
			encodeDeployData({
				abi: repArtifact.abi,
				bytecode: `0x${repArtifact.evm.bytecode.object}`,
				args: [
					[chosen.account.address, unchosen.account.address],
					[5_500_000n * unit, 5_500_000n * unit],
				],
			}),
		)
		const collateral = await deployContract(chosen, encodeDeployData({ abi: wethArtifact.abi, bytecode: `0x${wethArtifact.evm.bytecode.object}`, args: [] }))
		const profile: NetworkProfile = { ...MAINNET_NETWORK_PROFILE, id: 'simulation', genesisRepTokenAddress: genesisRep, wethAddress: collateral }
		for (const step of getDeploymentSteps(profile)) {
			await writeContractAndWait(chosen, () => step.deploy(chosen))
			expect(await chosen.getCode({ address: step.address })).toMatch(/^0x[0-9a-f]+$/i)
		}
		const infra = getInfraContractAddresses(profile)
		const policy = await deployContract(chosen, encodeDeployData({ abi: policyArtifact.abi, bytecode: `0x${policyArtifact.evm.bytecode.object}`, args: [] }))
		const request = buildSecurityPoolDeploymentRequest({
			owner: chosen.account.address,
			factory: infra.securityPoolFactory,
			origin: {
				collateralToken: collateral,
				minimumReportCollateral: 10n ** 16n,
				universeId: source,
				securityMultiplierBps: STATOBLAST_SECURITY_MULTIPLIER_BPS,
				reportPriorityFeeAttoEthPerGas: DEFAULT_ORACLE_INITIAL_REPORT_PRIORITY_FEE_ATTO_ETH_PER_GAS,
			},
			maximumQuestionHorizonSeconds,
			questionAdmissionPolicy: policy,
			economics: { ...securityPoolEconomics, annualFeeBps: 0n, minimumPurchaseFeeAttoEth: 0n },
			creationCode: `0x${poolArtifact.evm.bytecode.object}`,
		})
		const deployment = await writeContractAndWait(chosen, () => chosen.sendTransaction({ ...request, gas: 16_777_216n }))
		const securityPool = securityPoolAddressFromDeploymentLogs((await chosen.getTransactionReceipt({ hash: deployment })).logs, infra.securityPoolFactory)
		const pool = { abi: poolArtifact.abi, address: securityPool }
		for (let stage = 0; stage < 4; stage++) {
			await writeContractAndWait(chosen, () => chosen.sendTransaction({ ...buildSecurityPoolPrepareNextRequest({ caller: chosen.account.address, securityPool }), gas: 16_777_216n }))
		}
		const outcomes = ['Yes', 'No']
		const question = makeQuestion('INV-12 live recovery right', (await chain.getTime()) + 365n * DAY)
		const forkQuestion = makeQuestion('INV-12 fork trigger', (await chain.getTime()) - 1n)
		const questionId = getQuestionId(question, outcomes)
		const forkQuestionId = getQuestionId(forkQuestion, outcomes)
		for (const data of [question, forkQuestion]) {
			await writeContractAndWait(chosen, () => chosen.writeContract({ abi: questionArtifact.abi, address: infra.zoltarQuestionData, functionName: 'createQuestion', args: [data, outcomes] }))
		}
		await writeContractAndWait(chosen, () => chosen.writeContract({ ...pool, functionName: 'addQuestion', args: [questionId] }))
		const capital = { abi: capitalArtifact.abi, address: await chosen.readContract({ ...pool, functionName: 'capitalLedger', args: [source] }) }
		const zoltar = { abi: zoltarArtifact.abi, address: infra.zoltar }
		const weth = { abi: wethArtifact.abi, address: collateral }
		const feed = { abi: feedArtifact.abi, address: await chosen.readContract({ ...pool, functionName: 'priceFeed', args: [source] }) }

		for (const [client, funding] of [
			[chosen, 100n * unit],
			[unchosen, 10n * unit],
		] as const) {
			await writeContractAndWait(client, () => client.writeContract({ ...weth, functionName: 'deposit', value: funding }))
			await approveToken(client, genesisRep, capital.address)
			await writeContractAndWait(client, () => client.writeContract({ ...capital, functionName: 'deposit', args: [1_000n * unit] }))
		}
		await approveToken(chosen, collateral, feed.address)
		await approveToken(chosen, genesisRep, feed.address)
		const reportBounty = await chosen.readContract({ ...feed, functionName: 'getRequestPriceCostAttoEth' })
		await writeContractAndWait(chosen, () => chosen.writeContract({ ...feed, functionName: 'requestSecurityPoolPrice', args: [unit, 100n * unit, reportBounty], value: reportBounty, gas: 16_777_216n }))
		const reportId = await chosen.readContract({ ...feed, functionName: 'pendingReportId' })
		expect(reportId).toBeGreaterThan(0n)
		const reportMeta = await getOpenOracleReportMeta(chosen, reportId)
		const report = await getOpenOracleReportStatus(chosen, reportId)
		expect(report.currentAmount1).toBe(100n * unit)
		expect(report.currentAmount2).toBe(100n * unit)
		await chain.advanceTime(reportMeta.settlementTime + 1n)
		await openOracleSettle(chosen, reportId)
		for (const client of [chosen, unchosen]) {
			await writeContractAndWait(client, () => client.writeContract({ ...capital, functionName: 'setCommitment', args: [200n * unit] }))
		}
		await approveToken(unchosen, collateral, await chosen.readContract({ ...pool, functionName: 'services' }))
		await writeContractAndWait(unchosen, () => unchosen.writeContract({ ...pool, functionName: 'createCompleteSet', args: [source, questionId, 10n * unit, unchosen.account.address, 10n * unit, 0n], value: 0n }))

		const price = await chosen.readContract({ ...capital, functionName: 'conservativePrice' })
		const reportedPrice = await chosen.readContract({ ...feed, functionName: 'lastPrice' })
		expect(reportedPrice).toBe(unit)
		expect(price).toBe(1_052_631_578_947_368_422n)
		expect(await chosen.readContract({ ...capital, functionName: 'isPriceValid' })).toBe(true)
		const commitmentOf = async (client: typeof chosen) => (await chosen.readContract({ ...capital, functionName: 'ownerCollateral', args: [client.account.address] }))[1]
		expect(await commitmentOf(chosen)).toBe(200n * unit)
		expect(await commitmentOf(unchosen)).toBe(200n * unit)
		await approveToken(chosen, genesisRep, zoltar.address)
		const forkThreshold = await chosen.readContract({ ...zoltar, functionName: 'getForkThresholdAttoRep', args: [source] })
		await writeContractAndWait(chosen, () => chosen.writeContract({ ...zoltar, functionName: 'forkUniverse', args: [source, forkQuestionId, MAX_UINT256], gas: 1_000_000n }))
		const address = await chosen.readContract({ abi: poolArtifact.abi, address: securityPool, functionName: 'forkController' })
		const coordinator = { abi: forkArtifact.abi, address }
		const readFork = () => chosen.readContract({ ...coordinator, functionName: 'forks', args: [source] })
		const keyFor = (outcome: bigint) => chosen.readContract({ ...zoltar, functionName: 'getChildUniverseId', args: [source, outcome] })
		const keys = await Promise.all([keyFor(0n), keyFor(1n), keyFor(2n)])
		const readBranches = () => Promise.all(keys.map(key => chosen.readContract({ ...coordinator, functionName: 'branches', args: [key] })))
		const beforeChoice = await readFork()
		expect(beforeChoice).toMatchObject({ cash: 0n, commitment: 0n, assignedCash: 0n, neutralCash: 0n, frozen: false, recoveryFunded: false })
		expect((await readBranches()).map(branch => branch.chosenCommitment)).toEqual([0n, 0n, 0n])
		const choiceHash = await writeContractAndWait(chosen, () => chosen.writeContract({ ...coordinator, functionName: 'choose', args: [source, 1n], gas: 16_777_216n }))

		const deadline = await chosen.readContract({ ...zoltar, functionName: 'getForkChoiceDeadline', args: [source] })
		await chain.setTime(deadline)
		const before = await readFork()
		const branches = await readBranches()
		const residual = await commitmentOf(unchosen)
		const readChoice = (client: typeof chosen) => chosen.readContract({ ...coordinator, functionName: 'choices', args: [source, client.account.address] })
		expect(await readChoice(chosen)).toMatchObject({ outcome: 1n, recorded: true })
		expect(await readChoice(unchosen)).toMatchObject({ recorded: false })
		const exported = (client: typeof chosen) => chosen.readContract({ ...capital, functionName: 'exported', args: [client.account.address] })
		expect(await exported(chosen)).toBe(true)
		expect(await exported(unchosen)).toBe(false)
		const childCapital = await chosen.readContract({ abi: poolArtifact.abi, address: securityPool, functionName: 'capitalLedger', args: [keys[1]] })
		expect((await chosen.readContract({ ...capital, address: childCapital, functionName: 'ownerCollateral', args: [chosen.account.address] }))[1]).toBe(200n * unit)
		const recoveredShares = () => chosen.readContract({ ...coordinator, functionName: 'recoveredQuestionShares', args: [source, questionId] })
		expect(await recoveredShares()).toBe(0n)
		const recovery = { ...coordinator, functionName: 'recoverUnchosenCash' as const, args: [source, questionId, 10n * unit] as const }
		const balance = () => unchosen.readContract({ ...weth, functionName: 'balanceOf', args: [unchosen.account.address] })
		const balanceBefore = await balance()
		const recoveryHash = await writeContractAndWait(unchosen, () => unchosen.writeContract(recovery))
		const recoveryReceipt = await unchosen.getTransactionReceipt({ hash: recoveryHash })
		expect(recoveryReceipt.status).toBe('success')
		expect(await recoveredShares()).toBe(10n * unit)
		const after = await readFork()
		const settlement = await chosen.readContract({ ...pool, functionName: 'settlement' })
		const transfers = recoveryReceipt.logs
			.filter(log => log.address.toLowerCase() === collateral.toLowerCase())
			.map(log => decodeEventLog({ abi: wethArtifact.abi, topics: log.topics, data: log.data }))
			.flatMap(event => (event.eventName === 'Transfer' ? [[event.args.src.toLowerCase(), event.args.dst.toLowerCase(), event.args.wad]] : []))
		expect(transfers).toEqual([
			[settlement.toLowerCase(), coordinator.address.toLowerCase(), after.neutralCash],
			[coordinator.address.toLowerCase(), unchosen.account.address.toLowerCase(), after.neutralCash],
		])
		const payout = (await balance()) - balanceBefore
		expect(payout).toBe(5n * unit)

		expect(before).toMatchObject({ cash: 10n * unit, commitment: 400n * unit, assignedCash: 5n * unit, neutralCash: 0n, frozen: true, recoveryFunded: false })
		expect(after).toMatchObject({ cash: before.cash, commitment: before.commitment, assignedCash: before.assignedCash, neutralCash: 5n * unit, recoveredUnits: before.units, frozen: true, recoveryFunded: true })
		expect(await readBranches()).toEqual(branches)
		expect(new Set(keys).size).toBe(3)
		expect(branches.map(branch => branch.chosenCommitment)).toEqual([0n, 200n * unit, 0n])
		expect(branches.map(branch => branch.parentCash)).toEqual([0n, 5n * unit, 0n])
		expect(branches.every(branch => !branch.started)).toBe(true)
		expect(residual).toBe(200n * unit)
		const residualAfter = await commitmentOf(unchosen)
		expect(residualAfter).toBe(residual)
		expect(await exported(unchosen)).toBe(false)
		expect(payout).toBe(after.neutralCash)
		const choiceReceipt = await chosen.getTransactionReceipt({ hash: choiceHash })
		const branchCommitments = branches.map(branch => branch.chosenCommitment)
		const branchCash = branches.map(branch => branch.parentCash)
		const observations = {
			source,
			cash: before.cash,
			commitment: before.commitment,
			assigned: before.assignedCash,
			neutralBefore: before.neutralCash,
			neutral: after.neutralCash,
			residual,
			residualAfter,
			fundedBefore: before.recoveryFunded,
			fundedAfter: after.recoveryFunded,
			keys,
			branchCommitments,
			branchCash,
			payout,
			deadline,
			choiceTime: (await chosen.getBlock({ blockNumber: choiceReceipt.blockNumber })).timestamp,
			recoveryTime: (await unchosen.getBlock({ blockNumber: recoveryReceipt.blockNumber })).timestamp,
			forkQuestionEnd: forkQuestion.endTime,
			questionEnd: question.endTime,
			questionId,
			forkQuestionId,
			forkThreshold,
			reportId,
			reportBounty,
			reportTimestamp: report.reportTimestamp,
			reportSettlementTime: reportMeta.settlementTime,
			reportAmount1: report.currentAmount1,
			reportAmount2: report.currentAmount2,
			reportedPrice,
			price,
		}
		console.log('INV12_OBSERVED ' + JSON.stringify(observations, (_, value: unknown) => (typeof value === 'bigint' ? value.toString() : value)))
	})
})
