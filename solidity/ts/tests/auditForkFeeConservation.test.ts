import { describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
} from '../types/contractArtifact'
import { DAY } from '../testSupport/simulator/utils/constants'
import { writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { approveToken, getERC20Balance } from '../testSupport/simulator/utils/utilities'
import { forkUniverse, getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion } from '../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// At the fork instant every collateral token is in exactly one accounted bucket, whether
// the capital price was fresh or stale when the universe forked.
describe('audit: fee conservation at the fork instant', () => {
	const fixture = useSecurityPoolFixture()

	test.each([{ stale: false }, { stale: true }])('no fee is stranded when the price is stale=$stale at the fork', async ({ stale }) => {
		const { base } = fixture
		const owner = fixture.owner()
		const trader = fixture.other()
		const p = { abi: securityPoolArtifact.abi, address: fixture.securityPool }
		await fixture.prepare()
		await fixture.mint(10n * unit, base.questionId)
		await fixture.mint(10n * unit, fixture.secondQuestionId)
		const collateral = await owner.readContract({ ...p, functionName: 'collateralToken' })
		const engine = await owner.readContract({ ...p, functionName: 'settlement' })
		const services = await owner.readContract({ ...p, functionName: 'services' })
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		const book = { abi: bookArtifact.abi, address: await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'ledger' }) }
		const coordinator = { abi: coordinatorArtifact.abi, address: await owner.readContract({ ...p, functionName: 'forkController' }) }
		const cash = (holder: Address) => getERC20Balance(owner, collateral, holder)
		const validUntil = BigInt(await owner.readContract({ ...capital, functionName: 'priceValidUntil' }))
		const now = await base.mockWindow.getTime()
		// Let holding fees accrue, then fork either inside or after the validity window.
		if (stale) await base.mockWindow.setTime(validUntil + 5n * DAY)
		else await base.mockWindow.setTime(now + (validUntil - now) / 2n)
		const data = { ...base.questionData, title: `Audit fee fork ${stale}`, endTime: (await base.mockWindow.getTime()) - 1n }
		await createQuestion(owner, data, base.outcomes)
		await approveToken(owner, getRepTokenAddress(base.genesisUniverse), getZoltarAddress())
		await forkUniverse(owner, base.genesisUniverse, getQuestionId(data, base.outcomes))
		await base.mockWindow.advanceTime(3n * DAY)
		await writeContractAndWait(trader, () => trader.writeContract({ ...coordinator, functionName: 'freeze', args: [base.genesisUniverse] }))
		const bookId = await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'bookIds', args: [base.genesisUniverse] })
		const totals = await owner.readContract({ ...book, functionName: 'totals', args: [bookId] })
		const fork = await owner.readContract({ ...coordinator, functionName: 'forks', args: [base.genesisUniverse] })
		const after = { engine: await cash(engine), services: await cash(services), securityPool: await cash(fixture.securityPool), coordinator: await cash(coordinator.address) }
		const streams = { abi: streamsArtifact.abi, address: await owner.readContract({ ...capital, functionName: 'feeStreams' }) }
		// Sealing strands nothing in the security pool or the coordinator.
		expect(after.securityPool).toBe(0n)
		expect(after.coordinator).toBe(0n)
		// The sealed book holds no uncollected fee escrow.
		expect(totals[2]).toBe(0n)
		// Settlement also retains collected fees, owed to the frozen source universe's capital
		// ledger, until a payout needs cash; services never holds collateral.
		const owedFees = async () => (await owner.readContract({ abi: settlementArtifact.abi, address: engine, functionName: 'universes', args: [base.genesisUniverse] }))[2]
		const owedAtFork = await owedFees()
		expect(owedAtFork).toBeGreaterThan(0n)
		expect(after.engine).toBe(totals[0] + owedAtFork)
		expect(fork[2]).toBe(totals[0])
		expect(after.services).toBe(0n)
		// A later payout from the frozen ledger drains its owed fees without consuming sealed trader cash.
		await base.mockWindow.advanceTime(30n * DAY)
		const capitalBefore = await cash(fixture.capitalLedger)
		const ownerBefore = await cash(owner.account.address)
		await writeContractAndWait(owner, () => owner.writeContract({ ...capital, functionName: 'claimEarnings', args: [owner.account.address] }))
		expect(await owedFees()).toBe(0n)
		expect(await cash(engine)).toBe(totals[0])
		expect(await cash(services)).toBe(0n)
		expect((await cash(fixture.capitalLedger)) + (await cash(owner.account.address))).toBe(capitalBefore + ownerBefore + owedAtFork)
		expect(await cash(fixture.securityPool)).toBe(0n)
		// Vesting purchase fees are fully released (credited or burned) once their duration has passed.
		expect(await owner.readContract({ ...streams, functionName: 'outstandingEth', args: [0] })).toBe(0n)
	})
})
