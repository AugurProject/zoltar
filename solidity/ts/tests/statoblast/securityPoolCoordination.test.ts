import { describe, expect, test } from 'bun:test'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_questions_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as servicesArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
} from '../../types/contractArtifact'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const PURCHASE_FEES = 0

describe('Security pool purchase and checkpoint ownership', () => {
	const fixture = useSecurityPoolFixture()
	const services = async () => ({
		abi: servicesArtifact.abi,
		address: await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' }),
	})

	test('Settlement authenticates the universe capital ledger directly for fee checkpoints', async () => {
		await fixture.prepare()
		await fixture.mint(10n * unit)
		const target = await services()
		const universe = fixture.base.genesisUniverse
		const through = await fixture.owner().readContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'effectiveTime' })
		await expect(fixture.other().writeContract({ ...target, functionName: 'checkpointCapitalFees', args: [universe, through] })).rejects.toThrow('Only universe capital ledger')
		await fixture.base.mockWindow.impersonateAccount(fixture.securityPool)
		await fixture.base.mockWindow.setBalance(fixture.securityPool, unit)
		const root = createWriteClient(fixture.base.mockWindow, BigInt(fixture.securityPool))
		await expect(root.writeContract({ ...target, functionName: 'checkpointCapitalFees', args: [universe, through] })).rejects.toThrow('Only universe capital ledger')
		await fixture.base.mockWindow.impersonateAccount(fixture.capitalLedger)
		await fixture.base.mockWindow.setBalance(fixture.capitalLedger, unit)
		const caller = createWriteClient(fixture.base.mockWindow, BigInt(fixture.capitalLedger))
		await writeContractAndWait(caller, () => caller.writeContract({ ...target, functionName: 'checkpointCapitalFees', args: [universe, through] }))
		await expect(caller.writeContract({ ...target, functionName: 'checkpointCapitalFees', args: [universe + 1n, through] })).rejects.toThrow('Only universe capital ledger')
		await writeContractAndWait(fixture.owner(), () => fixture.owner().writeContract({ abi: capitalArtifact.abi, address: fixture.capitalLedger, functionName: 'checkpoint' }))
	})

	test('completed and reverted purchases do not authorize ledger-directed accounting or minting', async () => {
		await fixture.prepare()
		await expect(fixture.mint(unit, fixture.base.questionId, { minimumShares: 2n * unit })).rejects.toThrow('Minimum shares not met')
		await fixture.mint(unit)
		const pool = fixture.poolFor(fixture.base.questionId).questionLedger
		await fixture.base.mockWindow.impersonateAccount(pool)
		await fixture.base.mockWindow.setBalance(pool, unit)
		const caller = createWriteClient(fixture.base.mockWindow, BigInt(pool))
		await expect(caller.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'applyCompleteSetMint', args: [unit, unit, unit, unit, 0n] })).rejects.toThrow('Use security pool mint')
		await expect(caller.writeContract({ abi: poolArtifact.abi, address: pool, functionName: 'mintCompleteSetShares', args: [pool, unit] })).rejects.toThrow('Use security pool mint')
		await fixture.mint(2n * unit, fixture.secondQuestionId)
		await fixture.mint(unit)
	})

	test('capital vests exactly the purchase fee pulled from the buyer, and only settlement can fund that stream', async () => {
		await fixture.prepare()
		const owner = fixture.owner()
		const buyer = fixture.other()
		const capital = fixture.capitalLedger
		const collateral = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'collateralToken' })
		const streams = { abi: streamsArtifact.abi, address: await owner.readContract({ abi: capitalArtifact.abi, address: capital, functionName: 'feeStreams' }) }
		// No purchase has funded the purchase-fee schedule yet, so its outstanding amount is exactly what this purchase streams.
		expect(await owner.readContract({ ...streams, functionName: 'outstandingEth', args: [PURCHASE_FEES] })).toBe(0n)
		const capitalBefore = await getERC20Balance(owner, collateral, capital)
		const buyerBefore = await getERC20Balance(owner, collateral, buyer.account.address)
		const cash = 10n * unit
		await fixture.mint(cash)
		// The buyer pays the cash to settlement and the fee to the capital ledger; nothing else moves the capital ledger's collateral here.
		const fee = buyerBefore - (await getERC20Balance(owner, collateral, buyer.account.address)) - cash
		expect(fee).toBeGreaterThan(0n)
		expect((await getERC20Balance(owner, collateral, capital)) - capitalBefore).toBe(fee)
		expect(await owner.readContract({ ...streams, functionName: 'outstandingEth', args: [PURCHASE_FEES] })).toBe(fee)
		// The security pool, a question ledger and an arbitrary account cannot add an unfunded purchase-fee stream.
		const pool = fixture.poolFor(fixture.base.questionId).questionLedger
		for (const caller of [fixture.securityPool, pool]) {
			await fixture.base.mockWindow.impersonateAccount(caller)
			await fixture.base.mockWindow.setBalance(caller, unit)
			const client = createWriteClient(fixture.base.mockWindow, BigInt(caller))
			await expect(client.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'fundVestedFees', args: [unit] })).rejects.toThrow('Only capital settlement')
		}
		await expect(buyer.writeContract({ abi: capitalArtifact.abi, address: capital, functionName: 'fundVestedFees', args: [unit] })).rejects.toThrow('Only capital settlement')
		expect(await owner.readContract({ ...streams, functionName: 'outstandingEth', args: [PURCHASE_FEES] })).toBe(fee)
	})
})
