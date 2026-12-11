import { describe, expect, test } from 'bun:test'
import { encodeDeployData, encodeFunctionData, parseAbi } from '@zoltar/core-shared/evm/ethereum'
import { deployContract } from '../../testSupport/deployContract'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import {
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_tokens_ShareToken_ShareToken as sharesArtifact,
	test_statoblast_OpenOracleAdversarialHarnesses_OpenOracleRejectingETHReceiver as receiverArtifact,
} from '../../types/contractArtifact'
import { collateralBalance } from './burnEvidence'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

describe('Security pool question transaction rollback', () => {
	const fixture = useSecurityPoolFixture()
	const addresses = () => fixture.poolFor(fixture.base.questionId)
	const pool = () => ({ abi: poolArtifact.abi, address: addresses().questionLedger })
	const state = async (holder = fixture.owner().account.address) => {
		const client = fixture.owner()
		const ids = await Promise.all([0n, 1n, 2n].map(outcome => client.readContract({ abi: sharesArtifact.abi, address: addresses().shareToken, functionName: 'getTokenId', args: [fixture.base.genesisUniverse, outcome] })))
		return {
			snapshot: await client.readContract({ abi: settlementArtifact.abi, address: await client.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' }), functionName: 'snapshotQuestion', args: [pool().address] }),
			collateral: await collateralBalance(client, fixture.securityPool, pool().address),
			shares: await client.readContract({ abi: sharesArtifact.abi, address: addresses().shareToken, functionName: 'balanceOfBatch', args: [ids.map(() => holder), ids] }),
			capital: await client.readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'totals' }),
		}
	}
	test('a recipient that rejects native ETH can receive ERC20 redemption collateral', async () => {
		await fixture.prepare()
		const client = fixture.owner()
		const receiver = await deployContract(client, encodeDeployData({ abi: receiverArtifact.abi, bytecode: `0x${receiverArtifact.evm.bytecode.object}` }))
		await fixture.mint(unit, fixture.base.questionId, { recipient: receiver })
		const before = await state(receiver)
		const shares = before.shares[0]
		if (shares === undefined || shares === 0n) throw new Error('Receiver must own a complete set')
		expect(before.shares).toEqual([shares, shares, shares])
		const balance = await collateralBalance(client, fixture.securityPool, receiver)
		await writeContractAndWait(client, () => client.writeContract({ abi: receiverArtifact.abi, address: receiver, functionName: 'execute', args: [pool().address, encodeFunctionData({ abi: poolArtifact.abi, functionName: 'redeemCompleteSet', args: [shares] })] }))
		expect((await state(receiver)).shares).toEqual([0n, 0n, 0n])
		expect(await collateralBalance(client, fixture.securityPool, receiver)).toBeGreaterThan(balance)
	})
	test('over-capacity purchases and missing-game claims leave all balances unchanged', async () => {
		await fixture.prepare(1_000n * unit, unit)
		const before = await state()
		const client = fixture.owner()
		const collateral = await client.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'collateralToken' })
		const services = await client.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
		await writeContractAndWait(client, () => client.writeContract({ abi: parseAbi(['function approve(address,uint256) returns (bool)']), address: collateral, functionName: 'approve', args: [services, 3n * unit] }))
		await expect(client.writeContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'createCompleteSet', args: [fixture.base.genesisUniverse, fixture.base.questionId, 2n * unit, client.account.address, 0n, 3n * unit - 2n * unit], value: 0n })).rejects.toThrow(
			'Purchase exceeds healthy capacity',
		)
		expect(await state()).toEqual(before)
		await expect(client.writeContract({ ...pool(), functionName: 'withdrawFromEscalationGame', args: [1, []] })).rejects.toThrow('Game missing')
		expect(await state()).toEqual(before)
	})
})
