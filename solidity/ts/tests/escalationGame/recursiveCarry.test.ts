import assert from '../../testSupport/simulator/utils/assert'
import { beforeEach, describe, test } from 'bun:test'
import { decodeEventLog, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import type { WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { addressString } from '../../testSupport/simulator/utils/bigint'
import { getERC20Balance } from '../../testSupport/simulator/utils/utilities'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { depositIdOf, readCarryTotal, readIsDepositConsumed } from '../../testSupport/simulator/utils/contracts/escalationGame'
import { getRepTokenAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { statoblast_EscalationGame_EscalationGame } from '../../types/contractArtifact'
import { isIgnorableLogDecodeError } from '../logDecodeErrors'
import { FRESH_FORK_RESPONSE_PERIOD } from './carryHelpers'
import { useEscalationGameFixture } from './fixture'

type GameDeployment = { escalationGameAddress: Address; testQuestionLedgerAddress: Address }

describe('Escalation Game: chained fork continuations', () => {
	const fixture = useEscalationGameFixture()
	const {
		reportBond,
		recursiveResolutionTargetCost,
		advanceForkContinuationPastStart,
		resumeEscalationFromFork,
		depositOnOutcomeViaProofTestQuestionLedger,
		withdrawCarriedDepositViaTestQuestionLedger,
		withdrawLocalDepositViaTestQuestionLedger,
		assertOutcomeCarryTotalsMatchComponents,
		initializeCarryViaTestQuestionLedger,
		initializeCarryFromSourceViaTestQuestionLedger,
		deployEscalationGameTestQuestionLedger,
		deployForkContinuationEscalationGame,
	} = fixture
	let client: WriteClient

	beforeEach(() => {
		client = fixture.client
	})

	const readBacking = async (game: Address) => await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: game, functionName: 'getDisputeBackingAttoRep' })
	const readRep = async (account: Address) => await getERC20Balance(client, getRepTokenAddress(0n), account)

	// A live continuation of `source`: its carry is installed and it is resumed, but not final.
	const continueFrom = async (source: Address) => {
		const game = await deployForkContinuationEscalationGame(-FRESH_FORK_RESPONSE_PERIOD)
		await initializeCarryFromSourceViaTestQuestionLedger(game.testQuestionLedgerAddress, source)
		await resumeEscalationFromFork(game.escalationGameAddress)
		return game
	}

	const finalContinuationOf = async (source: Address) => {
		const game = await deployForkContinuationEscalationGame(-FRESH_FORK_RESPONSE_PERIOD)
		await initializeCarryFromSourceViaTestQuestionLedger(game.testQuestionLedgerAddress, source)
		await advanceForkContinuationPastStart(game.escalationGameAddress, recursiveResolutionTargetCost)
		return game
	}

	const claim = async (child: GameDeployment, origin: Address, depositIndex: bigint, outcome = QuestionOutcome.Yes) => await withdrawCarriedDepositViaTestQuestionLedger(child.testQuestionLedgerAddress, origin, outcome, depositIndex)

	const readClaimEvent = async (hash: Hex) => {
		const receipt = await client.waitForTransactionReceipt({ hash })
		for (const log of receipt.logs) {
			try {
				const decoded = decodeEventLog({ abi: statoblast_EscalationGame_EscalationGame.abi, data: log.data, topics: log.topics })
				if (decoded.eventName === 'ClaimDeposit') return { gasUsed: receipt.gasUsed, ...decoded.args }
			} catch (error) {
				if (!isIgnorableLogDecodeError(error)) throw error
			}
		}
		throw new Error('ClaimDeposit log missing')
	}

	test('a third-generation continuation claims deposits from every ancestor by lookup and conserves payout', async () => {
		const g0 = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(g0.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Invalid, 2n * reportBond)
		await depositOnOutcomeViaProofTestQuestionLedger(g0.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 3n * reportBond)
		const g1 = await continueFrom(g0.escalationGameAddress)
		await depositOnOutcomeViaProofTestQuestionLedger(g1.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		const g2 = await continueFrom(g1.escalationGameAddress)
		await depositOnOutcomeViaProofTestQuestionLedger(g2.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, reportBond)
		const g3 = await finalContinuationOf(g2.escalationGameAddress)
		assert.strictEqual(await client.readContract({ abi: statoblast_EscalationGame_EscalationGame.abi, address: g3.escalationGameAddress, functionName: 'sourceGame' }), g2.escalationGameAddress)
		assert.strictEqual(await readCarryTotal(client, g3.escalationGameAddress, QuestionOutcome.Yes), 5n * reportBond, 'the carried total is every Yes deposit of the lineage')

		await assert.rejects(claim(g3, g0.escalationGameAddress, 0n, QuestionOutcome.Invalid), /Not winning outcome/)
		let paid = 0n
		for (const origin of [g0, g1, g2]) {
			const depositId = depositIdOf(origin.escalationGameAddress, QuestionOutcome.Yes, 0n)
			const backingBefore = await readBacking(g3.escalationGameAddress)
			const event = await readClaimEvent(await claim(g3, origin.escalationGameAddress, 0n))
			assert.strictEqual(event.depositId, depositId, 'the claim names the ancestor deposit by its id')
			assert.ok(event.amountToWithdrawAttoRep >= event.originalDepositAmountAttoRep, 'a winner receives at least its principal')
			assert.strictEqual(backingBefore - (await readBacking(g3.escalationGameAddress)), event.amountToWithdrawAttoRep + event.burnAmountAttoRep, 'custody pays exactly the payout and its burn')
			assert.ok(event.gasUsed < 1_000_000n, `a carried claim stays cheap at any depth; used ${event.gasUsed.toString()}`)
			assert.strictEqual(await readIsDepositConsumed(client, g3.escalationGameAddress, depositId), true)
			await assert.rejects(claim(g3, origin.escalationGameAddress, 0n), /Deposit settled/)
			paid += event.originalDepositAmountAttoRep
		}
		assert.strictEqual(paid, 5n * reportBond)
		assert.strictEqual(await readCarryTotal(client, g3.escalationGameAddress, QuestionOutcome.Yes), 0n)
		await assertOutcomeCarryTotalsMatchComponents(g3.escalationGameAddress)
	})

	test('sibling continuations of one source claim the same carried deposit independently', async () => {
		const source = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(source.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 4n * reportBond)
		const first = await finalContinuationOf(source.escalationGameAddress)
		const second = await finalContinuationOf(source.escalationGameAddress)
		const depositId = depositIdOf(source.escalationGameAddress, QuestionOutcome.Yes, 0n)
		for (const sibling of [first, second]) {
			const before = await readRep(client.account.address)
			await claim(sibling, source.escalationGameAddress, 0n)
			assert.strictEqual((await readRep(client.account.address)) - before, 4n * reportBond, 'each branch pays its own copy of the carried principal')
			await assert.rejects(claim(sibling, source.escalationGameAddress, 0n), /Deposit settled/)
		}
		assert.strictEqual(await readIsDepositConsumed(client, first.escalationGameAddress, depositId), true)
		assert.strictEqual(await readIsDepositConsumed(client, second.escalationGameAddress, depositId), true)
		assert.strictEqual(await readIsDepositConsumed(client, source.escalationGameAddress, depositId), false, 'claims never write the source game')
	})

	test('the lineage walk stops at a game that is not a continuation and rejects games outside it', async () => {
		const original = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(original.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 3n * reportBond)
		const foreign = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(foreign.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 3n * reportBond)

		// `restarted` carries matching totals from a stand-in source that is not a continuation of `original`.
		const restarted = await deployForkContinuationEscalationGame(-FRESH_FORK_RESPONSE_PERIOD)
		await initializeCarryViaTestQuestionLedger(restarted.testQuestionLedgerAddress, [0n, 3n * reportBond, 0n])
		await resumeEscalationFromFork(restarted.escalationGameAddress)
		const descendant = await finalContinuationOf(restarted.escalationGameAddress)
		assert.strictEqual(await readCarryTotal(client, descendant.escalationGameAddress, QuestionOutcome.Yes), 3n * reportBond)

		for (const origin of [original.escalationGameAddress, foreign.escalationGameAddress, descendant.escalationGameAddress]) {
			await assert.rejects(claim(descendant, origin, 0n), /Not a carried game/)
		}
		assert.strictEqual(await readCarryTotal(client, descendant.escalationGameAddress, QuestionOutcome.Yes), 3n * reportBond, 'rejected claims consume nothing')
	})

	test('recursive reporter principal is paid exactly in either claim order', async () => {
		const firstAmount = 8n * reportBond + 3n
		const secondAmount = 8n * reportBond + 5n
		const aggregateAmount = firstAmount + secondAmount
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, firstAmount)
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, secondAmount)
		const child = await continueFrom(parent.escalationGameAddress)
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), aggregateAmount)

		const settleInOrder = async (order: readonly [0n | 1n, 0n | 1n]) => {
			const grandchild = await finalContinuationOf(child.escalationGameAddress)
			const payouts = [0n, 0n]
			let totalPaid = 0n
			for (const depositIndex of order) {
				const before = await readRep(client.account.address)
				await claim(grandchild, parent.escalationGameAddress, depositIndex)
				const payout = (await readRep(client.account.address)) - before
				assert.strictEqual(payout, depositIndex === 0n ? firstAmount : secondAmount, 'each reporter receives its complete original stake')
				await assert.rejects(claim(grandchild, parent.escalationGameAddress, depositIndex), /Deposit settled/)
				payouts[Number(depositIndex)] = payout
				totalPaid += payout
				assert.strictEqual(await readCarryTotal(client, grandchild.escalationGameAddress, QuestionOutcome.Yes), aggregateAmount - totalPaid)
			}
			assert.strictEqual(totalPaid, aggregateAmount, 'cumulative allocations must pay the whole original principal with no residue')
			return payouts
		}

		assert.deepStrictEqual(await settleInOrder([0n, 1n]), await settleInOrder([1n, 0n]), 'each immutable deposit must receive the same allocation in either order')
	})

	test('direct child settlement pays the full inherited principal exactly once', async () => {
		const inheritedPrincipal = 100n * reportBond
		const parent = await deployEscalationGameTestQuestionLedger()
		await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, inheritedPrincipal)
		const child = await deployForkContinuationEscalationGame(-FRESH_FORK_RESPONSE_PERIOD)
		await initializeCarryFromSourceViaTestQuestionLedger(child.testQuestionLedgerAddress, parent.escalationGameAddress)
		await advanceForkContinuationPastStart(child.escalationGameAddress)

		const before = await readRep(client.account.address)
		await claim(child, parent.escalationGameAddress, 0n)
		assert.strictEqual((await readRep(client.account.address)) - before, inheritedPrincipal, 'the direct child payout preserves the original reporter principal')
		assert.strictEqual(await readCarryTotal(client, child.escalationGameAddress, QuestionOutcome.Yes), 0n, 'the payout consumes all inherited principal')
		await assert.rejects(claim(child, parent.escalationGameAddress, 0n), /Deposit settled/)
	})

	for (const localFirst of [true, false])
		test(`a grandchild-local deposit and a carried child-local deposit with the same index stay distinct (${localFirst ? 'local settlement first' : 'carried claims first'})`, async () => {
			const childLocalDepositor = addressString(TEST_ADDRESSES[1])
			const parent = await deployEscalationGameTestQuestionLedger()
			await depositOnOutcomeViaProofTestQuestionLedger(parent.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 3n * reportBond)
			const child = await continueFrom(parent.escalationGameAddress)
			await depositOnOutcomeViaProofTestQuestionLedger(child.testQuestionLedgerAddress, childLocalDepositor, QuestionOutcome.Yes, reportBond)
			const grandchild = await continueFrom(child.escalationGameAddress)
			await depositOnOutcomeViaProofTestQuestionLedger(grandchild.testQuestionLedgerAddress, client.account.address, QuestionOutcome.Yes, 2n * reportBond)
			await advanceForkContinuationPastStart(grandchild.escalationGameAddress, recursiveResolutionTargetCost)

			const settleLocal = async () => await withdrawLocalDepositViaTestQuestionLedger(grandchild.testQuestionLedgerAddress, 0n, QuestionOutcome.Yes)
			const claimCarried = async () => {
				const before = await readRep(childLocalDepositor)
				await claim(grandchild, child.escalationGameAddress, 0n)
				assert.ok((await readRep(childLocalDepositor)) > before, 'the child-local depositor receives the inherited payout')
				await claim(grandchild, parent.escalationGameAddress, 0n)
			}
			if (localFirst) {
				await settleLocal()
				await claimCarried()
			} else {
				await claimCarried()
				await settleLocal()
			}
			assert.strictEqual(await readCarryTotal(client, grandchild.escalationGameAddress, QuestionOutcome.Yes), 0n, 'every local and carried deposit settles exactly once')
			await assertOutcomeCarryTotalsMatchComponents(grandchild.escalationGameAddress)
		})
})
