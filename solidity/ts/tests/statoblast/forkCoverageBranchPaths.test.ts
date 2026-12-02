import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, encodeDeployData, parseAbiItem, toFunctionSelector, zeroAddress, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_QuestionLedger_QuestionLedger as poolArtifact, statoblast_SecurityPoolRepairAuction_SecurityPoolRepairAuction as repairAuctionArtifact, statoblast_factories_QuestionLedgerDeployer_QuestionLedgerDeployer as deployerArtifact } from '../../types/contractArtifact'
import { deployContract } from '../../testSupport/deployContract'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { BRANCH_GAS, createE2E, NO, WEEK, YES } from '../auditE2EHarness'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const K = 1_000n * unit
const OPERATIONAL = 0n
const NONE = 3n

/** Runtime code that answers each listed selector with one 32-byte word and reverts otherwise. */
const constantAnswerCode = (answers: readonly (readonly [string, Hex])[]): Hex => {
	const header = '60003560e01c'
	const checkLength = 11
	const fallback = '600080fd'
	const firstAnswer = header.length / 2 + answers.length * checkLength + fallback.length / 2
	const checks = answers.map(([signature], index) => `8063${toFunctionSelector(parseAbiItem(signature)).slice(2)}1461${(firstAnswer + index * 42).toString(16).padStart(4, '0')}57`).join('')
	const bodies = answers.map(([, word]) => `5b7f${word.slice(2)}60005260206000f3`).join('')
	return `0x${header}${checks}${fallback}${bodies}`
}
const uintWord = (value: bigint) => encodeAbiParameters([{ type: 'uint256' }], [value])
const addressWord = (value: Address) => encodeAbiParameters([{ type: 'address' }], [value])

describe('Statoblast: lazily reached fork branch paths', () => {
	const fixture = useSecurityPoolFixture({ annualFeeBps: 0n })
	const e2e = createE2E(fixture)

	test('a live repair auction reserves its exposure and a lazy child universe prepares its unprepared branch', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const source = fixture.poolFor(base.questionId).questionLedger
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		const fork0 = await e2e.forkOn(owner, U0, base.questionId)
		const coordinator = await e2e.coordinator()
		// Nobody chooses a branch, so all frozen backing becomes repair-auction inventory for the Yes child.
		const yes = await e2e.startBranch(U0, YES)
		const yesBranch = await owner.readContract({ ...coordinator, functionName: 'branches', args: [yes] })
		const repairAuction = { abi: repairAuctionArtifact.abi, address: yesBranch.repairAuction }
		expect(repairAuction.address).not.toBe(zeroAddress)
		const targetLots = await owner.readContract({ ...repairAuction, functionName: 'targetLots' })
		const lot = await owner.readContract({ ...repairAuction, functionName: 'lotAttoEth' })
		const inventory = await owner.readContract({ ...repairAuction, functionName: 'inventoryAttoRep' })
		expect(inventory).toBe(K)
		expect(targetLots * lot).toBeGreaterThan(0n)
		const [exposureCommitment, exposureRep] = await owner.readContract({ ...coordinator, functionName: 'repairAuctionExposure', args: [yes] })
		expect(exposureCommitment).toBe(yesBranch[3] + targetLots * lot)
		expect(exposureRep).toBe(inventory)
		// The No branch was never prepared by the coordinator. After the activation window,
		// creating the child universe through the forker prepares, starts and activates it in one call.
		const no = getChildUniverseId(U0, NO)
		expect((await owner.readContract({ ...coordinator, functionName: 'branches', args: [no] })).prepared).toBe(false)
		expect(await owner.readContract({ ...e2e.zoltar(), functionName: 'getRepToken', args: [no] })).toBe(zeroAddress)
		await base.mockWindow.setTime(fork0 + 9n * WEEK)
		await writeContractAndWait(owner, () => owner.writeContract({ ...e2e.forker(), functionName: 'createChildUniverse', args: [source, BigInt(NO)], gas: BRANCH_GAS }))
		expect((await owner.readContract({ ...coordinator, functionName: 'branches', args: [no] })).slice(5, 8)).toEqual([true, true, true])
		const child = await e2e.poolOf(base.questionId, no)
		expect(await owner.readContract({ abi: poolArtifact.abi, address: child, functionName: 'systemState' })).toBe(OPERATIONAL)
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [child] })).toBe(3n)
		// The inherited No outcome becomes final once the child's response window passes.
		await base.mockWindow.setTime((await base.mockWindow.getTime()) + 4n * DAY)
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [child] })).toBe(BigInt(NO))
	})

	test('a question with frozen protected cash activates in its forked universe without reporter escrow', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const q = base.questionId
		const source = fixture.poolFor(q).questionLedger
		const r6 = e2e.account(6)
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		// A plain native fork on the question fixes Yes in the child without any reporter escrow.
		const fork0 = await e2e.forkOn(owner, U0, q)
		await e2e.choose(owner, U0, YES)
		const A = await e2e.activateBranch(U0, YES)
		// Nobody materializes the question in A before A forks on an unrelated question.
		await e2e.migrateWalletRep(r6, U0, 700n * K, [YES])
		await base.mockWindow.setTime(fork0 + 10n * WEEK)
		await e2e.forkOn(r6, A, await e2e.unrelatedQuestion('fork coverage: fork before lazy materialization'))
		await e2e.freeze(A, r6)
		const [reporter, finalReporterClaim] = await e2e.ledgerQuestion(A, q)
		expect(finalReporterClaim).toBe(false)
		expect(reporter.balanceAttoRep).toBe(0n)
		// The inherited fixed deadline matured before A forked, so A's own book froze the shares' claim.
		const [claim, frozenBookId] = await e2e.bookQuestion(A, q)
		expect(claim.outcomeSupplyAttoShares).toBeGreaterThan(0n)
		expect(frozenBookId).not.toBe(0n)
		await writeContractAndWait(r6, () => r6.writeContract({ ...e2e.forker(), functionName: 'materializeSecurityPoolQuestion', args: [source, A], gas: BRANCH_GAS }))
		const child = await e2e.poolOf(q, A)
		expect(await owner.readContract({ abi: poolArtifact.abi, address: child, functionName: 'systemState' })).toBe(OPERATIONAL)
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [child] })).toBe(BigInt(YES))
		expect(await owner.readContract({ abi: poolArtifact.abi, address: child, functionName: 'escalationGame' })).toBe(zeroAddress)
	})

	test('a question ledger without bound security pool custody refuses to mint or quote capacity', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const infrastructure = getInfraContractAddresses()
		// A deployer owned by this account builds a root ledger outside any security pool.
		const deployer = { abi: deployerArtifact.abi, address: await deployContract(owner, encodeDeployData({ abi: deployerArtifact.abi, bytecode: `0x${deployerArtifact.evm.bytecode.object}`, args: [infrastructure.questionLedgerDelegate] })) }
		const configuration = {
			questionForker: infrastructure.questionForker,
			questionData: infrastructure.zoltarQuestionData,
			escalationGameFactory: zeroAddress,
			priceFeed: zeroAddress,
			shareToken: zeroAddress,
			openOracle: zeroAddress,
			parent: zeroAddress,
			zoltar: getZoltarAddress(),
			universeId: base.genesisUniverse,
			questionId: base.questionId,
			statoblastSecurityMultiplierBps: base.statoblastSecurityMultiplierBps,
		}
		const { result: address } = await owner.simulateContract({ ...deployer, functionName: 'deploy', args: [configuration] })
		await writeContractAndWait(owner, () => owner.writeContract({ ...deployer, functionName: 'deploy', args: [configuration] }))
		const ledger = { abi: poolArtifact.abi, address }
		expect(await owner.readContract({ ...ledger, functionName: 'systemState' })).toBe(OPERATIONAL)
		expect(await owner.readContract({ ...ledger, functionName: 'securityPoolCustody' })).toBe(zeroAddress)
		await expect(owner.readContract({ ...ledger, functionName: 'additionalMintCapacityAttoEth' })).rejects.toThrow('Security pool settlement missing')
		// Collateralized entry points fail closed before delegating when no custody is bound.
		await expect(owner.simulateContract({ ...ledger, functionName: 'createCompleteSet', args: [unit, owner.account.address, 0n, 0n, 0n] })).rejects.toThrow('Security pool settlement missing')
	})

	test('a counterfeit operational pool in a prepared but unready branch falls back to the branch anchor deadline', async () => {
		const { base } = fixture
		const owner = fixture.owner()
		const U0 = base.genesisUniverse
		const q = base.questionId
		await fixture.prepare()
		await fixture.mint(10n * unit)
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await e2e.forkOn(owner, U0, q)
		// The branch fixes Yes when prepared. Without reporter escrow its reporter copy has no deadline, and its settlement book only exists once it activates.
		const yes = await e2e.startBranch(U0, YES)
		const [isFixed, fixedOutcome] = await owner.readContract({ ...e2e.securityPool(), functionName: 'inheritedFixedOutcome', args: [yes, q] })
		expect(isFixed).toBe(true)
		expect(fixedOutcome).toBe(BigInt(YES))
		expect((await e2e.ledgerQuestion(yes, q))[0].finalAfter).toBe(0n)
		expect(await e2e.bookId(yes)).toBe(0n)
		// Canonical ledgers cannot exist before activation, but getQuestionOutcome accepts any pool.
		// One contract answers as an operational pool without a game and as its own factory.
		const spoof: Address = '0x5e1f00000000000000000000000000000000f0c1'
		const code = constantAnswerCode([
			['function systemState()', uintWord(OPERATIONAL)],
			['function escalationGame()', addressWord(zeroAddress)],
			['function securityPoolFactory()', addressWord(spoof)],
			['function securityPoolOf(address)', addressWord(e2e.securityPool().address)],
			['function universeId()', uintWord(yes)],
			['function questionId()', uintWord(q)],
		])
		await base.mockWindow.request({ method: 'anvil_setCode', params: [spoof, code] })
		// Without either inherited deadline the cutoff is the branch anchor plus the fork response delay,
		// and an unready branch clock stays at its anchor, so the fixed outcome is not yet final.
		const anchor = await owner.readContract({ ...e2e.securityPool(), functionName: 'securityPoolTimeForNative', args: [yes, 0] })
		expect(await owner.readContract({ ...e2e.securityPool(), functionName: 'securityPoolTime', args: [yes] })).toBe(anchor)
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [spoof] })).toBe(NONE)
		await base.mockWindow.setTime((await base.mockWindow.getTime()) + 4n * DAY)
		expect(await owner.readContract({ ...e2e.forker(), functionName: 'getQuestionOutcome', args: [spoof] })).toBe(NONE)
	})
})
