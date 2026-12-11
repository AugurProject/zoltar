import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, encodeDeployData, getCreate2Address, keccak256, parseAbi, zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { QuestionOutcome } from '../testSupport/simulator/types/types'
import { DAY } from '../testSupport/simulator/utils/constants'
import { writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { deployContract } from '../testSupport/deployContract'
import { getInfraContractAddresses } from '../testSupport/simulator/utils/contracts/deployStatoblast'
import { depositOnOutcome, deployEscalationGame, getEscalationGameOutcomeState } from '../testSupport/simulator/utils/contracts/escalationGame'
import { getScalarOutcomeIndex } from '@zoltar/zoltar-shared/questions/scalarOutcome'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion, makeQuestion } from '../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { approveToken, contractExists, getChildUniverseId } from '../testSupport/simulator/utils/utilities'
import {
	statoblast_escalation_EscalationGame_EscalationGame as gameArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_questions_QuestionForker_QuestionForker as forkerArtifact,
	statoblast_factories_ShareTokenFactory_ShareTokenFactory as tokenFactoryArtifact,
	statoblast_tokens_ShareToken_ShareToken as shareTokenArtifact,
	test_statoblast_CompleteSetReentrantReceiver_CompleteSetReentrantReceiver as receiverArtifact,
} from '../types/contractArtifact'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'
import { settlementOf } from '../testSupport/securityPoolModules'

describe('security pool security regression coverage', () => {
	const fixture = useSecurityPoolFixture()
	const securityPool = () => ({ abi: securityPoolArtifact.abi, address: fixture.securityPool })
	const pool = () => ({ abi: poolArtifact.abi, address: fixture.poolFor(fixture.base.questionId).questionLedger })

	test('stale collateral prices close minting even within standing commitments', async () => {
		await fixture.prepare()
		const until = await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'priceValidUntil' })
		await fixture.base.mockWindow.setTime(until)
		expect(await fixture.owner().readContract({ ...(await settlementOf(fixture.owner(), securityPool().address)), functionName: 'availableMintCapacity', args: [fixture.base.genesisUniverse] })).toBe(0n)
		await expect(fixture.mint(unit)).rejects.toThrow('Purchase exceeds healthy capacity')
		expect(await fixture.owner().readContract({ ...pool(), functionName: 'shareTokenSupplyAttoShares' })).toBe(0n)
	})

	test.each([10n, 30n])('funded receiver reentrancy reaches the guard with %s ETH capacity', async capacity => {
		await fixture.prepare(1_000n * unit, capacity * unit)
		const receiver = await deployContract(fixture.owner(), encodeDeployData({ abi: receiverArtifact.abi, bytecode: `0x${receiverArtifact.evm.bytecode.object}`, args: [fixture.securityPool, fixture.base.genesisUniverse, fixture.base.questionId] }))
		const before = await fixture.owner().getBlockNumber()
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: receiverArtifact.abi, address: receiver, functionName: 'attack', args: [6n * unit, 6n * unit], value: 20n * unit, gas: 15_000_000n }))
		expect(await fixture.owner().readContract({ abi: parseAbi(['function reentryRevertReason() view returns (string)']), address: receiver, functionName: 'reentryRevertReason' })).toBe('Security pool operation active')
		expect(await fixture.owner().readContract({ ...pool(), functionName: 'shareTokenSupplyAttoShares' })).toBeGreaterThan(0n)
		expect(await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'demandAttoEth' })).toBe(6n * unit)
		expect((await fixture.owner().getLogs({ address: pool().address, fromBlock: before + 1n })).length).toBeGreaterThan(0)
	})

	test('escalation deposits can fill final threshold dust below the start bond', async () => {
		const game = await deployEscalationGame(fixture.owner(), 10n * unit, 25n * unit)
		await depositOnOutcome(fixture.owner(), game, fixture.owner().account.address, QuestionOutcome.Yes, 25n * unit)
		await depositOnOutcome(fixture.owner(), game, fixture.owner().account.address, QuestionOutcome.No, 25n * unit - 1n)
		await depositOnOutcome(fixture.owner(), game, fixture.owner().account.address, QuestionOutcome.No, 10n * unit)
		expect((await getEscalationGameOutcomeState(fixture.owner(), game, QuestionOutcome.No)).balanceAttoRep).toBe(25n * unit)
		expect(await fixture.owner().readContract({ abi: gameArtifact.abi, address: game, functionName: 'nonDecisionTime' })).toBeGreaterThan(0n)
	})

	test('external scalar forks support security pool choices and question continuation', async () => {
		await fixture.prepare()
		const scalar = { title: 'External scalar fork', description: '', startTime: 0n, endTime: 0n, numTicks: 100n, displayValueMin: 0n, displayValueMax: 100n * unit, answerUnit: 'points' }
		await createQuestion(fixture.owner(), scalar, [])
		const outcome = getScalarOutcomeIndex(scalar, 42n)
		await approveToken(fixture.owner(), getRepTokenAddress(fixture.base.genesisUniverse), getZoltarAddress())
		await forkUniverse(fixture.owner(), fixture.base.genesisUniverse, getQuestionId(scalar, []))
		const forks = { abi: forkArtifact.abi, address: await fixture.owner().readContract({ ...securityPool(), functionName: 'forkController' }) }
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ ...forks, functionName: 'choose', args: [fixture.base.genesisUniverse, outcome] }))
		await fixture.base.mockWindow.advanceTime(63n * DAY)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ ...forks, functionName: 'startBranch', args: [fixture.base.genesisUniverse, outcome] }))
		const child = getChildUniverseId(fixture.base.genesisUniverse, outcome)
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ ...forks, functionName: 'finalizeBranch', args: [child] }))
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: forkerArtifact.abi, address: getInfraContractAddresses().questionForker, functionName: 'materialize', args: [pool().address, child, false] }))
		const childPool = await fixture.owner().readContract({ ...securityPool(), functionName: 'getQuestionLedger', args: [fixture.base.questionId, child] })
		expect(childPool).not.toBe(zeroAddress)
		expect(await contractExists(fixture.owner(), childPool)).toBe(true)
	})

	test('an untrusted caller cannot reserve the canonical security pool share token address', async () => {
		const question = makeQuestion('Share token salt squatting', fixture.base.questionData.endTime)
		const id = getQuestionId(question, fixture.base.outcomes)
		await createQuestion(fixture.owner(), question, fixture.base.outcomes)
		const infrastructure = getInfraContractAddresses()
		// The security pool factory salts a question's share token with its security pool and question.
		const salt = keccak256(encodeAbiParameters([{ type: 'address' }, { type: 'uint256' }], [fixture.securityPool, id]))
		const expected = fixture.poolFor(id)
		await writeContractAndWait(fixture.other(), () => fixture.other().writeContract({ abi: tokenFactoryArtifact.abi, address: infrastructure.shareTokenFactory, functionName: 'deployShareToken', args: [salt, id] }))
		// The caller is the token's constructor argument, so the outsider's token lands at an address of its own.
		const squatted = getCreate2Address({ from: infrastructure.shareTokenFactory, salt, bytecode: encodeDeployData({ abi: shareTokenArtifact.abi, bytecode: `0x${shareTokenArtifact.evm.bytecode.object}`, args: [fixture.other().account.address, getZoltarAddress(), id] }) })
		expect(squatted).not.toBe(expected.shareToken)
		expect(await contractExists(fixture.owner(), squatted)).toBe(true)
		expect(await contractExists(fixture.owner(), expected.shareToken)).toBe(false)
		await fixture.register(id)
		expect(await contractExists(fixture.owner(), expected.questionLedger)).toBe(true)
		expect(await fixture.owner().readContract({ abi: poolArtifact.abi, address: expected.questionLedger, functionName: 'shareToken' })).toBe(expected.shareToken)
		expect(await fixture.owner().readContract({ abi: shareTokenArtifact.abi, address: expected.shareToken, functionName: 'securityPoolFactory' })).toBe(infrastructure.securityPoolFactory)
	})
})
