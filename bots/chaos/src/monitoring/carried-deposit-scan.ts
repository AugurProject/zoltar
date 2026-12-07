import { escalationDepositId, type ForkedCarryWithdrawalPresenceSnapshot, type ForkedCarryWithdrawalSnapshot } from '../operations/carry-types.ts'
import { getAddress, keccak256, toHex, zeroAddress, type Address, type Hash } from '@zoltar/bot-shared/ethereum'
import { escalationGameAbi, questionLedgerAbi, questionForkerAbi } from '@zoltar/bot-shared/contracts/abi'
import { computeWinningEconomics } from './carry-withdrawal-economics.ts'
import { DISCOVERY_RPC_CONCURRENCY, drainConcurrent, mapWithConcurrency, type ChaosReadClient } from './discovery-client.ts'

const PAGE_SIZE = 30n
/** Claims simulated per scan; the rest rotate in later scans while lifecycle presence stays complete. */
export const CARRIED_DEPOSIT_MAXIMUM_WITHDRAWALS = 32
type CarryOutcome = 0 | 1 | 2
type CarriedDepositRoute = { pool: Address; escalationGame: Address }
type CarriedDepositCandidate = ForkedCarryWithdrawalPresenceSnapshot & { depositor: Address; amountAttoRep: bigint; cumulativeAmountAttoRep: bigint; forker: Address; winningBalanceAttoRep: bigint }

/**
 * Finds the wallet's unconsumed winning claims of deposits that fork continuations carry, using contract reads only:
 * each continuation names the game it continues (`sourceGame`), every game pages its own deposits, and the
 * continuation reports which deposit ids it consumed. An ancestor's universe has forked, so its list is complete.
 */
async function loadCarriedDepositCandidates(client: Pick<ChaosReadClient, 'readContract'>, routes: readonly CarriedDepositRoute[], wallet: Address, blockNumber: bigint, maximumItems: number) {
	let readCount = 0
	function budget(count = 1) {
		readCount += count
		if (readCount > maximumItems) throw new Error('Carried deposit discovery exceeded its configured item limit')
	}
	const depositCache = new Map<string, Promise<{ depositor: Address; amountAttoRep: bigint; cumulativeAmountAttoRep: bigint }[]>>()
	function deposits(game: Address, outcome: CarryOutcome) {
		const key = `${game.toLowerCase()}:${outcome}`
		let value = depositCache.get(key)
		if (value === undefined) {
			value = (async () => {
				budget()
				const count = await client.readContract({ abi: escalationGameAbi, address: game, args: [outcome], blockNumber, functionName: 'getDepositCount' })
				if (count > BigInt(maximumItems)) throw new Error('Carried deposit list exceeds its configured item limit')
				const result = []
				for (let start = 0n; start < count; start += PAGE_SIZE) {
					budget()
					const page = await client.readContract({ abi: escalationGameAbi, address: game, args: [outcome, start, PAGE_SIZE], blockNumber, functionName: 'getDeposits' })
					budget(page.length)
					result.push(...page)
				}
				if (BigInt(result.length) !== count) throw new Error('Carried deposit list is incomplete')
				return result
			})()
			depositCache.set(key, value)
		}
		return value
	}
	const candidates: CarriedDepositCandidate[] = []
	const seenRoutes = new Set<string>()
	for (const route of [...routes].sort((a, b) => a.escalationGame.toLowerCase().localeCompare(b.escalationGame.toLowerCase()))) {
		if (seenRoutes.has(route.escalationGame.toLowerCase())) throw new Error('Duplicate carried deposit game route')
		seenRoutes.add(route.escalationGame.toLowerCase())
		budget()
		const [pool, continuation, sourceGame] = await drainConcurrent([
			client.readContract({ abi: escalationGameAbi, address: route.escalationGame, blockNumber, functionName: 'questionLedger' }),
			client.readContract({ abi: escalationGameAbi, address: route.escalationGame, blockNumber, functionName: 'forkContinuation' }),
			client.readContract({ abi: escalationGameAbi, address: route.escalationGame, blockNumber, functionName: 'sourceGame' }),
		])
		if (pool.toLowerCase() !== route.pool.toLowerCase()) throw new Error('Discovered carried deposit pool differs from storage')
		if (!continuation || sourceGame === zeroAddress) continue
		const forker = await client.readContract({ abi: questionLedgerAbi, address: pool, blockNumber, functionName: 'questionForker' })
		const lineage: Address[] = []
		for (let game: Address = sourceGame; game !== zeroAddress; game = await client.readContract({ abi: escalationGameAbi, address: game, blockNumber, functionName: 'sourceGame' })) {
			budget()
			if (lineage.some(ancestor => ancestor.toLowerCase() === game.toLowerCase()) || game.toLowerCase() === route.escalationGame.toLowerCase()) throw new Error('Carried deposit lineage contains a cycle')
			lineage.push(getAddress(game))
		}
		for (const outcome of [0, 1, 2] as const) {
			budget()
			const state = await client.readContract({ abi: escalationGameAbi, address: route.escalationGame, args: [outcome], blockNumber, functionName: 'getOutcomeState' })
			for (const originGame of lineage) {
				for (const [index, deposit] of (await deposits(originGame, outcome)).entries()) {
					if (deposit.depositor.toLowerCase() !== wallet.toLowerCase()) continue
					const depositId = escalationDepositId(originGame, outcome, BigInt(index))
					budget()
					if (await client.readContract({ abi: escalationGameAbi, address: route.escalationGame, args: [depositId], blockNumber, functionName: 'isConsumed' })) continue
					candidates.push({
						pool: route.pool,
						game: route.escalationGame,
						sourceGame,
						originGame,
						outcome,
						depositIndex: index.toString(),
						depositId: depositId.toString(),
						depositor: deposit.depositor,
						amountAttoRep: deposit.amountAttoRep,
						cumulativeAmountAttoRep: deposit.cumulativeAmountAttoRep,
						forker,
						winningBalanceAttoRep: state.balanceAttoRep,
					})
				}
			}
		}
	}
	return candidates
}

export async function scanCarriedDeposits(context: {
	client: Pick<ChaosReadClient, 'readContract' | 'simulateContract' | 'getBlock'>
	escalationGames: readonly CarriedDepositRoute[]
	wallet: Address
	questionForker: Address
	anchorBlockNumber: bigint
	expectedAnchorHash: Hash
	maximumItems: number
	multicall3?: Address
}) {
	const { client, anchorBlockNumber: blockNumber } = context
	async function authenticateAnchor() {
		const block = await client.getBlock({ blockNumber })
		if (block.number !== blockNumber || block.hash?.toLowerCase() !== context.expectedAnchorHash.toLowerCase()) throw new Error('Carried deposit scan anchor is not canonical')
	}
	await authenticateAnchor()
	const candidates = await loadCarriedDepositCandidates(client, context.escalationGames, context.wallet, blockNumber, context.maximumItems)
	const withdrawalPresence: ForkedCarryWithdrawalPresenceSnapshot[] = candidates.map(candidate => ({ pool: candidate.pool, game: candidate.game, sourceGame: candidate.sourceGame, originGame: candidate.originGame, outcome: candidate.outcome, depositIndex: candidate.depositIndex, depositId: candidate.depositId }))
	// Rotate which bounded subset is simulated so every candidate is eventually verified.
	const start = candidates.length === 0 ? 0 : Number(blockNumber % BigInt(candidates.length))
	const selected = candidates.filter((_, position) => (position - start + candidates.length) % candidates.length < CARRIED_DEPOSIT_MAXIMUM_WITHDRAWALS)
	const bindingCapitalByGame = new Map<string, Promise<bigint>>()
	const verified = await mapWithConcurrency(selected, Math.min(2, DISCOVERY_RPC_CONCURRENCY), async (candidate): Promise<ForkedCarryWithdrawalSnapshot | undefined> => {
		if (candidate.forker.toLowerCase() !== context.questionForker.toLowerCase()) throw new Error('Carried deposit pool uses an unexpected forker')
		const [poolState, resolved, initialized, resolution, poolOutcome] = await drainConcurrent([
			client.readContract({ abi: questionLedgerAbi, address: candidate.pool, blockNumber, functionName: 'systemState' }),
			client.readContract({ abi: questionLedgerAbi, address: candidate.pool, blockNumber, functionName: 'isEscalationResolved' }),
			client.readContract({ abi: escalationGameAbi, address: candidate.game, blockNumber, functionName: 'forkCarryInitialized' }),
			client.readContract({ abi: escalationGameAbi, address: candidate.game, blockNumber, functionName: 'getFinalQuestionResolution' }),
			client.readContract({ abi: questionForkerAbi, address: context.questionForker, args: [candidate.pool], blockNumber, functionName: 'getQuestionOutcome' }),
		])
		if (Number(poolState) !== 0 || !resolved || !initialized || Number(resolution) !== candidate.outcome || Number(poolOutcome) !== candidate.outcome) return undefined
		const claim = { originGame: candidate.originGame, depositIndex: BigInt(candidate.depositIndex) }
		const key = candidate.game.toLowerCase()
		let gameBindingCapital = bindingCapitalByGame.get(key)
		if (gameBindingCapital === undefined) {
			gameBindingCapital = client.readContract({ abi: escalationGameAbi, address: candidate.game, blockNumber, functionName: 'getBindingCapitalAttoRep' })
			bindingCapitalByGame.set(key, gameBindingCapital)
		}
		const [bindingCapital, gameWithdrawal, simulation] = await drainConcurrent([
			gameBindingCapital,
			client.simulateContract({ abi: escalationGameAbi, address: candidate.game, account: candidate.pool, args: [claim.originGame, candidate.outcome, claim.depositIndex], blockNumber, functionName: 'withdrawCarriedDeposit' }),
			client.simulateContract({ abi: questionLedgerAbi, address: candidate.pool, account: context.wallet, args: [candidate.outcome, [claim]], blockNumber, functionName: 'withdrawForkedEscalationDeposits' }),
		])
		const economics = computeWinningEconomics({
			bindingCapitalAttoRep: bindingCapital,
			cumulativeAmountAttoRep: candidate.cumulativeAmountAttoRep,
			depositAmountAttoRep: candidate.amountAttoRep,
			winningOutcomeBalanceAttoRep: candidate.winningBalanceAttoRep,
		})
		const [depositor, amountToWithdrawAttoRep, originalDepositAmountAttoRep] = gameWithdrawal.result
		if (simulation.result !== undefined || depositor.toLowerCase() !== candidate.depositor.toLowerCase() || originalDepositAmountAttoRep !== candidate.amountAttoRep || amountToWithdrawAttoRep !== economics.amountToWithdrawAttoRep) throw new Error('Carried deposit withdrawal simulation differs from derived economics')
		return {
			pool: candidate.pool,
			game: candidate.game,
			sourceGame: candidate.sourceGame,
			originGame: candidate.originGame,
			outcome: candidate.outcome,
			depositor: candidate.depositor,
			amountAttoRep: candidate.amountAttoRep.toString(),
			depositIndex: candidate.depositIndex,
			depositId: candidate.depositId,
			amountToWithdrawAttoRep: economics.amountToWithdrawAttoRep.toString(),
			burnAmountAttoRep: economics.burnAmountAttoRep.toString(),
			preflightExpectedResult: '0x',
		}
	})
	await authenticateAnchor()
	const withdrawals = verified.filter(candidate => candidate !== undefined)
	return { complete: true, withdrawalPresence, withdrawals, withdrawalCandidateCount: candidates.length, digest: keccak256(toHex(JSON.stringify({ withdrawalPresence, withdrawals }))) }
}
