import { deployStandaloneEscalationGame } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { describe, expect, test } from 'bun:test'
import { encodeDeployData } from '@zoltar/core-shared/evm/ethereum'
import { deployContract } from '../../testSupport/deployContract'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { approveToken, getERC20Balance, setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { ensureZoltarDeployed, getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { statoblast_EscalationGame_EscalationGame as gameArtifact, statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate as depositArtifact, test_statoblast_EscalationGameSecurityPoolClockHarness_EscalationGameSecurityPoolClockHarness as poolArtifact } from '../../types/contractArtifact'

/** Deploys Zoltar and a branch clock harness that activates at `activatedAt` with inherited time 1_000, wired to a fresh escalation game. */
async function deployClockHarness(ethereum: Parameters<typeof setupTestAccounts>[0], owner: ReturnType<typeof createWriteClient>, activatedAt: bigint) {
	await setupTestAccounts(ethereum)
	await ensureZoltarDeployed(owner)
	const pool = await deployContract(owner, encodeDeployData({ abi: poolArtifact.abi, bytecode: `0x${poolArtifact.evm.bytecode.object}`, args: [getZoltarAddress(), activatedAt, INHERITED_TIME] }))
	const deposits = await deployContract(owner, encodeDeployData({ abi: depositArtifact.abi, bytecode: `0x${depositArtifact.evm.bytecode.object}` }))
	const game = await deployStandaloneEscalationGame(owner, pool, getRepTokenAddress(0n), deposits)
	await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'setEscalationGame', args: [game] }))
	return { game, pool }
}

const INHERITED_TIME = 1_000n

describe('Statoblast: fixed security pool reporter clock', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	test('late materialization and inherited attrition balances cannot extend the fixed native response cutoff', async () => {
		const ethereum = getAnvilWindowEthereum()
		const owner = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const activatedAt = 1_000_000n
		const { game, pool } = await deployClockHarness(ethereum, owner, activatedAt)
		await approveToken(owner, getRepTokenAddress(0n), pool)
		await writeContractAndWait(owner, () =>
			owner.writeContract({
				abi: poolArtifact.abi,
				address: pool,
				functionName: 'stageStubCarry',
				args: [
					[0n, 0n, 0n],
					[1_000n, 1_000n, 1_000n],
				],
			}),
		)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: gameArtifact.abi, address: game, functionName: 'startFromFork', args: [1n, 1_000n, 1, false, pool] }))
		await ethereum.setTime(activatedAt + 5n * 86_400n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'resumeEscalationGameFromFork' }))
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'forkResumed' })).toBe(true)
		// The fork question is final from the branch's inherited time: a resume five days later cannot move its cutoff,
		// which reads as the second before activation.
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'finalAfter' })).toBe(INHERITED_TIME)
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getEscalationGameEndDate' })).toBe(activatedAt - 1n)
		expect(Number(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getFinalQuestionResolution' }))).toBe(1)
	})

	test('a wallet can report on an unrelated resumed central continuation', async () => {
		const ethereum = getAnvilWindowEthereum()
		const owner = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const activatedAt = 1_000_000n
		const { game, pool } = await deployClockHarness(ethereum, owner, activatedAt)
		// The source's activation delay was still pending at the fork: the curve starts a day after the branch activates.
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'setStandInStartTime', args: [INHERITED_TIME + 1n + 86_400n] }))
		await writeContractAndWait(owner, () => owner.writeContract({ abi: gameArtifact.abi, address: game, functionName: 'startFromFork', args: [1n, 1_000n, 3, false, pool] }))
		await ethereum.setTime(activatedAt + 10n)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'resumeEscalationGameFromFork' }))
		await approveToken(owner, getRepTokenAddress(0n), pool)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'depositOnOutcome', args: [owner.account.address, 1, 1n] }))
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'getOutcomeBalancesAttoRep' })).toEqual([0n, 1n, 0n])
		const custody = await owner.readContract({ abi: poolArtifact.abi, address: pool, functionName: 'reporters' })
		expect(await getERC20Balance(owner, getRepTokenAddress(0n), custody)).toBe(1n)
		await expect(owner.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'onQuestionFinalityChanged', args: [0] })).rejects.toThrow('Only test game')
	})
})
