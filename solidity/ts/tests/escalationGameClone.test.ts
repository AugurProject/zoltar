import { describe, expect, test } from 'bun:test'
import { encodeDeployData, getAddress, getCreateAddress, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { boundCloneRuntimeCode } from '@zoltar/statoblast-shared/statoblast/securityPool'
import {
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_escalation_EscalationGame_EscalationGame as gameArtifact,
	statoblast_factories_EscalationGameFactory_EscalationGameFactory as gameFactoryArtifact,
	test_statoblast_EscalationGameProofTestQuestionLedger_EscalationGameProofTestQuestionLedger as carrySourceArtifact,
} from '../types/contractArtifact'
import { createWriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { approveToken } from '../testSupport/simulator/utils/utilities'
import { getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { deployContract } from '../testSupport/deployContract'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// Every Escalation Game is a clone of one implementation, deployed and started by the first report (#1453: the first
// report used to deploy the full game close to the per-transaction gas cap).
describe('escalation game clones', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const YES = 1
	const pool = () => fixture.poolFor(fixture.base.questionId).questionLedger
	const factory = async () => ({ abi: gameFactoryArtifact.abi, address: await fixture.owner().readContract({ abi: poolArtifact.abi, address: pool(), functionName: 'escalationGameFactory' }) })
	const report = async () => {
		await approveToken(fixture.owner(), getRepTokenAddress(fixture.base.genesisUniverse), pool())
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: poolArtifact.abi, address: pool(), functionName: 'depositWalletRepToEscalationGame', args: [YES, 100n * unit] }))
	}

	test('the first report deploys and starts a clone bound to its ledger at the predicted address', async () => {
		const target = await factory()
		const implementation = await fixture.owner().readContract({ ...target, functionName: 'escalationGameImplementation' })
		// The factory's constructor creates the implementation, so the implementation trusts only that factory.
		expect(getAddress(implementation)).toBe(getCreateAddress({ from: target.address, nonce: 1n }))
		const predicted = await fixture.owner().readContract({ ...target, functionName: 'escalationGameAddress', args: [pool()] })
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await report()
		expect(await fixture.owner().readContract({ abi: poolArtifact.abi, address: pool(), functionName: 'escalationGame' })).toBe(predicted)
		const code = await fixture.owner().getCode({ address: predicted })
		const bindings = `0x${pool().slice(2).padStart(64, '0')}${getRepTokenAddress(fixture.base.genesisUniverse).slice(2).padStart(64, '0')}` as const
		expect(code?.toLowerCase()).toBe(boundCloneRuntimeCode(implementation, bindings).toLowerCase())
		expect(getAddress(await fixture.owner().readContract({ abi: gameArtifact.abi, address: predicted, functionName: 'questionLedger' }))).toBe(getAddress(pool()))
		expect(await fixture.owner().readContract({ abi: gameArtifact.abi, address: predicted, functionName: 'startTime' })).toBeGreaterThan(fixture.base.questionData.endTime)
		// The game is started at creation, so it is never reachable unstarted.
		expect(await fixture.owner().readContract({ abi: gameArtifact.abi, address: predicted, functionName: 'startBondAttoRep' })).toBeGreaterThan(0n)
	})

	test('the shared implementation can never be started or used', async () => {
		const target = await factory()
		const implementation = await fixture.owner().readContract({ ...target, functionName: 'escalationGameImplementation' })
		await expect(fixture.owner().readContract({ abi: gameArtifact.abi, address: implementation, functionName: 'questionLedger' })).rejects.toThrow('Module requires a clone')
		await expect(fixture.other().simulateContract({ abi: gameArtifact.abi, address: implementation, functionName: 'start', args: [1n, 2n] })).rejects.toThrow('Only owner')
		// Even its factory cannot start it: it has no bound question ledger.
		await fixture.base.mockWindow.impersonateAccount(target.address)
		await fixture.base.mockWindow.setBalance(target.address, unit)
		const asFactory = createWriteClient(fixture.base.mockWindow, BigInt(target.address))
		await expect(asFactory.simulateContract({ abi: gameArtifact.abi, address: implementation, functionName: 'start', args: [1n, 2n] })).rejects.toThrow('Module requires a clone')
	})

	test('each ledger gets at most one game, which only the factory starts, once', async () => {
		const owner = fixture.owner()
		const target = await factory()
		// Exercise the real security-pool-bound pool caller, rather than an unbound standalone harness.
		await fixture.base.mockWindow.impersonateAccount(pool())
		await fixture.base.mockWindow.setBalance(pool(), unit)
		const poolClient = createWriteClient(fixture.base.mockWindow, BigInt(pool()))
		// A stand-in source game exporting an empty carry, which the continuation installs as it starts.
		const source = await deployContract(owner, encodeDeployData({ abi: carrySourceArtifact.abi, bytecode: `0x${carrySourceArtifact.evm.bytecode.object}`, args: [getZoltarAddress(), fixture.base.genesisUniverse] }))
		await writeContractAndWait(poolClient, () => poolClient.writeContract({ ...target, functionName: 'deployEscalationGameFromFork', args: [unit, 2n * unit, 3, source] }))
		expect(getAddress(await owner.readContract({ abi: gameArtifact.abi, address: await owner.readContract({ ...target, functionName: 'escalationGameAddress', args: [pool()] }), functionName: 'sourceGame' }))).toBe(getAddress(source))
		const game = await owner.readContract({ ...target, functionName: 'escalationGameAddress', args: [pool()] })
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'startBondAttoRep' })).toBe(unit)
		// The ledger fixes the clone's CREATE2 address, so a second deployment of either kind fails.
		await expect(poolClient.simulateContract({ ...target, functionName: 'deployEscalationGameFromFork', args: [3n * unit, 4n * unit, 3, source] })).rejects.toThrow('Clone deployment failed')
		await expect(poolClient.simulateContract({ ...target, functionName: 'deployEscalationGame', args: [3n * unit, 4n * unit] })).rejects.toThrow('Clone deployment failed')
		// The game itself refuses a second start and any starter but its factory.
		await expect(fixture.other().simulateContract({ abi: gameArtifact.abi, address: game, functionName: 'start', args: [3n * unit, 4n * unit] })).rejects.toThrow('Only owner')
		await fixture.base.mockWindow.impersonateAccount(target.address)
		await fixture.base.mockWindow.setBalance(target.address, unit)
		const asFactory = createWriteClient(fixture.base.mockWindow, BigInt(target.address))
		await expect(asFactory.simulateContract({ abi: gameArtifact.abi, address: game, functionName: 'start', args: [3n * unit, 4n * unit] })).rejects.toThrow('Invalid game start')
		expect(await owner.readContract({ abi: gameArtifact.abi, address: game, functionName: 'startBondAttoRep' })).toBe(unit)
		expect(await owner.readContract({ abi: poolArtifact.abi, address: pool(), functionName: 'escalationGame' })).toBe(zeroAddress)
	})
})
