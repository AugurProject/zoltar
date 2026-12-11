import { DEFAULT_PROTOCOL_CONFIG } from '@zoltar/core-shared/deployment/protocolConfig'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { QuestionOutcome } from '../testSupport/simulator/types/types'
import { useSecurityPoolFixture } from './statoblast/securityPoolFixture'
import assert from '../testSupport/simulator/utils/assert'
import { addressString } from '../testSupport/simulator/utils/bigint'
import { createWriteClient, type WriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { GENESIS_REPUTATION_TOKEN, TEST_ADDRESSES, GENESIS_UNIVERSE } from '../testSupport/simulator/utils/constants'
import { getNonDecisionThresholdAttoRep } from '../testSupport/simulator/utils/contracts/escalationGame'
import { withdrawFromEscalationGame } from '../testSupport/simulator/utils/contracts/questionLedger'
import { addRepToMigrationBalance, forkUniverse, getRepTokenAddress, getTotalTheoreticalSupply, getZoltarAddress, getZoltarNonDecisionThreshold } from '../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion, makeQuestion } from '../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { approveToken, getERC20Balance, overrideGenesisTheoreticalSupply as overrideGenesisFixtureSupply } from '../testSupport/simulator/utils/utilities'
import {
	statoblast_escalation_EscalationGame_EscalationGame,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger,
	Zoltar_Zoltar,
} from '../types/contractArtifact'

const DAY = 86400n

describe('Escalation Game Fork Threshold Test', () => {
	const fixture = useSecurityPoolFixture()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient
	let questionEndDate: bigint
	let questionLedgerAddresses: {
		questionLedger: Address
		escalationGame: Address
		priceFeed: Address
	}
	let questionId: bigint

	const overrideGenesisTheoreticalSupply = async (totalSupply: bigint) => {
		await overrideGenesisFixtureSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), totalSupply)
	}

	beforeEach(async () => {
		mockWindow = fixture.base.mockWindow
		client = fixture.owner()
		questionId = fixture.base.questionId
		questionEndDate = fixture.base.questionData.endTime
		questionLedgerAddresses = fixture.poolFor(questionId)
		await approveToken(client, getRepTokenAddress(GENESIS_UNIVERSE), questionLedgerAddresses.questionLedger)
	})
	const depositToEscalationGame = (sender: WriteClient, pool: Address, outcome: QuestionOutcome, amount: bigint) =>
		writeContractAndWait(sender, () => sender.writeContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [outcome, amount] }))
	const reporterBalance = async () => {
		const ledger = await client.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'reporters' })
		return client.readContract({ abi: reporterArtifact.abi, address: ledger, functionName: 'balanceOfGame', args: [questionLedgerAddresses.escalationGame] })
	}
	const capitalBalance = (owner = client.account.address) => client.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'ownerCollateral', args: [owner] })

	test('a fork threshold that falls while the game is open does not scale the winning payout', async () => {
		const depositAmount = 100n * 10n ** 18n
		await mockWindow.setTime(questionEndDate + 1n)
		// The first deposit deploys the game and fixes its non-decision threshold from the healthy supply.
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, depositAmount / 2n)
		const escalationThreshold = await getNonDecisionThresholdAttoRep(client, questionLedgerAddresses.escalationGame)
		const initialTotalSupply = await getTotalTheoreticalSupply(client, getRepTokenAddress(GENESIS_UNIVERSE))
		assert.ok(initialTotalSupply / DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor > escalationThreshold, 'initial fork threshold must be greater than escalation threshold')
		const newTotalSupply = initialTotalSupply / 10n
		await overrideGenesisTheoreticalSupply(newTotalSupply)
		assert.ok(newTotalSupply / DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor < escalationThreshold, 'actual fork threshold should be lower after override')
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, depositAmount / 2n)
		await mockWindow.advanceTime(10n * DAY)

		const repBefore = await capitalBalance()
		const walletRepBefore = await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)
		const beforeClaims = await mockWindow.anvilSnapshot()
		await withdrawFromEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, [0n, 1n])
		const afterClaims = async () => ({
			wallet: await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address),
			reporterEscrow: await reporterBalance(),
			providerCapital: await capitalBalance(),
		})
		const batched = await afterClaims()
		await mockWindow.anvilRevert(beforeClaims)
		for (const index of [1n, 0n]) await withdrawFromEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, [index])
		assert.deepStrictEqual(await afterClaims(), batched, 'partitioning and reversing the claims must preserve payouts, reporter escrow and provider capital')
		assert.deepStrictEqual(await capitalBalance(), repBefore, 'reporter settlement must not create underwriting collateral')
		assert.strictEqual((await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)) - walletRepBefore, depositAmount, 'a single-sided winner should receive its full principal however low the fork threshold falls')
	})

	test('supply changes before or after the last deposit never change the ordinary payout', async () => {
		const depositAmount = 100n * 10n ** 18n
		await mockWindow.setTime(questionEndDate + 1n)
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, depositAmount / 2n)
		const initialSupply = await getTotalTheoreticalSupply(client, getRepTokenAddress(GENESIS_UNIVERSE))
		await overrideGenesisTheoreticalSupply(initialSupply / 10n)
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, depositAmount / 2n)
		await overrideGenesisTheoreticalSupply(initialSupply)
		await mockWindow.advanceTime(10n * DAY)
		const before = await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)
		await withdrawFromEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, [0n])
		await overrideGenesisTheoreticalSupply(initialSupply / 20n)
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_escalation_EscalationGame_EscalationGame.abi, address: questionLedgerAddresses.escalationGame, functionName: 'settleOrdinaryGame' }))
		assert.strictEqual(await reporterBalance(), depositAmount / 2n, 'the reserve should cover precisely the remaining claim')
		await withdrawFromEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, [1n])
		assert.strictEqual((await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)) - before, depositAmount, 'supply changes must neither enlarge nor shrink the payout')
		assert.strictEqual(await reporterBalance(), 0n)
	})

	test('late unrelated fork migration cannot reprice a finalized winning deposit or create sweepable residual', async () => {
		const depositAmount = 10_000n * 10n ** 18n
		const firstDeposit = (depositAmount * 3n) / 10n
		const secondDeposit = depositAmount - firstDeposit
		const attacker = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		await fixture.deposit(depositAmount, attacker)

		await mockWindow.setTime(questionEndDate + 1n)
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, firstDeposit)
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, secondDeposit)
		const configuredThreshold = await getNonDecisionThresholdAttoRep(client, questionLedgerAddresses.escalationGame)
		await mockWindow.advanceTime(10n * DAY)
		const victimWalletBeforeFirstSettlement = await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)
		await withdrawFromEscalationGame(attacker, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, [0n])
		const victimWalletAfterFirstSettlement = await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)
		assert.strictEqual(victimWalletAfterFirstSettlement - victimWalletBeforeFirstSettlement, firstDeposit, 'a finalized winner settled before the unrelated fork must receive its frozen principal')

		const forkInitiator = createWriteClient(mockWindow, TEST_ADDRESSES[5])
		const forkQuestionEnd = (await mockWindow.getTime()) + DAY
		const forkQuestionData = makeQuestion('Late unrelated finalized-game fork', forkQuestionEnd)
		const forkQuestionId = getQuestionId(forkQuestionData, ['Yes', 'No'])
		await createQuestion(forkInitiator, forkQuestionData, ['Yes', 'No'])
		await mockWindow.setTime(forkQuestionEnd + 1n)
		await approveToken(forkInitiator, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		await forkUniverse(forkInitiator, GENESIS_UNIVERSE, forkQuestionId)

		for (let accountIndex = 1; accountIndex < TEST_ADDRESSES.length; accountIndex++) {
			const migratorAddress = TEST_ADDRESSES[accountIndex]
			if (migratorAddress === undefined) throw new Error(`Missing migration test account ${accountIndex}`)
			const migrator = createWriteClient(mockWindow, migratorAddress)
			const migratorBalance = await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address)
			if (migratorBalance === 0n) continue
			await approveToken(migrator, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
			await addRepToMigrationBalance(migrator, GENESIS_UNIVERSE, migratorBalance)
		}

		const reducedForkThreshold = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			address: getZoltarAddress(),
			functionName: 'getForkThresholdAttoRep',
			args: [GENESIS_UNIVERSE],
		})
		assert.ok(reducedForkThreshold < configuredThreshold, 'real post-fork migration should reduce the live threshold below the finalized game threshold')

		const victimWalletBeforeSecondSettlement = await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)
		await withdrawFromEscalationGame(attacker, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, [1n])
		const victimWalletAfterSecondSettlement = await getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), client.account.address)
		assert.strictEqual(victimWalletAfterSecondSettlement - victimWalletBeforeSecondSettlement, secondDeposit, 'a remaining finalized winner settled after unrelated migration must receive the same frozen principal')
		assert.strictEqual(await reporterBalance(), 0n, 'late migration must not leave confiscated winner principal in the escalation game')
		await assert.rejects(
			client.writeContract({
				abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
				address: questionLedgerAddresses.escalationGame,
				functionName: 'sweepResidualRepToQuestionLedger',
			}),
			/No sweepable REP/,
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: statoblast_escalation_EscalationGame_EscalationGame.abi,
				address: questionLedgerAddresses.escalationGame,
				functionName: 'settleOrdinaryGame',
			}),
		)
		assert.strictEqual(await reporterBalance(), 0n, 'idempotent settlement must not invent residual after every winner claims')

		const attackerWalletBefore = await getERC20Balance(attacker, addressString(GENESIS_REPUTATION_TOKEN), attacker.account.address)
		await writeContractAndWait(attacker, () => attacker.writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'withdrawPrincipal', args: [depositAmount, attacker.account.address] }))
		const attackerWalletAfter = await getERC20Balance(attacker, addressString(GENESIS_REPUTATION_TOKEN), attacker.account.address)
		assert.strictEqual(attackerWalletAfter - attackerWalletBefore, depositAmount, 'idle underwriting principal must remain separate from reporter payouts')
	})

	test('deploys the escalation game with the tracked Zoltar fork threshold instead of the token supply', async () => {
		const depositAmount = 100n * 10n ** 18n
		const repToken = getRepTokenAddress(GENESIS_UNIVERSE)
		const initialTotalSupply = await getTotalTheoreticalSupply(client, repToken)
		const approximateForkThreshold = initialTotalSupply / 10n / DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor
		const oddForkThreshold = approximateForkThreshold % 2n === 0n ? approximateForkThreshold + 1n : approximateForkThreshold
		const overriddenTotalSupply = oddForkThreshold * DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor
		const expectedThreshold = (oddForkThreshold + 1n) / 2n

		await overrideGenesisTheoreticalSupply(overriddenTotalSupply)

		await mockWindow.setTime(questionEndDate + 1n)
		await depositToEscalationGame(client, questionLedgerAddresses.questionLedger, QuestionOutcome.Yes, depositAmount)

		assert.strictEqual(
			await client.readContract({
				abi: statoblast_questions_QuestionLedger_QuestionLedger.abi,
				address: questionLedgerAddresses.questionLedger,
				functionName: 'initialEscalationGameDepositAttoRep',
				args: [],
			}),
			initialTotalSupply / 10_000_000n,
			'initial escalation deposit should apply the theoretical-supply floor',
		)
		assert.strictEqual(await getNonDecisionThresholdAttoRep(client, questionLedgerAddresses.escalationGame), expectedThreshold, 'escalation threshold should follow Zoltar tracked supply')
	})

	test('derives newly registered question parameters from live supply after multiple burns', async () => {
		const initialSupply = await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [GENESIS_UNIVERSE] })
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		let expectedLiveSupply = initialSupply
		for (const burnAmount of [initialSupply / 20n, initialSupply / 25n]) {
			await writeContractAndWait(client, () => client.writeContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'burnRep', args: [GENESIS_UNIVERSE, burnAmount] }))
			expectedLiveSupply -= burnAmount
			assert.strictEqual(await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [GENESIS_UNIVERSE] }), expectedLiveSupply, 'each burn must reduce the authoritative live universe supply exactly once')
		}
		const liveSupply = await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [GENESIS_UNIVERSE] })
		assert.strictEqual(liveSupply, expectedLiveSupply, 'the deployed pool must observe the complete burn sequence')
		const nextQuestionData = makeQuestion('Pool after multiple genesis REP burns', questionEndDate + DAY)
		const nextOutcomes = ['Yes', 'No']
		const nextQuestionId = getQuestionId(nextQuestionData, nextOutcomes)
		await createQuestion(client, nextQuestionData, nextOutcomes)
		await fixture.register(nextQuestionId)
		const nextPool = fixture.poolFor(nextQuestionId).questionLedger
		const expectedInitialDeposit = liveSupply / 10_000_000n < 10n ** 18n ? 10n ** 18n : liveSupply / 10_000_000n

		assert.strictEqual(await client.readContract({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, address: nextPool, functionName: 'initialEscalationGameDepositAttoRep' }), expectedInitialDeposit, 'initial escalation deposit should use live Zoltar supply')
	})

	test.each([
		{ name: 'even', forkThresholdAttoRep: 100n },
		{ name: 'odd', forkThresholdAttoRep: 101n },
	])('uses ceiling-half non-decision funding boundaries for an $name fork threshold', async ({ forkThresholdAttoRep }) => {
		const overriddenTotalSupply = forkThresholdAttoRep * DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor
		await overrideGenesisTheoreticalSupply(overriddenTotalSupply)

		const nonDecisionThresholdAttoRep = await getZoltarNonDecisionThreshold(client, GENESIS_UNIVERSE)
		const expectedThreshold = (forkThresholdAttoRep + 1n) / 2n
		const twoOutcomeTotal = 2n * nonDecisionThresholdAttoRep

		assert.strictEqual(nonDecisionThresholdAttoRep, expectedThreshold, 'non-decision should use ceiling division by two')
		assert.ok(twoOutcomeTotal >= forkThresholdAttoRep, 'two threshold outcomes must always fund the fork threshold')
		assert.ok(2n * (nonDecisionThresholdAttoRep - 1n) < forkThresholdAttoRep, 'one attoREP less on both outcomes must remain below fork funding')
		assert.strictEqual(forkThresholdAttoRep - 1n >= twoOutcomeTotal, false, 'F - 1 total REP must never fund two threshold outcomes')
		assert.strictEqual(forkThresholdAttoRep >= twoOutcomeTotal, forkThresholdAttoRep % 2n === 0n, 'exactly F total REP funds two threshold outcomes only when F is even')
		assert.strictEqual(forkThresholdAttoRep + 1n >= twoOutcomeTotal, true, 'F + 1 total REP must fund two threshold outcomes')
	})
})
