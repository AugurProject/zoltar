import { describe, expect, test } from 'bun:test'
import { zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { statoblast_EscalationGame_EscalationGame as gameArtifact, test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as poolArtifact } from '../../types/contractArtifact'
import { useEscalationGameFixture } from './fixture'

describe('Escalation game: fork carry readiness', () => {
	const fixture = useEscalationGameFixture()

	test('a continuation cannot resume or take deposits before its carry is installed, and installs it once', async () => {
		const child = await fixture.deployEscalationGameWithProofPool()
		const { client, reportBond, nonDecisionThresholdAttoRep } = fixture
		await fixture.startEscalationFromFork(child.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, 0n)
		const zeros = [0n, 0n, 0n] as const
		const read = <T extends 'forkCarryInitialized' | 'isForkCarryFundingComplete' | 'sourceGame'>(functionName: T) => client.readContract({ abi: gameArtifact.abi, address: child.escalationGameAddress, functionName })
		await expect(client.simulateContract({ abi: gameArtifact.abi, address: child.escalationGameAddress, functionName: 'initializeForkCarry', args: [child.testQuestionLedgerAddress] })).rejects.toThrow('Only question ledger')
		expect(await read('forkCarryInitialized')).toBe(false)
		expect(await read('isForkCarryFundingComplete')).toBe(false)
		await expect(client.simulateContract({ abi: poolArtifact.abi, address: child.testQuestionLedgerAddress, functionName: 'resumeEscalationGameFromFork' })).rejects.toThrow('Fork carry underfunded')
		await expect(client.simulateContract({ abi: poolArtifact.abi, address: child.testQuestionLedgerAddress, functionName: 'depositOnOutcome', args: [client.account.address, QuestionOutcome.Yes, reportBond] })).rejects.toThrow('Invalid deposit preview')
		const hash = await fixture.initializeCarryViaTestQuestionLedger(child.testQuestionLedgerAddress, zeros)
		expect((await client.waitForTransactionReceipt({ hash })).gasUsed).toBeLessThan(1_000_000n)
		expect(await read('forkCarryInitialized')).toBe(true)
		expect(await read('sourceGame')).toBe(child.testQuestionLedgerAddress)
		expect(await read('isForkCarryFundingComplete')).toBe(true)
		await expect(fixture.initializeCarryViaTestQuestionLedger(child.testQuestionLedgerAddress, zeros)).rejects.toThrow('Carry initialized')
		await writeContractAndWait(client, () => client.writeContract({ abi: poolArtifact.abi, address: child.testQuestionLedgerAddress, functionName: 'resumeEscalationGameFromFork' }))
		expect(await client.readContract({ abi: gameArtifact.abi, address: child.escalationGameAddress, functionName: 'forkResumedAt' })).toBeGreaterThan(0n)
	})

	test('an ordinary game refuses a carry and a continuation refuses a missing or self source', async () => {
		const ordinary = await fixture.deployEscalationGameTestQuestionLedger()
		await expect(fixture.initializeCarryViaTestQuestionLedger(ordinary.testQuestionLedgerAddress, [0n, 0n, 0n])).rejects.toThrow('No fork mode')
		const child = await fixture.deployForkContinuationEscalationGame()
		const { client } = fixture
		// Only the test question ledger can install, so impersonating it is the only way to name a bad source.
		await fixture.mockWindow.impersonateAccount(child.testQuestionLedgerAddress)
		await fixture.mockWindow.setBalance(child.testQuestionLedgerAddress, 10n ** 18n)
		for (const source of [zeroAddress, child.escalationGameAddress]) {
			await expect(client.simulateContract({ account: child.testQuestionLedgerAddress, abi: gameArtifact.abi, address: child.escalationGameAddress, functionName: 'initializeForkCarry', args: [source] })).rejects.toThrow('Bad source game')
		}
	})

	test('carry completeness never substitutes for backing', async () => {
		const child = await fixture.deployEscalationGameWithProofPool()
		const { client, reportBond, nonDecisionThresholdAttoRep } = fixture
		await fixture.startEscalationFromFork(child.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, 0n, QuestionOutcome.None, reportBond)
		const zeros = [0n, 0n, 0n] as const
		const totals = [0n, reportBond, 0n] as const
		await fixture.initializeCarryWithResolutionBalancesViaTestQuestionLedger(child.testQuestionLedgerAddress, totals, zeros)
		expect(await client.readContract({ abi: gameArtifact.abi, address: child.escalationGameAddress, functionName: 'forkCarryInitialized' })).toBe(true)
		expect(await client.readContract({ abi: gameArtifact.abi, address: child.escalationGameAddress, functionName: 'isForkCarryFundingComplete' })).toBe(false)
		await expect(client.simulateContract({ abi: poolArtifact.abi, address: child.testQuestionLedgerAddress, functionName: 'resumeEscalationGameFromFork' })).rejects.toThrow('Fork carry underfunded')
		await fixture.fundEscalationGame(child.escalationGameAddress, reportBond)
		expect(await client.readContract({ abi: gameArtifact.abi, address: child.escalationGameAddress, functionName: 'isForkCarryFundingComplete' })).toBe(true)
		const fundedChild = await fixture.deployEscalationGameWithProofPool()
		await fixture.startEscalationFromFork(fundedChild.escalationGameAddress, reportBond, nonDecisionThresholdAttoRep, 0n, QuestionOutcome.None, reportBond)
		await fixture.initializeCarryViaTestQuestionLedger(fundedChild.testQuestionLedgerAddress, totals)
		expect(await client.readContract({ abi: gameArtifact.abi, address: fundedChild.escalationGameAddress, functionName: 'getDisputeBackingAttoRep' })).toBe(reportBond)
		expect(await client.readContract({ abi: gameArtifact.abi, address: fundedChild.escalationGameAddress, functionName: 'isForkCarryFundingComplete' })).toBe(true)
		expect(await getERC20Balance(client, getRepTokenAddress(0n), fundedChild.testQuestionLedgerAddress)).toBe(reportBond)
	})
})
