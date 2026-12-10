import { beforeAll, test, expect } from 'bun:test'
import { encodeDeployData, type Address } from '@zoltar/core-shared/evm/ethereum'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { deployContract } from '../../testSupport/deployContract'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { test_statoblast_EscalationGameMathHarness_EscalationGameMathHarness as artifact } from '../../types/contractArtifact'

const node = useIsolatedAnvilNode()
let client: WriteClient
let address: Address
beforeAll(async () => {
	const evm = node.getAnvilWindowEthereum()
	await setupTestAccounts(evm)
	client = createWriteClient(evm, TEST_ADDRESSES[0])
	address = await deployContract(client, encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}` }))
	await node.setBaselineSnapshot()
})
test('ordinary resolution follows the median boundary on every small labeled balance vector', async () => {
	for (const a of [0n, 1n, 2n, 7n, 37n])
		for (const b of [0n, 1n, 2n, 7n, 37n])
			for (const c of [0n, 1n, 2n, 7n, 37n]) {
				const v = [a, b, c] as const,
					sorted = [...v].sort((x, y) => Number(x - y)),
					median = sorted[1]
				if (median === undefined || sorted[2] === undefined) throw new Error('Missing outcome balance')
				expect(await client.readContract({ abi: artifact.abi, address, functionName: 'medianBalanceAttoRep', args: [v] })).toBe(median)
				for (const cost of new Set([0n, median > 0n ? median - 1n : 0n, median, median + 1n, sorted[2], sorted[2] + 1n])) {
					let expected = 3
					if (cost > median) {
						if (sorted[2] === 0n) expected = 0
						else if (sorted[2] > median) expected = v.indexOf(sorted[2])
					}
					expect(await client.readContract({ abi: artifact.abi, address, functionName: 'resolveQuestion', args: [v, cost] })).toBe(BigInt(expected))
					expect(await client.readContract({ abi: artifact.abi, address, functionName: 'hasReachedNonDecision', args: [v, cost] })).toBe(median >= cost)
				}
			}
})
test('ordinary payout and burn split exactly at any boundary, including reward-cap and haircut dust', async () => {
	for (const w of [1n, 5n, 19n, 237n, 10n ** 19n + 11n])
		for (const b of [0n, 1n, w / 3n, (w * 2n) / 3n, w]) {
			const cap = b + b / 2n
			const cuts = [...new Set([0n, 1n, w / 3n, w / 2n, cap - 1n, cap, cap + 1n, w - 1n, w].filter(v => v >= 0n && v <= w))].sort((x, y) => Number(x - y))
			const [wholeP, wholeB] = await client.readContract({ abi: artifact.abi, address, functionName: 'computeOrdinaryWinningWithdrawal', args: [w, w, b, w] })
			let prev = 0n,
				paid = 0n,
				burn = 0n
			for (const end of cuts) {
				const [p, c] = await client.readContract({ abi: artifact.abi, address, functionName: 'computeOrdinaryWinningWithdrawal', args: [end - prev, end, b, w] })
				paid += p
				burn += c
				prev = end
			}
			expect(paid).toBe(wholeP)
			expect(burn).toBe(wholeB)
		}
})

test('threshold decisions preserve full-width balances, equality, and zero thresholds', async () => {
	const maximum = (1n << 256n) - 1n
	for (const a of [0n, 1n, maximum / 2n, maximum])
		for (const b of [0n, 1n, maximum / 2n, maximum])
			for (const c of [0n, 1n, maximum / 2n, maximum]) {
				const balances = [a, b, c] as const
				const sorted = [...balances].sort((left, right) => (left < right ? -1 : Number(left > right)))
				const median = sorted[1]
				if (median === undefined) throw new Error('Missing median balance')
				expect(await client.readContract({ abi: artifact.abi, address, functionName: 'medianBalanceAttoRep', args: [balances] })).toBe(median)
				for (const threshold of new Set([0n, 1n, a, b, c, maximum])) {
					const nonDecision = balances.filter(balance => balance >= threshold).length >= 2
					const maximumBalance = balances.reduce((highest, balance) => (balance > highest ? balance : highest), 0n)
					const leaderCount = balances.filter(balance => balance === maximumBalance).length
					expect(await client.readContract({ abi: artifact.abi, address, functionName: 'strictLeader', args: [balances] })).toBe(BigInt(leaderCount === 1 ? balances.indexOf(maximumBalance) : 3))
					let expected = 3
					if (!nonDecision) {
						if (maximumBalance === 0n) expected = 0
						else if (leaderCount === 1) expected = balances.indexOf(maximumBalance)
					}
					expect(await client.readContract({ abi: artifact.abi, address, functionName: 'resolveQuestion', args: [balances, threshold] })).toBe(BigInt(expected))
					expect(await client.readContract({ abi: artifact.abi, address, functionName: 'hasReachedNonDecision', args: [balances, threshold] })).toBe(nonDecision)
				}
			}
})

test('deposit tie trimming matches the capped-deposit model for every selected outcome', async () => {
	const maximum = (1n << 256n) - 1n
	for (const balances of [
		[0n, 1n, 7n],
		[7n, 7n, 0n],
		[maximum - 3n, maximum - 2n, maximum - 1n],
	] as const) {
		for (const [outcome, current] of balances.entries()) {
			for (const threshold of new Set([current, ...balances.filter(balance => balance >= current), maximum])) {
				for (const requested of new Set([1n, 7n, threshold - current, maximum])) {
					const accepted = requested < threshold - current ? requested : threshold - current
					const result = current + accepted
					const maximumBefore = balances.reduce((highest, balance) => (balance > highest ? balance : highest), 0n)
					const otherHasMaximum = balances.some((balance, index) => index !== outcome && balance === maximumBefore)
					const trim = result === maximumBefore && otherHasMaximum && maximumBefore < threshold ? 1n : 0n
					const read = () => client.readContract({ abi: artifact.abi, address, functionName: 'computeAcceptedDepositAmount', args: [BigInt(outcome), requested, threshold, balances] })
					if (accepted < trim) await expect(read()).rejects.toThrow()
					else {
						const [actualAccepted, actualBalance] = await read()
						expect(actualAccepted).toBe(accepted - trim)
						expect(actualBalance).toBe(result - trim)
					}
				}
			}
		}
	}
})
