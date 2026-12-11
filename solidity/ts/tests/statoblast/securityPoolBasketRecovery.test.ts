import { collateralBalance } from './burnEvidence'
import { describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { useSecurityPoolFixture, unit } from './securityPoolFixture'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_tokens_ShareToken_ShareToken as sharesArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
} from '../../types/contractArtifact'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { forkUniverse, getRepTokenAddress, getUniverseData, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { settlementOf } from '../../testSupport/securityPoolModules'

describe('Statoblast: native fork claim basket recovery', () => {
	const fixture = useSecurityPoolFixture()

	test.each([{ chosen: true }, { chosen: false }])('winning claims collect actual ETH without a child oracle or auction while forfeited REP is burned: $chosen', async ({ chosen }) => {
		const { owner, other, base, securityPool } = fixture
		await fixture.prepare()
		await fixture.deposit(1_000n * unit, other())
		await fixture.authorize(200n * unit, other())
		await fixture.mint()
		const parentPool = fixture.poolFor(base.questionId).questionLedger
		const shares = await owner().readContract({ abi: poolArtifact.abi, address: parentPool, functionName: 'shareToken' })
		const balances = await other().readContract({ abi: sharesArtifact.abi, address: shares, functionName: 'balanceOfShares', args: [base.genesisUniverse, other().account.address] })
		await approveToken(owner(), getRepTokenAddress(base.genesisUniverse), getZoltarAddress())
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await forkUniverse(owner(), base.genesisUniverse, base.questionId)
		const coordinator = await owner().readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'forkController' })
		await writeContractAndWait(owner(), () => owner().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'choose', args: [base.genesisUniverse, chosen ? 1n : 2n] }))
		await writeContractAndWait(other(), () => other().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'choose', args: [base.genesisUniverse, 2n] }))
		const forkTime = (await getUniverseData(owner(), base.genesisUniverse)).forkTime
		await base.mockWindow.setTime(forkTime + 63n * DAY)
		const child = getChildUniverseId(base.genesisUniverse, 1)
		await writeContractAndWait(owner(), () => owner().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'prepareBranch', args: [base.genesisUniverse, 1n], gas: 16_777_216n }))
		await writeContractAndWait(owner(), () => owner().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'startBranch', args: [base.genesisUniverse, 1n], gas: 16_777_216n }))
		await writeContractAndWait(owner(), () => owner().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'finalizeBranch', args: [child] }))
		const [, activatedAt] = await owner().readContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'clocks', args: [child] })
		await writeContractAndWait(other(), () => other().writeContract({ abi: sharesArtifact.abi, address: shares, functionName: 'migrate', args: [base.genesisUniverse * 256n + 1n, [1n]] }))
		const childPool = await owner().readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'getQuestionLedger', args: [base.questionId, child] })
		const capital = await owner().readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'capitalLedger', args: [child] })
		const engine = await owner().readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'settlement' })
		expect(await owner().readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'priceValidUntil' })).toBe(0n)
		const expectedCash = await owner().readContract({ ...(await settlementOf(owner(), securityPool)), functionName: 'quoteRedemptionAt', args: [childPool, balances[1]] })
		if (chosen) expect(expectedCash).toBeGreaterThan(0n)
		else expect(expectedCash).toBe(0n)
		const token = await owner().readContract({ abi: poolArtifact.abi, address: childPool, functionName: 'repToken' })
		const repOf = (holder: Address) => owner().readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [holder] })
		// Forfeited backing never reaches settlement custody: claims hold collateral only.
		for (const holder of [engine, coordinator]) expect(await repOf(holder)).toBe(0n)
		const repBefore = await repOf(other().account.address)
		const cashBefore = await collateralBalance(owner(), fixture.securityPool, engine)
		// The fork fixed this question in the child, so its claims redeem from the branch's activation.
		expect((await owner().getBlock()).timestamp).toBeLessThan(activatedAt + DAY)
		await writeContractAndWait(other(), () => other().writeContract({ abi: poolArtifact.abi, address: childPool, functionName: 'redeemShares', args: [] }))
		expect(await owner().readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [other().account.address] })).toBe(repBefore)
		expect(await collateralBalance(owner(), fixture.securityPool, engine)).toBe(cashBefore - expectedCash)
		expect((await other().readContract({ abi: sharesArtifact.abi, address: shares, functionName: 'balanceOfShares', args: [child, other().account.address] }))[1]).toBe(0n)
		await writeContractAndWait(other(), () => other().writeContract({ abi: poolArtifact.abi, address: childPool, functionName: 'redeemShares', args: [] }))
		expect(await owner().readContract({ abi: tokenArtifact.abi, address: token, functionName: 'balanceOf', args: [other().account.address] })).toBe(repBefore)
	})
})
