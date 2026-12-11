import { reportErrors, unexpectedResponse } from '../copy/protocolErrors.js'
import { zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_escalation_EscalationGame_EscalationGame, statoblast_questions_QuestionLedger_QuestionLedger } from '../contractArtifact.js'
import { abbreviateAddress, sameAddress } from '@zoltar/ui-core-shared/lib/address.js'
import type { ReadClient, ReportingOutcomeKey, WriteClient } from '@zoltar/ui-core-shared/types/contracts.js'
import type { CarriedDepositClaim, ImportedEscalationDeposit } from '../types/contracts.js'
import { readRequiredMulticall, writeContractAndWait } from '@zoltar/ui-zoltar-shared/protocol/core.js'
import { requireAddressValue, requireArrayValue, requireBigintValue, requireObjectValue } from './decoders.js'
import { getReportingOutcomeValue } from '@zoltar/ui-core-shared/lib/contractEnums.js'
import { executeForkAuctionAction, readQuestionLedgerUniverseId } from './questionLedgerActions.js'
import { claimStateChanged } from './claimActionState.js'
import { withClaimReadContext } from './claimReadContext.js'
import { CONTRACT_PAGE_SIZE } from './pagination.js'
import { escalationDepositId } from './reportingDepositSearch.js'
import * as copy from '../copy/reporting.js'
import { ABIS } from '@zoltar/ui-core-shared/abis.js'
import { rep } from '@zoltar/ui-core-shared/copy/common.js'
import { formatCurrencyBalanceWithUnit } from '@zoltar/ui-core-shared/lib/formatters.js'

type ReadContract = Pick<ReadClient, 'readContract'>
const gameAbi = statoblast_escalation_EscalationGame_EscalationGame.abi

export async function readForkContinuation(client: ReadContract, escalationGameAddress: Address, blockNumber?: bigint) {
	return await client.readContract({ abi: gameAbi, address: escalationGameAddress, functionName: 'forkContinuation', args: [], ...(blockNumber === undefined ? {} : { blockNumber }) })
}

export async function readEscalationOutcomeState(client: ReadContract, escalationGameAddress: Address, outcome: ReportingOutcomeKey, blockNumber?: bigint) {
	return await client.readContract({ abi: gameAbi, address: escalationGameAddress, functionName: 'getOutcomeState', args: [getReportingOutcomeValue(outcome)], ...(blockNumber === undefined ? {} : { blockNumber }) })
}

/** The games a continuation carries deposits from: its source, that game's source, and so on. Only continuations have a source. */
async function readCarryLineage(client: ReadContract, escalationGameAddress: Address) {
	const lineage: Address[] = []
	let game = await client.readContract({ abi: gameAbi, address: escalationGameAddress, functionName: 'sourceGame', args: [] })
	while (game !== zeroAddress) {
		if (lineage.some(ancestor => sameAddress(ancestor, game)) || sameAddress(game, escalationGameAddress)) throw new Error(reportErrors.repeatedDeposit)
		lineage.push(game)
		game = await client.readContract({ abi: gameAbi, address: game, functionName: 'sourceGame', args: [] })
	}
	return lineage
}

function requireDeposit(value: unknown, context: string) {
	const deposit = requireObjectValue(value, context)
	if (!('depositor' in deposit && 'amountAttoRep' in deposit && 'cumulativeAmountAttoRep' in deposit)) throw new Error(unexpectedResponse(context))
	return {
		depositor: requireAddressValue(deposit.depositor, context),
		amountAttoRep: requireBigintValue(deposit.amountAttoRep, context),
		cumulativeAmountAttoRep: requireBigintValue(deposit.cumulativeAmountAttoRep, context),
	}
}

async function readDepositorDeposits(client: ReadContract, game: Address, outcome: ReportingOutcomeKey, depositor: Address, count: bigint, onPage: (read: bigint) => void) {
	const found: { depositIndex: bigint; deposit: ReturnType<typeof requireDeposit> }[] = []
	for (let start = 0n; start < count; start += CONTRACT_PAGE_SIZE) {
		const page = requireArrayValue(await client.readContract({ abi: gameAbi, address: game, functionName: 'getDeposits', args: [getReportingOutcomeValue(outcome), start, CONTRACT_PAGE_SIZE] }), 'inherited deposits')
		for (const [offset, value] of page.entries()) {
			const deposit = requireDeposit(value, 'inherited deposit')
			if (sameAddress(deposit.depositor, depositor)) found.push({ depositIndex: start + BigInt(offset), deposit })
		}
		onPage(BigInt(page.length))
		if (BigInt(page.length) < CONTRACT_PAGE_SIZE) break
	}
	return found
}

export type ParentClaimPreparation = {
	/** Wraps reads of ancestor games, which are frozen once their universe forks, so a caller may cache them. */
	read: (client: ReadContract) => ReadContract
	onProgress: (outcome: ReportingOutcomeKey, completed: bigint, total: bigint) => void
}

/** Lists `depositor`'s unclaimed deposits on `outcome` that `childEscalationGameAddress` carries from ancestor games, using contract reads only. */
async function loadCarriedDeposits(client: ReadContract, childEscalationGameAddress: Address, outcome: ReportingOutcomeKey, depositor: Address, preparation?: ParentClaimPreparation): Promise<ImportedEscalationDeposit[]> {
	const ancestors = preparation?.read(client) ?? client
	const lineage = await readCarryLineage(ancestors, childEscalationGameAddress)
	const counts = await Promise.all(lineage.map(game => ancestors.readContract({ abi: gameAbi, address: game, functionName: 'getDepositCount', args: [getReportingOutcomeValue(outcome)] })))
	const total = counts.reduce((sum, count) => sum + count, 0n)
	let completed = 0n
	preparation?.onProgress(outcome, completed, total)
	const deposits: ImportedEscalationDeposit[] = []
	for (const [position, originGame] of lineage.entries()) {
		const found = await readDepositorDeposits(ancestors, originGame, outcome, depositor, counts[position] ?? 0n, read => {
			completed += read
			preparation?.onProgress(outcome, completed < total ? completed : total, total)
		})
		for (const { depositIndex, deposit } of found) {
			const depositId = escalationDepositId(originGame, outcome, depositIndex)
			// Consumption of a carried deposit is recorded in the continuation that pays it, never in the ancestor.
			if (await client.readContract({ abi: gameAbi, address: childEscalationGameAddress, functionName: 'isConsumed', args: [depositId] })) continue
			const claimIdentity: CarriedDepositClaim = { escalationGame: childEscalationGameAddress, outcome, originGame, depositIndex, depositId, ...deposit }
			deposits.push({ ...deposit, originGame, depositIndex, depositId, claimIdentity })
		}
	}
	preparation?.onProgress(outcome, total, total)
	return deposits
}

export async function loadForkCarriedEscalationDeposits(client: Parameters<typeof withClaimReadContext>[0], childEscalationGameAddress: Address, outcome: ReportingOutcomeKey, depositor: Address, preparation?: ParentClaimPreparation): Promise<ImportedEscalationDeposit[]> {
	return await withClaimReadContext(client, context => loadCarriedDeposits(context, childEscalationGameAddress, outcome, depositor, preparation))
}

/** Rechecks each claim against the question's current game: it must still be carried and unclaimed, and belong to `depositor`. */
export async function verifyForkCarriedEscalationClaims(client: Parameters<typeof withClaimReadContext>[0], questionLedgerAddress: Address, depositor: Address, claims: readonly CarriedDepositClaim[]) {
	await withClaimReadContext(client, async context => {
		const childEscalationGameAddress = await context.readContract({ address: questionLedgerAddress, abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, functionName: 'escalationGame', args: [] })
		if (childEscalationGameAddress === zeroAddress) throw new Error(copy.inheritedClaimChildReportingUnavailable)
		const lineage = await readCarryLineage(context, childEscalationGameAddress)
		const seen = new Set<string>()
		for (const claim of claims) {
			if (!sameAddress(claim.escalationGame, childEscalationGameAddress) || !lineage.some(game => sameAddress(game, claim.originGame))) throw new Error(copy.inheritedDepositUnavailable(claim.depositIndex, abbreviateAddress(claim.originGame)))
			const deposit = requireDeposit(await context.readContract({ abi: gameAbi, address: claim.originGame, functionName: 'getDeposit', args: [getReportingOutcomeValue(claim.outcome), claim.depositIndex] }), 'inherited deposit')
			if (!sameAddress(deposit.depositor, depositor) || deposit.amountAttoRep !== claim.amountAttoRep) throw new Error(copy.inheritedClaimDepositChanged)
			const key = claim.depositId.toString()
			if (seen.has(key) || (await context.readContract({ abi: gameAbi, address: childEscalationGameAddress, functionName: 'isConsumed', args: [claim.depositId] }))) throw claimStateChanged(copy.inheritedDepositAlreadyClaimed(claim.depositIndex, abbreviateAddress(claim.originGame)))
			seen.add(key)
		}
	})
}

export async function withdrawForkedEscalationDeposits(client: WriteClient, questionLedgerAddress: Address, outcome: ReportingOutcomeKey, claims: readonly Pick<CarriedDepositClaim, 'depositor' | 'originGame' | 'depositIndex'>[]) {
	const universeId = await readQuestionLedgerUniverseId(client, questionLedgerAddress)
	const claim = {
		address: questionLedgerAddress,
		abi: statoblast_questions_QuestionLedger_QuestionLedger.abi,
		functionName: 'withdrawForkedEscalationDeposits',
		reviewTitle: claims.length === 1 ? copy.settleInheritedClaim : copy.settleInheritedClaims,
		args: [getReportingOutcomeValue(outcome), claims.map(({ originGame, depositIndex }) => ({ originGame, depositIndex }))],
	} as const
	let rows: readonly { label: string; value: string }[] = []
	client.onTransactionPlan?.([
		{
			...claim,
			contractAddress: questionLedgerAddress,
			readReviewRows: () => rows,
			validateBeforeSubmit: async () => {
				const owner = client.account.address
				if (claims.some(item => !sameAddress(item.depositor, owner))) throw new Error(copy.inheritedClaimDepositChanged)
				const repToken = await client.readContract({ address: questionLedgerAddress, abi: claim.abi, functionName: 'repToken' })
				const balance = { address: repToken, abi: ABIS.mainnet.erc20, functionName: 'balanceOf', args: [owner] } as const
				// The ledger pays the depositor regardless of caller. One eth_call runs the whole
				// claim batch and measures its wallet effect without repeating the ancestor scan.
				const [before, , after] = await readRequiredMulticall(client, [balance, claim, balance])
				const formatRep = (amount: bigint) => formatCurrencyBalanceWithUnit(amount, rep)
				rows = [
					{ label: copy.claimPayoutReviewLabel, value: formatRep(after - before) },
					{ label: copy.walletRepReviewLabel, value: `${formatRep(before)} → ${formatRep(after)}` },
				]
			},
		},
	])
	return await executeForkAuctionAction('settleForkedEscalation', questionLedgerAddress, universeId, async () => await writeContractAndWait(client, () => claim))
}
