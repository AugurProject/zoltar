import { reportErrors } from '../copy/protocolErrors.js'
import { getBrowserStorage } from '@zoltar/ui-core-shared/lib/browserStorage.js'
import { localEntityScopeForNetwork, parseStoredValue, serializeStoredValue } from '@zoltar/ui-core-shared/lib/localEntityStore.js'
import { isStoredRecord } from '@zoltar/ui-core-shared/lib/storedValueReader.js'
import type { NetworkProfile } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { getReportingOutcomeValue } from '@zoltar/ui-core-shared/lib/contractEnums.js'
import { sameAddress } from '@zoltar/ui-core-shared/lib/address.js'
import { readRequiredMulticall, readOptionalMulticall } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import type { ReadClient } from '@zoltar/ui-core-shared/types/contracts.js'
import { statoblast_escalation_EscalationGame_EscalationGame as gameArtifact } from '../contractArtifact.js'
import { depositSearchLagging } from '../copy/reportingDeposits.js'
import { locatedDepositKey, type LocatedDeposit } from './reportingDeposits.js'
import { isHex, type Address, type Hash } from '@zoltar/core-shared/evm/ethereum'

const pageSize = 30n
const confirmationDepth = 3n
type DepositSide = Omit<LocatedDeposit, 'index'>
export type DepositSearchCursor = { block: bigint; hash: Hash; nextIndex: bigint }

/** One id for a deposit in every game that holds or carries it: game address | outcome | index in that game's list. */
export function escalationDepositId(game: Address, outcome: LocatedDeposit['outcome'], depositIndex: bigint) {
	return (BigInt(game) << 96n) | (BigInt(getReportingOutcomeValue(outcome)) << 88n) | depositIndex
}

/** Deposits as the game accepted them; a claim or settlement does not change them (see `reportingDepositConsumedRead`). */
export function reportingDepositRead(game: Address, outcome: LocatedDeposit['outcome'], start: bigint, count: bigint) {
	return { abi: gameArtifact.abi, address: game, functionName: 'getDeposits', args: [getReportingOutcomeValue(outcome), start, count] } as const
}

export function reportingDepositConsumedRead(game: Address, outcome: LocatedDeposit['outcome'], depositIndex: bigint) {
	return { abi: gameArtifact.abi, address: game, functionName: 'isConsumed', args: [escalationDepositId(game, outcome, depositIndex)] } as const
}

export function reportingPrincipalRead(game: Address, side: Pick<DepositSide, 'depositor' | 'outcome'>) {
	return { abi: gameArtifact.abi, address: game, functionName: 'getLocalUnresolvedPrincipalByVaultAndOutcome', args: [side.depositor, getReportingOutcomeValue(side.outcome)] } as const
}

export async function readLocatedReportingDeposits(client: Pick<ReadClient, 'multicall'>, game: Address, side: DepositSide, located: readonly LocatedDeposit[], blockNumber: bigint) {
	const original = new Map(located.filter(deposit => sameAddress(deposit.pool, side.pool) && sameAddress(deposit.depositor, side.depositor) && deposit.questionId === side.questionId && deposit.universeId === side.universeId && deposit.outcome === side.outcome).map(deposit => [deposit.index, deposit.originalAttoRep]))
	const indexes = [...original.keys()]
	const [total, ...results] = await readRequiredMulticall(client, [reportingPrincipalRead(game, side), ...indexes.map(index => reportingDepositRead(game, side.outcome, index, 1n))], blockNumber)
	const consumed =
		indexes.length === 0
			? []
			: await readRequiredMulticall(
					client,
					indexes.map(index => reportingDepositConsumedRead(game, side.outcome, index)),
					blockNumber,
				)
	const deposits = results.flatMap(([deposit], offset) => {
		const depositIndex = indexes[offset]
		if (deposit === undefined || depositIndex === undefined || !sameAddress(deposit.depositor, side.depositor)) return []
		// Zero principal for the depositor means every deposit on this outcome is resolved, including a settled ordinary game's losing side.
		const amountAttoRep = total === 0n || consumed[offset] === true ? 0n : deposit.amountAttoRep
		return [{ ...deposit, amountAttoRep, depositIndex, originalAttoRep: original.get(depositIndex) }]
	})
	return { total, deposits }
}

/** Searches two bounded pages. The caller can keep the live position in memory and save only the confirmed cursor. */
export async function searchReportingDepositsPage(client: Pick<ReadClient, 'getBlock' | 'multicall'>, game: Address, side: DepositSide, position?: DepositSearchCursor) {
	const head = await client.getBlock()
	if (head.number === undefined || head.hash === undefined) throw new Error(reportErrors.searchBlock)
	const blockNumber = head.number
	if (position !== undefined && blockNumber < position.block) throw new Error(depositSearchLagging)
	const safeBlockNumber = blockNumber > confirmationDepth ? blockNumber - confirmationDepth : 0n
	const safeBlock = safeBlockNumber === blockNumber ? head : await client.getBlock({ blockNumber: safeBlockNumber })
	let previousBlock: typeof head | undefined
	if (position !== undefined) {
		if (position.block === blockNumber) previousBlock = head
		else if (position.block === safeBlockNumber) previousBlock = safeBlock
		else previousBlock = await client.getBlock({ blockNumber: position.block })
	}
	const isContinuation = position !== undefined && previousBlock?.hash === position.hash
	const start = isContinuation ? position.nextIndex : 0n
	const lengthRead = { abi: gameArtifact.abi, address: game, functionName: 'getDepositCount', args: [getReportingOutcomeValue(side.outcome)] } as const
	const [firstPage, secondPage, totalDeposits] = await readOptionalMulticall(client, [reportingDepositRead(game, side.outcome, start, pageSize), reportingDepositRead(game, side.outcome, start + pageSize, pageSize), lengthRead], blockNumber)
	if (firstPage.status === 'failure') throw firstPage.error
	if (secondPage.status === 'failure') throw secondPage.error
	const first = firstPage.result
	const second = secondPage.result
	const safeCount = safeBlockNumber === blockNumber ? totalDeposits : (await readOptionalMulticall(client, [lengthRead], safeBlockNumber))[0]
	const checkedHead = await client.getBlock({ blockNumber })
	const checkedSafeBlock = safeBlockNumber === blockNumber ? checkedHead : await client.getBlock({ blockNumber: safeBlockNumber })
	if (checkedHead.hash !== head.hash || checkedSafeBlock.hash !== safeBlock.hash) throw new Error(reportErrors.searchChainChanged)
	const nextIndex = start + BigInt(first.length + second.length)
	const candidates = [...first, ...second].flatMap((deposit, offset) => (sameAddress(deposit.depositor, side.depositor) ? [{ deposit, index: start + BigInt(offset) }] : []))
	// Deposits are returned as accepted; claims and settlement are recorded separately.
	const statuses = candidates.length === 0 ? [] : await readOptionalMulticall(client, [reportingPrincipalRead(game, side), ...candidates.map(({ index }) => reportingDepositConsumedRead(game, side.outcome, index))], blockNumber)
	const [principal, ...consumed] = statuses.map(status => {
		if (status.status === 'failure') throw status.error
		return status.result
	})
	const matches = principal === 0n ? [] : candidates.flatMap(({ deposit, index }, offset) => (consumed[offset] !== false ? [] : [{ deposit: { ...side, index, originalAttoRep: deposit.amountAttoRep }, principal: deposit.amountAttoRep }]))
	const safeIndex = safeCount.status === 'success' && safeCount.result < nextIndex ? safeCount.result : nextIndex
	return {
		matches,
		restarted: position !== undefined && !isContinuation,
		totalDeposits: totalDeposits.status === 'success' ? totalDeposits.result : undefined,
		end: second.length < Number(pageSize),
		position: { block: blockNumber, hash: head.hash, nextIndex },
		confirmed: safeCount.status === 'success' && safeBlock.hash !== undefined ? { block: safeBlockNumber, hash: safeBlock.hash, nextIndex: safeIndex } : undefined,
	}
}

export function reportingDepositCursorStore(profile: NetworkProfile, side: DepositSide) {
	const { network, persistence } = localEntityScopeForNetwork(profile, 'statoblast', 'question')
	const storage = getBrowserStorage(persistence === 'session' ? 'sessionStorage' : 'localStorage')
	const key = `zoltar-ui:statoblast:deposit-cursor:v1:${network}:${locatedDepositKey({ ...side, index: 0n })}`
	return {
		read: (): DepositSearchCursor | undefined => {
			try {
				const text = storage?.getItem(key)
				if (text === undefined || text === null) return undefined
				const cursor = parseStoredValue(text)
				if (!isStoredRecord(cursor)) return undefined
				const { block, hash, nextIndex } = cursor
				if (typeof block !== 'bigint' || block < 0n || typeof nextIndex !== 'bigint' || nextIndex < 0n || typeof hash !== 'string' || hash.length !== 66 || !hash.startsWith('0x') || !isHex(hash, { strict: true })) return undefined
				return { block, hash: `0x${hash.slice(2)}`, nextIndex }
			} catch (error) {
				if (error instanceof SyntaxError || error instanceof DOMException) return undefined
				throw error
			}
		},
		write: (cursor: DepositSearchCursor | undefined) => {
			try {
				if (cursor === undefined) storage?.removeItem(key)
				else storage?.setItem(key, serializeStoredValue(cursor))
			} catch (error) {
				if (!(error instanceof DOMException)) throw error
			}
		},
	}
}
