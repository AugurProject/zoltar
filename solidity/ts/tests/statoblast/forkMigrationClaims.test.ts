import { describe, expect, test } from 'bun:test'
import {
	statoblast_EscalationGame_EscalationGame as gameArtifact,
	statoblast_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_QuestionForker_QuestionForker as forkerArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
	statoblast_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	Zoltar_Zoltar as zoltarArtifact,
} from '../../types/contractArtifact'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { approveToken, getChildUniverseId, getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { useSecurityPoolFixture } from './securityPoolFixture'

describe('Security pool own-fork reporter claims', () => {
	const fixture = useSecurityPoolFixture()
	test.each([1, 2])('branch %s pays authenticated wallet claims after the migration deadline without a capital position', async outcome => {
		const owner = fixture.owner()
		const relayer = fixture.other()
		const universe = fixture.base.genesisUniverse
		const pool = fixture.poolFor(fixture.base.questionId).questionLedger
		const threshold = await owner.readContract({ abi: zoltarArtifact.abi, address: getZoltarAddress(), functionName: 'getNonDecisionThresholdAttoRep', args: [universe] })
		await approveToken(owner, getRepTokenAddress(universe), pool)
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		for (const side of [1, 2]) await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositWalletRepToEscalationGame', args: [side, threshold] }))
		const sourceGame = await owner.readContract({ abi: poolArtifact.abi, address: pool, functionName: 'escalationGame' })
		// The source game's first deposit on the winning branch's outcome, read there by the child.
		const claim = { originGame: sourceGame, depositIndex: 0n }
		const forker = { abi: forkerArtifact.abi, address: getInfraContractAddresses().questionForker }
		await writeContractAndWait(owner, () => owner.writeContract({ ...forker, functionName: 'forkZoltarWithOwnEscalationGame', args: [pool] }))
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'withdrawFromEscalationGame', args: [outcome, [0n]] })).rejects.toThrow()
		const controller = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'forkController' })
		await fixture.base.mockWindow.advanceTime(63n * 86_400n)
		const child = getChildUniverseId(universe, outcome)
		await writeContractAndWait(relayer, () => relayer.writeContract({ abi: coordinatorArtifact.abi, address: controller, functionName: 'startBranch', args: [universe, BigInt(outcome)] }))
		await writeContractAndWait(relayer, () => relayer.writeContract({ abi: coordinatorArtifact.abi, address: controller, functionName: 'finalizeBranch', args: [child] }))
		await writeContractAndWait(relayer, () => relayer.writeContract({ ...forker, functionName: 'prepareSecurityPoolQuestion', args: [pool, child] }))
		await writeContractAndWait(relayer, () => relayer.writeContract({ ...forker, functionName: 'materializeSecurityPoolQuestion', args: [pool, child] }))
		const childPool = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'getQuestionLedger', args: [fixture.base.questionId, child] })
		const game = await owner.readContract({ abi: poolArtifact.abi, address: childPool, functionName: 'escalationGame' })
		const reporters = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'reporterLedger', args: [child] })
		const backing = await owner.readContract({ abi: reporterArtifact.abi, address: reporters, functionName: 'balanceOfGame', args: [game] })
		expect(backing).toBeGreaterThan(threshold)
		expect(backing).toBeLessThan(2n * threshold)
		await fixture.base.mockWindow.advanceTime(100n * 86_400n)
		const childToken = getRepTokenAddress(child)
		const before = await getERC20Balance(owner, childToken, owner.account.address)
		const relayerBefore = await getERC20Balance(relayer, childToken, relayer.account.address)
		// A claim cannot redirect a deposit: a missing index or a game outside the lineage pays nobody.
		await expect(relayer.writeContract({ abi: poolArtifact.abi, address: childPool, functionName: 'withdrawForkedEscalationDeposits', args: [outcome, [{ ...claim, depositIndex: 1n }]] })).rejects.toThrow('Bad deposit index')
		await expect(relayer.writeContract({ abi: poolArtifact.abi, address: childPool, functionName: 'withdrawForkedEscalationDeposits', args: [outcome, [{ ...claim, originGame: game }]] })).rejects.toThrow('Not a carried game')
		await writeContractAndWait(relayer, () => relayer.writeContract({ abi: poolArtifact.abi, address: childPool, functionName: 'withdrawForkedEscalationDeposits', args: [outcome, [claim]] }))
		expect(await getERC20Balance(owner, childToken, owner.account.address)).toBe(before + backing)
		expect(await getERC20Balance(relayer, childToken, relayer.account.address)).toBe(relayerBefore)
		expect(await owner.readContract({ abi: reporterArtifact.abi, address: reporters, functionName: 'balanceOfGame', args: [game] })).toBe(0n)
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getFinalQuestionResolution' })).toBe(BigInt(outcome))
		await expect(relayer.writeContract({ abi: poolArtifact.abi, address: childPool, functionName: 'withdrawForkedEscalationDeposits', args: [outcome, [claim]] })).rejects.toThrow('Deposit settled')
	})
})
