import { getEscalationGameDeposits } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { getRepToken } from '../../testSupport/simulator/utils/contracts/questionLedger'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import assert from '../../testSupport/simulator/utils/assert'
import { encodeDeployData, encodeFunctionData, parseAbi, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { beforeEach, describe, test } from 'bun:test'
import { deployContract } from '../../testSupport/deployContract'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { getQuestionLedgersEscalationGame, getSettlementCollateralAttoEth } from '../../testSupport/simulator/utils/contracts/questionLedger'
import { approveToken, getERC20Balance, getETHBalance } from '../../testSupport/simulator/utils/utilities'
import {
	ReputationToken_ReputationToken,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_EscalationGame_EscalationGame,
	statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate,
	statoblast_QuestionLedger_QuestionLedger,
	statoblast_tokens_ShareToken_ShareToken,
} from '../../types/contractArtifact'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const assertRejectsWithoutStateChange = async <Snapshot>(readSnapshot: () => Promise<Snapshot>, execute: () => Promise<unknown>, expected: RegExp) => {
	const before = await readSnapshot()
	await assert.rejects(execute(), expected)
	assert.deepStrictEqual(await readSnapshot(), before)
}

describe('Statoblast: privileged authorization matrix', () => {
	const securityPool = useSecurityPoolFixture()
	const fixture = securityPool.base

	const repDeposit = 1_000n * unit
	let client: typeof fixture.client
	let mockWindow: typeof fixture.mockWindow
	let questionLedger: Address

	beforeEach(() => {
		client = fixture.client
		mockWindow = fixture.mockWindow
		questionLedger = securityPool.poolFor(fixture.questionId).questionLedger
	})

	test('REP supply selectors reject attackers without changing balances or supply', async () => {
		const attacker = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const reputationToken = await deployContract(
			client,
			encodeDeployData({
				abi: ReputationToken_ReputationToken.abi,
				bytecode: `0x${ReputationToken_ReputationToken.evm.bytecode.object}`,
				args: [client.account.address],
			}),
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: ReputationToken_ReputationToken.abi,
				address: reputationToken,
				functionName: 'initialize',
				args: [1n, 1_000n, 1n],
			}),
		)

		const readSnapshot = async () => ({
			attackerBalance: await getERC20Balance(client, reputationToken, attacker.account.address),
			ownerBalance: await getERC20Balance(client, reputationToken, client.account.address),
			theoreticalSupply: await client.readContract({
				abi: ReputationToken_ReputationToken.abi,
				address: reputationToken,
				functionName: 'getTotalTheoreticalSupply',
				args: [],
			}),
			totalSupply: await client.readContract({
				abi: ReputationToken_ReputationToken.abi,
				address: reputationToken,
				functionName: 'totalSupply',
				args: [],
			}),
		})
		const assertUnauthorizedUnchanged = async (execute: () => Promise<unknown>) => await assertRejectsWithoutStateChange(readSnapshot, execute, /ReputationToken caller must be the Zoltar contract/)

		await assertUnauthorizedUnchanged(() =>
			writeContractAndWait(attacker, () =>
				attacker.writeContract({
					abi: ReputationToken_ReputationToken.abi,
					address: reputationToken,
					functionName: 'initialize',
					args: [2n, 2_000n, 2n],
				}),
			),
		)
		await assertUnauthorizedUnchanged(() =>
			writeContractAndWait(attacker, () =>
				attacker.writeContract({
					abi: ReputationToken_ReputationToken.abi,
					address: reputationToken,
					functionName: 'mint',
					args: [attacker.account.address, 100n],
				}),
			),
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: ReputationToken_ReputationToken.abi,
				address: reputationToken,
				functionName: 'mint',
				args: [client.account.address, 500n],
			}),
		)
		await assertUnauthorizedUnchanged(() =>
			writeContractAndWait(attacker, () =>
				attacker.writeContract({
					abi: ReputationToken_ReputationToken.abi,
					address: reputationToken,
					functionName: 'burn',
					args: [client.account.address, 100n],
				}),
			),
		)
		await writeContractAndWait(client, () =>
			client.writeContract({
				abi: ReputationToken_ReputationToken.abi,
				address: reputationToken,
				functionName: 'burn',
				args: [client.account.address, 100n],
			}),
		)
		const finalSnapshot = await readSnapshot()
		assert.strictEqual(finalSnapshot.totalSupply, 400n)
		assert.strictEqual(finalSnapshot.theoreticalSupply, 900n)
		assert.strictEqual(finalSnapshot.ownerBalance, 400n)
		assert.strictEqual(finalSnapshot.attackerBalance, 0n)
	})

	const readPoolSnapshot = async () => ({
		collateral: await getSettlementCollateralAttoEth(client, questionLedger),
		eth: await getETHBalance(client, questionLedger),
		capitalRep: await getERC20Balance(client, await getRepToken(client, questionLedger), securityPool.capitalLedger),
		capital: await client.readContract({ abi: capitalArtifact.abi, address: securityPool.capitalLedger, functionName: 'totals' }),
		owner: await client.readContract({ abi: capitalArtifact.abi, address: securityPool.capitalLedger, functionName: 'ownerAccount', args: [client.account.address] }),
	})

	test('settlement initialization rejects attackers without changing capital', async () => {
		await securityPool.prepare()
		const attacker = securityPool.other()
		await assertRejectsWithoutStateChange(readPoolSnapshot, () => attacker.writeContract({ abi: statoblast_QuestionLedger_QuestionLedger.abi, address: questionLedger, functionName: 'initializeSettlement' }), /Only security pool/)
	})

	test('escalation accounting rejects direct callers without changing capital', async () => {
		await securityPool.prepare()
		const attacker = securityPool.other()
		for (const functionName of ['burnEscalationWinnerHaircut'] as const) {
			await assertRejectsWithoutStateChange(readPoolSnapshot, () => attacker.writeContract({ abi: statoblast_QuestionLedger_QuestionLedger.abi, address: questionLedger, functionName, args: [1n] }), /Only escalation game/)
		}
	})

	test('every forker-only pool mutation rejects direct callers without changing accounting', async () => {
		const attacker = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const poolAbi = statoblast_QuestionLedger_QuestionLedger.abi
		const readSnapshot = readPoolSnapshot
		const calls = [
			{ name: 'activateForkMode', data: encodeFunctionData({ abi: poolAbi, functionName: 'activateForkMode', args: [] }) },
			{ name: 'initializeForkedEscalationGame', data: encodeFunctionData({ abi: poolAbi, functionName: 'initializeForkedEscalationGame', args: [1n, 2n, 0n, QuestionOutcome.None, zeroAddress] }) },
			{ name: 'activate', data: encodeFunctionData({ abi: poolAbi, functionName: 'activate', args: [] }) },
			{ name: 'setSystemState', data: encodeFunctionData({ abi: poolAbi, functionName: 'setSystemState', args: [1] }) },
		]
		const before = await readSnapshot()
		for (const call of calls) {
			await assert.rejects(attacker.sendTransaction({ to: questionLedger, data: call.data }), /Only forker/, call.name)
			assert.deepStrictEqual(await readSnapshot(), before)
		}
	})

	test('only the security pool factory registers canonical ledgers on a share token, and only canonical ledgers mint or burn', async () => {
		await securityPool.prepare()
		const shareToken = securityPool.poolFor(fixture.questionId).shareToken
		const tokenAbi = statoblast_tokens_ShareToken_ShareToken.abi
		const childUniverse = fixture.genesisUniverse + 1n
		const canonicalLedger = (universeId: bigint) => client.readContract({ abi: tokenAbi, address: shareToken, functionName: 'canonicalQuestionLedgerByUniverse', args: [universeId] })
		assert.strictEqual(await client.readContract({ abi: tokenAbi, address: shareToken, functionName: 'securityPoolFactory' }), getInfraContractAddresses().securityPoolFactory)
		assert.strictEqual(await canonicalLedger(fixture.genesisUniverse), questionLedger)
		// Neither an outsider, the canonical ledger nor its security pool or forker can register another ledger.
		for (const caller of [TEST_ADDRESSES[1], BigInt(questionLedger), BigInt(securityPool.securityPool), BigInt(getInfraContractAddresses().questionForker)]) {
			const impersonated = createWriteClient(mockWindow, caller)
			for (const universeId of [fixture.genesisUniverse, childUniverse]) {
				await assert.rejects(impersonated.simulateContract({ abi: tokenAbi, address: shareToken, functionName: 'registerQuestionLedger', args: [universeId, impersonated.account.address] }), /ShareToken caller is not its security pool factory/)
			}
		}
		assert.strictEqual(await canonicalLedger(fixture.genesisUniverse), questionLedger)
		assert.strictEqual(await canonicalLedger(childUniverse), zeroAddress)
		const attacker = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const tokenId = (fixture.genesisUniverse << 8n) | 1n
		const supplyBefore = await client.readContract({ abi: tokenAbi, address: shareToken, functionName: 'totalSupply', args: [tokenId] })
		await assert.rejects(attacker.writeContract({ abi: tokenAbi, address: shareToken, functionName: 'mintCompleteSets', args: [fixture.genesisUniverse, attacker.account.address, 1n] }), /ShareToken caller is not authorized to mint complete sets/)
		await assert.rejects(attacker.writeContract({ abi: tokenAbi, address: shareToken, functionName: 'burnCompleteSets', args: [fixture.genesisUniverse, client.account.address, 1n] }), /ShareToken caller is not authorized to burn complete sets/)
		await assert.rejects(attacker.writeContract({ abi: tokenAbi, address: shareToken, functionName: 'burnTokenId', args: [tokenId, client.account.address] }), /ShareToken caller is not authorized to burn this token id/)
		assert.strictEqual(await client.readContract({ abi: tokenAbi, address: shareToken, functionName: 'totalSupply', args: [tokenId] }), supplyBefore)
	})

	test('pool-only escalation deposit and withdrawal selectors reject direct callers', async () => {
		const attacker = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		await mockWindow.setTime(fixture.questionData.endTime + 1n)
		await approveToken(client, await getRepToken(client, questionLedger), questionLedger)
		await writeContractAndWait(client, () => client.writeContract({ abi: statoblast_QuestionLedger_QuestionLedger.abi, address: questionLedger, functionName: 'depositWalletRepToEscalationGame', args: [QuestionOutcome.Yes, repDeposit / 10n] }))
		const escalationGame = await getQuestionLedgersEscalationGame(client, questionLedger)
		const deposits = await getEscalationGameDeposits(client, escalationGame, QuestionOutcome.Yes)
		assert.strictEqual(deposits.length, 1, 'authorized pool path should record one escalation deposit')
		const existingDeposit = deposits[0]
		if (existingDeposit === undefined) throw new Error('expected initial escalation deposit')
		const repToken = await getRepToken(client, questionLedger)

		const readSnapshot = async () => ({
			attackerEscrow: await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'disputeStakedRepByVaultAttoRep',
				args: [attacker.account.address],
			}),
			deposits: await getEscalationGameDeposits(client, escalationGame, QuestionOutcome.Yes),
			attackerRepBalance: await getERC20Balance(client, repToken, attacker.account.address),
			gameRepBalance: await getERC20Balance(client, repToken, escalationGame),
			ownerLocalUnresolved: await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'getLocalUnresolvedPrincipalByVaultAndOutcome',
				args: [client.account.address, QuestionOutcome.Yes],
			}),
			ownerEscrow: await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'disputeStakedRepByVaultAttoRep',
				args: [client.account.address],
			}),
			totalEscrow: await client.readContract({
				abi: statoblast_EscalationGame_EscalationGame.abi,
				address: escalationGame,
				functionName: 'totalDisputeStakedAttoRep',
				args: [],
			}),
		})
		const assertUnauthorizedUnchanged = async (execute: () => Promise<unknown>, expected: RegExp) => await assertRejectsWithoutStateChange(readSnapshot, execute, expected)

		await assertUnauthorizedUnchanged(
			() =>
				writeContractAndWait(attacker, () =>
					attacker.writeContract({
						abi: statoblast_EscalationGame_EscalationGame.abi,
						address: escalationGame,
						functionName: 'recordDepositFromQuestionLedger',
						args: [attacker.account.address, QuestionOutcome.Yes, 1n, 1n],
					}),
				),
			/Only question ledger/,
		)
		const internalDelegateCalls = [
			{
				name: 'recordDeposit',
				data: encodeFunctionData({
					abi: statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate.abi,
					functionName: 'recordDeposit',
					args: [attacker.account.address, QuestionOutcome.Yes, repDeposit, existingDeposit.cumulativeAmountAttoRep + repDeposit],
				}),
			},
			// Removed delegate entry points are unknown to the game, which has no fallback.
			{ name: 'consumeCarriedDeposit', data: encodeFunctionData({ abi: parseAbi(['function consumeCarriedDeposit(uint8,uint256,uint256)']), functionName: 'consumeCarriedDeposit', args: [QuestionOutcome.Yes, 1n, 1n] }) },
			{ name: 'creditExternalClaimOwners', data: encodeFunctionData({ abi: parseAbi(['function creditExternalClaimOwners(address,uint256,uint256)']), functionName: 'creditExternalClaimOwners', args: [attacker.account.address, 1n, 0n] }) },
			{ name: 'burnReporterRep', data: encodeFunctionData({ abi: parseAbi(['function burnReporterRep(uint256)']), functionName: 'burnReporterRep', args: [1n] }) },
		]
		for (const call of internalDelegateCalls) {
			await assertUnauthorizedUnchanged(() => attacker.sendTransaction({ to: escalationGame, data: call.data }), /revert/i)
		}
		await assertUnauthorizedUnchanged(
			() =>
				writeContractAndWait(attacker, () =>
					attacker.writeContract({
						abi: statoblast_EscalationGame_EscalationGame.abi,
						address: escalationGame,
						functionName: 'claimLocalDeposit',
						args: [0n, QuestionOutcome.Yes],
					}),
				),
			/Only question ledger/,
		)
	})
})
