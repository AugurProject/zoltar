import { describe, expect, test } from 'bun:test'
import { type Address, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_questions_QuestionForker_QuestionForker as forkerArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_escalation_EscalationGame_EscalationGame as gameArtifact,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { approveToken, getChildUniverseId, getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { addRepToMigrationBalance, splitMigrationRep, forkUniverse, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion } from '../../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

describe('Statoblast: security pool reporting carry and atomic claims', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const sourcePool = () => fixture.poolFor(fixture.base.questionId).questionLedger
	const securityPool = () => ({ abi: securityPoolArtifact.abi, address: fixture.securityPool })
	const forker = () => ({ abi: forkerArtifact.abi, address: getInfraContractAddresses().questionForker })
	const gameFor = (pool: Address) => fixture.owner().readContract({ abi: poolArtifact.abi, address: pool, functionName: 'escalationGame' })
	const deposit = async (sender: WriteClient, pool: Address, outcome: number, amount: bigint, universe = fixture.base.genesisUniverse) => {
		await approveToken(sender, getRepTokenAddress(universe), pool)
		await writeContractAndWait(sender, () => sender.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [outcome, amount] }))
	}
	const prepareReports = async (differentOwners = false, losingAmount = 20n * unit) => {
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await deposit(fixture.owner(), sourcePool(), 1, 40n * unit)
		await deposit(differentOwners ? fixture.other() : fixture.owner(), sourcePool(), 1, 60n * unit)
		if (losingAmount > 0n) await deposit(fixture.other(), sourcePool(), 2, losingAmount)
		return gameFor(sourcePool())
	}
	const activate = async (source: Address, universe = fixture.base.genesisUniverse, outcome = 1, fundWallet = false) => {
		const owner = fixture.owner()
		const question = { ...fixture.base.questionData, title: `Reporting carry external fork ${universe}`, endTime: (await fixture.base.mockWindow.getTime()) - 1n }
		await createQuestion(owner, question, fixture.base.outcomes)
		await approveToken(owner, getRepTokenAddress(universe), getZoltarAddress())
		await forkUniverse(owner, universe, getQuestionId(question, fixture.base.outcomes))
		if (fundWallet) {
			await addRepToMigrationBalance(owner, universe, 1_000_000n * unit)
			await splitMigrationRep(owner, universe, 1_000_000n * unit, [BigInt(outcome)])
		}
		const controller = await owner.readContract({ ...securityPool(), functionName: 'forkController' })
		const branch = { abi: forkArtifact.abi, address: controller }
		const child = getChildUniverseId(universe, outcome)
		await fixture.base.mockWindow.setTime(await owner.readContract({ ...branch, functionName: 'getForkRecapitalizationDeadline', args: [universe] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...branch, functionName: 'startBranch', args: [universe, BigInt(outcome)] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...branch, functionName: 'finalizeBranch', args: [child] }))
		await writeContractAndWait(owner, () => owner.writeContract({ ...forker(), functionName: 'materialize', args: [source, child, true] }))
		const pool = await owner.readContract({ ...securityPool(), functionName: 'getQuestionLedger', args: [fixture.base.questionId, child] })
		return { pool, game: await gameFor(pool), universe: child }
	}
	const state = async (pool: Address, universe = fixture.base.genesisUniverse) => {
		const owner = fixture.owner()
		const game = await gameFor(pool)
		const ledger = await owner.readContract({ ...securityPool(), functionName: 'reporters' })
		return {
			game,
			wallets: await Promise.all([owner, fixture.other()].map(sender => getERC20Balance(owner, getRepTokenAddress(universe), sender.account.address))),
			escrow: game === zeroAddress ? 0n : await owner.readContract({ abi: reporterArtifact.abi, address: ledger, functionName: 'balanceOfGame', args: [game] }),
			custody: await getERC20Balance(owner, getRepTokenAddress(universe), ledger),
			carry: game === zeroAddress ? undefined : await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getCarryTotalsAttoRep' }),
			deposits: game === zeroAddress ? undefined : await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getDeposits', args: [1, 0n, 10n] }),
		}
	}
	const finalize = async (game: Address) => {
		const deadline = await fixture.owner().readContract({ abi: gameArtifact.abi, address: game, functionName: 'getEscalationGameEndDate' })
		await fixture.base.mockWindow.setTime(deadline + DAY)
	}
	const yesClaim = (originGame: Address, depositIndex: bigint) => ({ originGame, depositIndex })

	test('parent preview closes when an unrelated question forks the universe (#1411)', async () => {
		const owner = fixture.owner()
		const universe = fixture.base.genesisUniverse
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await deposit(owner, sourcePool(), 1, 40n * unit)
		const game = await gameFor(sourcePool())
		const preview = () => owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'previewDepositOnOutcome', args: [2, 20n * unit] })
		expect((await preview())[0]).toBe(20n * unit)
		const forkQuestion = { ...fixture.base.questionData, title: 'Unrelated fork closes report preview' }
		await createQuestion(owner, forkQuestion, fixture.base.outcomes)
		await approveToken(owner, getRepTokenAddress(universe), getZoltarAddress())
		await forkUniverse(owner, universe, getQuestionId(forkQuestion, fixture.base.outcomes))
		await expect(preview()).rejects.toThrow('Invalid deposit preview')
	})

	test('unfunded reporting rolls back game creation and central custody', async () => {
		const owner = fixture.owner()
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		const token = getRepTokenAddress(fixture.base.genesisUniverse)
		await approveToken(owner, token, sourcePool())
		const balance = await getERC20Balance(owner, token, owner.account.address)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: tokenArtifact.abi, address: token, functionName: 'transfer', args: [fixture.other().account.address, balance] }))
		const before = await state(sourcePool())
		expect(before.game).toBe(zeroAddress)
		expect(before.wallets[0]).toBe(0n)
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: sourcePool(), functionName: 'depositWalletRepToEscalationGame', args: [1, 10n * unit] })).rejects.toThrow('SafeERC20Ops token call reverted')
		expect(await state(sourcePool())).toEqual(before)
		await deposit(fixture.other(), sourcePool(), 1, 10n * unit)
		expect(await gameFor(sourcePool())).not.toBe(zeroAddress)
	})

	test('active claims and mixed-depositor local batches revert without consuming any deposit', async () => {
		const owner = fixture.owner()
		const game = await prepareReports(true)
		const beforeActive = await state(sourcePool())
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: sourcePool(), functionName: 'withdrawFromEscalationGame', args: [1, [0n]] })).rejects.toThrow('Question not final')
		expect(await state(sourcePool())).toEqual(beforeActive)
		await finalize(game)
		const before = await state(sourcePool())
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: sourcePool(), functionName: 'withdrawFromEscalationGame', args: [1, [0n, 1n]] })).rejects.toThrow('One depositor')
		expect(await state(sourcePool())).toEqual(before)
		for (const index of [0n, 1n]) await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: sourcePool(), functionName: 'withdrawFromEscalationGame', args: [1, [index]] }))
		const after = await state(sourcePool())
		expect(after.wallets[0]).toBe((before.wallets[0] ?? 0n) + 52n * unit)
		expect(after.wallets[1]).toBe((before.wallets[1] ?? 0n) + 60n * unit)
		expect(after.escrow).toBe(0n)
	})

	test.each([false, true])('a failed inherited batch restores prior claims, transfers, and custody (different owners: %s)', async differentOwners => {
		const owner = fixture.owner()
		const source = await prepareReports(differentOwners)
		const child = await activate(sourcePool())
		await finalize(child.game)
		const before = await state(child.pool, child.universe)
		const first = yesClaim(source, 0n)
		const second = yesClaim(source, 1n)
		// Source holds two Yes deposits, so index 2 names nothing.
		const bad = differentOwners ? second : yesClaim(source, 2n)
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: child.pool, functionName: 'withdrawForkedEscalationDeposits', args: [1, [first, bad]] })).rejects.toThrow(differentOwners ? 'One depositor' : 'Bad deposit index')
		expect(await state(child.pool, child.universe)).toEqual(before)
		for (const claim of [first, second]) await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: child.pool, functionName: 'withdrawForkedEscalationDeposits', args: [1, [claim]] }))
		const after = await state(child.pool, child.universe)
		expect(after.wallets[0]).toBe((before.wallets[0] ?? 0n) + (differentOwners ? 52n : 112n) * unit)
		expect(after.wallets[1]).toBe((before.wallets[1] ?? 0n) + (differentOwners ? 60n : 0n) * unit)
		expect(after.escrow).toBe(0n)
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: child.pool, functionName: 'withdrawForkedEscalationDeposits', args: [1, [first]] })).rejects.toThrow('Deposit settled')
	})

	test('an unresolved continuation accepts a funded opposing challenge during its response window', async () => {
		await prepareReports(false, 0n)
		const child = await activate(sourcePool(), fixture.base.genesisUniverse, 1, true)
		// The unrelated fork interrupted activation, so the child retains its zero-cost pending interval.
		expect(await fixture.owner().readContract({ abi: gameArtifact.abi, address: child.game, functionName: 'totalCostAttoRep' })).toBe(0n)
		expect(await fixture.owner().readContract({ abi: gameArtifact.abi, address: child.game, functionName: 'getQuestionResolution' })).toBe(3n)
		await deposit(fixture.owner(), child.pool, 2, 200n * unit, child.universe)
		const balances = await fixture.owner().readContract({ abi: gameArtifact.abi, address: child.game, functionName: 'getOutcomeBalancesAttoRep' })
		expect(balances[2]).toBe(200n * unit)
	})

	test('root and child-local reports survive a second unrelated fork and are read from the games that took them', async () => {
		const owner = fixture.owner()
		const source = await prepareReports()
		const child = await activate(sourcePool(), fixture.base.genesisUniverse, 1, true)
		await deposit(owner, child.pool, 1, 30n * unit, child.universe)
		const childTotals = await owner.readContract({ abi: gameArtifact.abi, address: child.game, functionName: 'getCarryTotalsAttoRep' })
		const grandchild = await activate(child.pool, child.universe)
		expect(await owner.readContract({ abi: gameArtifact.abi, address: grandchild.game, functionName: 'getCarryTotalsAttoRep' })).toEqual(childTotals)
		// Two root reports and one child-local report on Yes, still held by the games that took them.
		expect(childTotals[1]).toBe(130n * unit)
		expect(await owner.readContract({ abi: gameArtifact.abi, address: child.game, functionName: 'getDepositCount', args: [1] })).toBe(1n)
		await finalize(grandchild.game)
		const before = await state(grandchild.pool, grandchild.universe)
		for (const index of [0n, 1n]) await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: grandchild.pool, functionName: 'withdrawForkedEscalationDeposits', args: [1, [yesClaim(source, index)]] }))
		const local = yesClaim(child.game, 0n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: grandchild.pool, functionName: 'withdrawForkedEscalationDeposits', args: [1, [local]] }))
		const after = await state(grandchild.pool, grandchild.universe)
		expect(after.wallets[0]).toBe((before.wallets[0] ?? 0n) + 142n * unit)
		expect(after.escrow).toBe(0n)
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: grandchild.pool, functionName: 'withdrawForkedEscalationDeposits', args: [1, [local]] })).rejects.toThrow('Deposit settled')
	})
})
