import { describe, expect, test } from 'bun:test'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import {
	statoblast_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolSettlement_SecurityPoolSettlement as engineArtifact,
	statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
} from '../../types/contractArtifact'
import { createQuestion, makeQuestion } from '../../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { approveToken } from '../../testSupport/simulator/utils/utilities'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

// On-chain redemption gas regression with densely populated reachable fee-end buckets.
const CAP = 16_777_216n
const YEAR = 365n * 86_400n
const REACHABLE_LEVELS = 11n
// SecurityPoolSettlementBookDeployer.MINIMUM_LIVE_OUTCOME_SUPPLY: the smallest first purchase.
const MINIMUM_LIVE_SUPPLY = 10n ** 6n

describe('Statoblast security pool: fee-stream end keys chosen by dust buyers', () => {
	const fixture = useSecurityPoolFixture()

	test('dust neighbours in every reachable sibling subtree leave complete-set redemption well under the gas cap', async () => {
		const attacker = fixture.owner()
		const victim = fixture.other()
		const window = fixture.base.mockWindow
		const engine = await attacker.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
		const book = await attacker.readContract({ abi: engineArtifact.abi, address: engine, functionName: 'ledger' })
		const bookId = await attacker.readContract({ abi: engineArtifact.abi, address: engine, functionName: 'bookIds', args: [fixture.base.genesisUniverse] })
		const feeEnd = async (questionId: bigint) => BigInt((await attacker.readContract({ abi: bookArtifact.abi, address: book, functionName: 'question', args: [bookId, questionId] }))[0].feeEnd)
		const granularity = await attacker.readContract({ abi: bookArtifact.abi, address: book, functionName: 'feeEndGranularity' })
		expect(granularity).toBe(86_400n)
		const annualFeeBps = await attacker.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'annualFeeBps' })
		const minimumRate = await attacker.readContract({ abi: bookArtifact.abi, address: book, functionName: 'minimumOutcomeExchangeRate' })
		const services = await attacker.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'services' })
		const collateral = await attacker.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'collateralToken' })
		await approveToken(attacker, collateral, services)
		await approveToken(victim, collateral, services)
		await fixture.prepare()

		// Unrounded stream length of a first purchase of n attoETH into an empty question of a book whose
		// unit price is exactly 1e-9 attoETH (SecurityPoolPurchase.feeStream and the book budget).
		const duration = (n: bigint) => {
			const units = n * 10n ** 9n
			const reservedCash = (n * minimumRate + 10n ** 18n - 1n) / 10n ** 18n
			if (reservedCash >= n) return 0n
			const rate = (units * annualFeeBps) / (10_000n * YEAR)
			return rate === 0n ? 0n : (units - reservedCash * 10n ** 9n) / rate
		}
		const now0 = await window.getTime()
		const makeId = async (title: string) => {
			// The fixture can advance by up to 2,048 daily buckets.
			const data = makeQuestion(title, now0 + 15n * YEAR)
			await createQuestion(attacker, data, fixture.base.outcomes)
			return getQuestionId(data, fixture.base.outcomes)
		}

		// Place the reference stream above the other reachable buckets in the fixture.
		const victimId = await makeId('fee end depth victim')
		await fixture.register(victimId, fixture.securityPool, victim)
		const victimPool = fixture.poolFor(victimId).questionLedger
		const victimDuration = duration(10n * unit)
		// Every dust buyer opens its question with the minimum live supply, so each of its streams
		// lasts the same time; the buyer picks each stream's end bucket by choosing when to buy.
		const dustDuration = duration(MINIMUM_LIVE_SUPPLY)
		const mask = (1n << REACHABLE_LEVELS) - 1n
		// Every sibling subtree lies below the victim's bucket, and its dust purchase must still be in the future.
		const earliest = (await window.getTime()) + 2n * granularity + 5_000n + dustDuration + (1n << REACHABLE_LEVELS) * granularity
		const bucket = ((earliest + granularity - 1n) / granularity) | mask
		const key = bucket * granularity
		const purchaseAt = async (when: bigint) => {
			await window.setTime(when - 700n)
			await fixture.refreshPrice()
			await window.setTime(when - 1n)
		}
		const victimPurchase = key - victimDuration + granularity / 2n
		const buyVictimStream = async () => {
			await purchaseAt(victimPurchase)
			await fixture.mint(10n * unit, victimId, { sender: victim })
			expect(await feeEnd(victimId)).toBe(key)
		}
		const redeemWithCap = async () => {
			const hash = await victim.writeContract({ abi: poolArtifact.abi, address: victimPool, functionName: 'redeemCompleteSet', args: [unit], gas: CAP })
			return victim.waitForTransactionReceipt({ hash })
		}
		const snapshot = await window.anvilSnapshot()
		await buyVictimStream()
		const baseline = await redeemWithCap()
		expect(baseline.status).toBe('success')
		await window.anvilRevert(snapshot)

		// Sibling subtrees at higher levels end earlier, so buy from the top level down.
		const placed: bigint[] = []
		for (let level = REACHABLE_LEVELS - 1n; level >= 0n; level--) {
			const width = (1n << level) * granularity
			const lo = (((bucket >> level) ^ 1n) << level) * granularity
			const when = lo + width / 2n - dustDuration
			expect(when).toBeGreaterThan(await window.getTime())
			const id = await makeId(`fee end depth dust ${level}`)
			await fixture.register(id, fixture.securityPool, attacker)
			await purchaseAt(when)
			await fixture.mint(MINIMUM_LIVE_SUPPLY, id, { sender: attacker })
			const end = await feeEnd(id)
			expect(end % granularity).toBe(0n)
			expect(end >= lo && end < lo + width).toBe(true)
			placed.push(level)
		}

		expect(placed.length).toBe(Number(REACHABLE_LEVELS))
		expect(victimPurchase).toBeGreaterThan(await window.getTime())
		await buyVictimStream()

		await fixture.refreshPrice()
		const receipt = await redeemWithCap()
		console.log({ victimFeeEndKey: key, placedLevels: placed.length, baselineRedeemCompleteSetGas: baseline.gasUsed, attackedRedeemCompleteSetGas: receipt.gasUsed })
		expect(receipt.status).toBe('success')
		// The settlement-book test separately covers all 17 possible branching levels.
		expect(receipt.gasUsed).toBeLessThan(10_000_000n)
	})
})
