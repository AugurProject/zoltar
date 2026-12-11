/// <reference types="bun-types" />

import { describe, expect, test } from 'bun:test'
import { decodeFunctionData, getAddress, keccak256, zeroAddress, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { approveOwnForkAdmission, approveReportingRep, forkWithOwnEscalationGame, loadOwnForkAdmission, loadReportingDetails, reportOutcomeInQuestionLedger, withdrawEscalationFromQuestionLedger } from '@zoltar/ui-statoblast-shared/protocol/reporting.js'
import { loadForkCarriedEscalationDeposits, verifyForkCarriedEscalationClaims, withdrawForkedEscalationDeposits } from '@zoltar/ui-statoblast-shared/protocol/reportingCarriedClaims.js'
import { escalationDepositId } from '@zoltar/ui-statoblast-shared/protocol/reportingDepositSearch.js'
import { statoblast_questions_QuestionLedger_QuestionLedger } from '@zoltar/ui-statoblast-shared/contractArtifact.js'
import type { TransactionPlanStep, TransactionRequestPreview } from '@zoltar/ui-core-shared/wallet/chainBackend.js'
import type { EscalationSide } from '@zoltar/ui-statoblast-shared/types/contracts.js'
import { asWriteClient, createBlockWithTimestamp, createMockWriteClient, createMulticallStub, createReadContractStub, getContractFunctionName, mockTransactionHash } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { testDouble } from '@zoltar/ui-core-shared/tests/testUtils/testDouble.js'
import * as securityPoolCopy from '@zoltar/ui-statoblast-shared/copy/securityPool.js'

const questionLedgerAddress = getAddress('0x00000000000000000000000000000000000000a1')
const vaultAddress = getAddress('0x00000000000000000000000000000000000000c1')
const alternateQuestionLedgerAddress = getAddress('0x00000000000000000000000000000000000000a2')
const escalationGameAddress = getAddress('0x00000000000000000000000000000000000000e6')
const zoltarAddress = getAddress('0x00000000000000000000000000000000000000e7')
const repTokenAddress = getAddress('0x00000000000000000000000000000000000000e8')
const questionEndTime = 1n
const missingForkContinuationGetterMessage = 'The contract function "forkContinuation" returned no data ("0x"). The contract does not have the function "forkContinuation".'

// Mocks the reads behind loadReportingDetails for an active escalation game; deposit pages come from the supplied reader.
function createActiveReportingClient(getDeposits: (outcomeIndex: number, startIndex: bigint) => unknown, continuation?: { resumedAt: bigint; fixedOutcome: number }) {
	const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
	return testDouble<Parameters<typeof loadReportingDetails>[0]>({
		getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
		getBlockNumber: async () => 88n,
		getCode: async () => '0x1234' as Hex,
		multicall: createMulticallStub(async request => {
			const functionName = getContractFunctionName(request.contracts[0])
			if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
			if (functionName === 'questions') return [questionTuple, 10n]
			if (functionName === 'startBondAttoRep') return [7n, 50n, 12n, 22n, 11n, [1n, 14n, 3n], 150n, 3n, 0n, false]
			throw new Error(`Unexpected multicall contract: ${functionName}`)
		}),
		readContract: createReadContractStub(async request => {
			if (request.functionName === 'startBondAttoRep') return 7n
			if (request.functionName === 'nonDecisionThresholdAttoRep') return 50n
			if (request.functionName === 'startTime') return 12n
			if (request.functionName === 'totalCostAttoRep') return 22n
			if (request.functionName === 'getBindingCapitalAttoRep') return 11n
			if (request.functionName === 'getOutcomeState') {
				const args = request.args
				if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected outcome state args')
				return { balance: [1n, 14n, 3n][args[0]] ?? 0n }
			}
			if (request.functionName === 'getEscalationGameEndDate') return 150n
			if (request.functionName === 'finalAfter') return continuation !== undefined && continuation.resumedAt === 0n ? 2n ** 256n - 1n : 150n
			if (request.functionName === 'getQuestionOutcome') return 3
			if (request.functionName === 'getForkTime') return 0n
			if (request.functionName === 'canTriggerOwnFork') return continuation === undefined || continuation.fixedOutcome === 3
			if (request.functionName === 'hasReachedNonDecision') return true
			if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
			if (request.functionName === 'getForkThresholdAttoRep') return 100n
			if (request.functionName === 'escalationGame') return escalationGameAddress
			if (request.functionName === 'forkContinuation') return continuation !== undefined
			if (request.functionName === 'forkResumed') return (continuation?.resumedAt ?? 0n) !== 0n
			if (request.functionName === 'fixedQuestionOutcome') return continuation?.fixedOutcome ?? 3
			if (request.functionName === 'getDeposits') {
				const args = request.args
				if (!Array.isArray(args) || typeof args[0] !== 'number' || typeof args[1] !== 'bigint') throw new Error('Expected deposit outcome args')
				return getDeposits(args[0], args[1])
			}
			throw new Error(`Unexpected readContract function: ${request.functionName}`)
		}),
	})
}

describe('reporting protocol client', () => {
	test('blocks an unresumed continuation and a fixed inherited game', async () => {
		const waiting = await loadReportingDetails(
			createActiveReportingClient(() => [], { resumedAt: 0n, fixedOutcome: 3 }),
			questionLedgerAddress,
			undefined,
		)
		expect(waiting.reportingBlockedReason).toBe('Resume the continuation game before reporting.')
		// No deadline means no curve start yet, not a start at the uint256 sentinel.
		if (waiting.status === 'not-started') throw new Error('Expected an active reporting game')
		expect(waiting.activationTime).toBeUndefined()
		const fixed = await loadReportingDetails(
			createActiveReportingClient(() => [], { resumedAt: 10n, fixedOutcome: 1 }),
			questionLedgerAddress,
			undefined,
		)
		expect(fixed.reportingBlockedReason).toBe('This branch inherits a fixed question outcome; new reports are closed.')
		expect(fixed.canTriggerOwnFork).toBe(false)
		const resumed = await loadReportingDetails(
			createActiveReportingClient(() => [], { resumedAt: 10n, fixedOutcome: 3 }),
			questionLedgerAddress,
			undefined,
		)
		expect(resumed.reportingBlockedReason).toBeUndefined()
	})

	test('blocks the first report when a child inherits its fixed outcome before finalization', async () => {
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
			getBlockNumber: async () => 88n,
			multicall: createMulticallStub(async request => {
				if (getContractFunctionName(request.contracts[0]) === 'questionId') return [1n, zeroAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, alternateQuestionLedgerAddress]
				return [questionTuple, 10n]
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'isEscalationResolved') return true
				throw new Error(`Unexpected read ${request.functionName}`)
			}),
		})
		const details = await loadReportingDetails(client, questionLedgerAddress, undefined)
		expect(details.status).toBe('not-started')
		expect(details.questionOutcome).toBe('none')
		expect(details.reportingBlockedReason).toBe('This branch inherits a fixed question outcome; new reports are closed.')
	})

	test('reads every game value of the snapshot at the snapshot block', async () => {
		const base = createActiveReportingClient(() => [])
		const gameReads: Array<[string, bigint | undefined]> = []
		const client = {
			...base,
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 77n }),
			getBlockNumber: async () => {
				throw new Error('The snapshot block is already known')
			},
			readContract: createReadContractStub(async request => {
				const blockNumber = 'blockNumber' in request && typeof request.blockNumber === 'bigint' ? request.blockNumber : undefined
				if (request.address === escalationGameAddress) gameReads.push([request.functionName, blockNumber])
				// An inherited game started before the branch: its deadline maps 1000 seconds later on the native clock.
				if (request.functionName === 'getEscalationGameEndDate') return 1150n
				return base.readContract(request)
			}),
		}
		const details = await loadReportingDetails(client, questionLedgerAddress, undefined)
		if (details.status === 'not-started') throw new Error('Expected an active reporting game')
		expect(details.activationTime).toBe(1012n)
		const snapshotReads = ['startTime', 'finalAfter', 'getEscalationGameEndDate', 'startBondAttoRep', 'totalCostAttoRep', 'getOutcomeState', 'forkContinuation']
		for (const name of snapshotReads) expect(gameReads.filter(([read]) => read === name).length).toBeGreaterThan(0)
		expect(gameReads.filter(([read]) => snapshotReads.includes(read)).every(([, blockNumber]) => blockNumber === 77n)).toBe(true)
	})

	test('reads the ledger and game at the same block when the first report lands', async () => {
		const blockNumber = 77n
		const base = createActiveReportingClient(() => [])
		let head = blockNumber - 1n
		const client = {
			...base,
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: ++head }),
			multicall: createMulticallStub(async request => {
				if (getContractFunctionName(request.contracts[0]) === 'questionId') {
					const game = (request.blockNumber ?? head) >= blockNumber ? escalationGameAddress : zeroAddress
					return [1n, game, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				}
				return base.multicall(request)
			}),
			getCode: async (request: Parameters<typeof base.getCode>[0]) => {
				expect(request.blockNumber).toBe(blockNumber)
				return '0x1234' as const
			},
		}
		expect(await loadReportingDetails(client, questionLedgerAddress, undefined)).toMatchObject({ status: 'active', escalationGameAddress })
	})

	test('requires child settlement when a fork lands exactly at the game end', async () => {
		const base = createActiveReportingClient(() => [])
		for (const [forkTime, expectedState] of [
			[149n, 'migration-required'],
			[150n, 'migration-required'],
			[151n, 'locked'],
		] as const) {
			const client = {
				...base,
				readContract: createReadContractStub(async request => {
					if (request.functionName === 'getForkTime') return forkTime
					if (request.functionName === 'hasReachedNonDecision') return false
					return base.readContract(request)
				}),
			}
			expect((await loadReportingDetails(client, questionLedgerAddress, undefined)).settlementState).toBe(expectedState)
		}
	})

	test.each([zeroAddress, escalationGameAddress])('wallet reporting approves the pool before and after game startup (%s)', async gameAddress => {
		const previews: TransactionRequestPreview[] = []
		const client = asWriteClient(
			createMockWriteClient(
				() => undefined,
				async request => {
					if (request.functionName === 'universeId') return 9n
					if (request.functionName === 'escalationGame') return gameAddress
					if (request.functionName === 'systemState') return 0
					if (request.functionName === 'questionData') return zoltarAddress
					if (request.functionName === 'questionId') return 5n
					if (request.functionName === 'getQuestionEndDate') return questionEndTime
					if (request.functionName === 'getEscalationGameEndDate') return 1000n
					if (request.functionName === 'finalAfter') return 1000n
					if (request.functionName === 'forkContinuation') return false
					if (request.functionName === 'repToken') return repTokenAddress
					throw new Error(`Unexpected readContract function: ${request.functionName}`)
				},
			),
		)
		client.getBlock = async () => createBlockWithTimestamp(1n)
		client.onTransactionPrepared = preview => previews.push(preview)
		await approveReportingRep(client, questionLedgerAddress, 'yes', 7n)
		expect(previews[0]?.functionName).toBe('approve')
		expect(previews[0]?.args).toEqual([questionLedgerAddress, 7n])
		await reportOutcomeInQuestionLedger(client, questionLedgerAddress, 'yes', 7n)
		expect(previews[1]?.functionName).toBe('depositWalletRepToEscalationGame')
		expect(previews[1]?.args).toEqual([1, 7n])
	})

	describe('own-question fork admission shortfall', () => {
		const walletAddress = getAddress('0x00000000000000000000000000000000000000b1')
		const reporterLedgerAddress = getAddress('0x00000000000000000000000000000000000000d1')
		const createShortfallClient = (shortfallAttoRep: bigint, allowanceAttoRep: bigint, previews: TransactionRequestPreview[]) => {
			const client = asWriteClient({
				...createMockWriteClient(
					() => undefined,
					async request => {
						if (request.functionName === 'getOwnForkAdmissionShortfall') return [reporterLedgerAddress, shortfallAttoRep]
						if (request.functionName === 'repToken') return repTokenAddress
						if (request.functionName === 'allowance') return allowanceAttoRep
						throw new Error(`Unexpected readContract function: ${request.functionName}`)
					},
				),
				account: { address: walletAddress, type: 'json-rpc' },
			})
			client.onTransactionPrepared = preview => previews.push(preview)
			return client
		}

		test('loads the shortfall, the reporter ledger allowance and a supply-growth buffer recommendation', async () => {
			expect(await loadOwnForkAdmission(createShortfallClient(40n, 7n, []), questionLedgerAddress, walletAddress)).toEqual({ allowanceAttoRep: 7n, recommendedApprovalAttoRep: 40n + 10n ** 18n, shortfallAttoRep: 40n })
			expect(await loadOwnForkAdmission(createShortfallClient(40n, 7n, []), questionLedgerAddress, undefined)).toEqual({ allowanceAttoRep: undefined, recommendedApprovalAttoRep: 40n + 10n ** 18n, shortfallAttoRep: 40n })
			expect(await loadOwnForkAdmission(createShortfallClient(0n, 7n, []), questionLedgerAddress, walletAddress)).toEqual({ allowanceAttoRep: 7n, recommendedApprovalAttoRep: 0n, shortfallAttoRep: 0n })
		})

		test('approves the reporter ledger for exactly the selected amount', async () => {
			const previews: TransactionRequestPreview[] = []
			expect(await approveOwnForkAdmission(createShortfallClient(40n, 0n, previews), questionLedgerAddress, 55n)).toBe(mockTransactionHash)
			expect(previews.map(preview => [preview.functionName, preview.args])).toEqual([['approve', [reporterLedgerAddress, 55n]]])
		})

		test('the fork sends only the fork and refuses while the allowance is below the shortfall', async () => {
			const blocked: TransactionRequestPreview[] = []
			await expect(forkWithOwnEscalationGame(createShortfallClient(40n, 39n, blocked), questionLedgerAddress)).rejects.toThrow(securityPoolCopy.forkAdmissionApprovalRequired)
			expect(blocked).toEqual([])
			for (const [shortfallAttoRep, allowanceAttoRep] of [
				[0n, 0n],
				[40n, 40n],
			] as const) {
				const previews: TransactionRequestPreview[] = []
				expect(await forkWithOwnEscalationGame(createShortfallClient(shortfallAttoRep, allowanceAttoRep, previews), questionLedgerAddress)).toBe(mockTransactionHash)
				expect(previews.map(preview => preview.functionName)).toEqual(['forkZoltarWithOwnEscalationGame'])
			}
		})
	})

	test('a first report sends only the report, which deploys and starts the escalation game clone', async () => {
		const sent: { to: Address | null | undefined; data: Hex | undefined }[] = []
		const steps: string[][] = []
		const client = asWriteClient(
			createMockWriteClient(
				request => sent.push({ to: request.to, data: request.data }),
				async request => {
					if (request.functionName === 'universeId') return 9n
					if (request.functionName === 'escalationGame') return zeroAddress
					if (request.functionName === 'systemState') return 0
					if (request.functionName === 'questionData') return zoltarAddress
					if (request.functionName === 'questionId') return 5n
					if (request.functionName === 'getQuestionEndDate') return questionEndTime
					throw new Error(`Unexpected read: ${request.functionName}`)
				},
			),
		)
		client.getBlock = async () => createBlockWithTimestamp(questionEndTime)
		client.onTransactionPlan = plan => steps.push(plan.map(step => step.functionName))
		await reportOutcomeInQuestionLedger(client, questionLedgerAddress, 'yes', 7n)
		expect(steps).toEqual([['depositWalletRepToEscalationGame']])
		expect(sent.map(transaction => transaction.to)).toEqual([questionLedgerAddress])
		expect(decodeFunctionData({ abi: statoblast_questions_QuestionLedger_QuestionLedger.abi, data: sent[0]?.data ?? '0x' }).functionName).toBe('depositWalletRepToEscalationGame')
	})

	test('no first report is sent before the question ends', async () => {
		const sent: (Address | null | undefined)[] = []
		const client = asWriteClient(
			createMockWriteClient(
				request => sent.push(request.to),
				async request => {
					if (request.functionName === 'universeId') return 9n
					if (request.functionName === 'escalationGame') return zeroAddress
					if (request.functionName === 'systemState') return 0
					if (request.functionName === 'questionData') return zoltarAddress
					if (request.functionName === 'questionId') return 5n
					if (request.functionName === 'getQuestionEndDate') return questionEndTime + 100n
					throw new Error(`Unexpected read: ${request.functionName}`)
				},
			),
		)
		client.getBlock = async () => createBlockWithTimestamp(questionEndTime)
		await expect(reportOutcomeInQuestionLedger(client, questionLedgerAddress, 'yes', 7n)).rejects.toThrow('Reporting opens when the question ends.')
		expect(sent).toEqual([])
	})

	test('reportOutcomeInQuestionLedger routes active ordinary-game wallet contributions through the pool to game escrow', async () => {
		let capturedData: Hex | undefined
		let capturedTo: Address | null | undefined
		const client = createMockWriteClient(
			request => {
				capturedData = request.data
				capturedTo = request.to
			},
			async request => {
				if (request.functionName === 'universeId') return 9n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'getEscalationGameEndDate') return 1000n
				if (request.functionName === 'finalAfter') return 1000n
				if (request.functionName === 'forkContinuation') return false
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			},
		)

		const previews: TransactionRequestPreview[] = []
		const writeClient = asWriteClient(client)
		writeClient.getBlock = async () => createBlockWithTimestamp(1n)
		writeClient.onTransactionPrepared = preview => previews.push(preview)
		const result = await reportOutcomeInQuestionLedger(writeClient, questionLedgerAddress, 'yes', 7n, 6n)
		expect(previews[0]?.reviewAmount).toBe('0.000000000000000006\u00a0REP')
		expect(previews[0]?.reviewTitle).toBe('Report Yes · 0.000000000000000006\u00a0REP')
		expect(previews[0]?.reviewDescription).toBe('Deposits REP on Yes. If Yes loses, this REP is lost; if it wins, it returns with any earned reward.')

		expect(capturedTo).toBe(questionLedgerAddress)
		expect(capturedData).toBeDefined()
		const decodedCall = decodeFunctionData({
			abi: statoblast_questions_QuestionLedger_QuestionLedger.abi,
			data: capturedData ?? ('0x' satisfies Hex),
		})
		expect(decodedCall.functionName).toBe('depositWalletRepToEscalationGame')
		expect(decodedCall.args).toEqual([1n, 7n])
		expect(result).toMatchObject({ action: 'reportOutcome', questionLedgerAddress, universeId: 9n })
	})

	test('reportOutcomeInQuestionLedger explains a fork-triggering report in its review step', async () => {
		const client = createMockWriteClient(
			() => undefined,
			async request => {
				if (request.functionName === 'universeId') return 9n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'getEscalationGameEndDate') return 1000n
				if (request.functionName === 'finalAfter') return 1000n
				if (request.functionName === 'forkContinuation') return false
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			},
		)
		const previews: TransactionRequestPreview[] = []
		const writeClient = asWriteClient(client)
		writeClient.getBlock = async () => createBlockWithTimestamp(1n)
		writeClient.onTransactionPrepared = preview => previews.push(preview)
		await reportOutcomeInQuestionLedger(writeClient, questionLedgerAddress, 'no', 6n, 6n, true)
		expect(previews[0]?.reviewTitle).toBe('Report No & end reporting · 0.000000000000000006\u00a0REP')
		expect(previews[0]?.reviewDescription).toBe('Fills No to the non-decision threshold while another side is already there. Reporting ends without a decision, deposits lock, and the question can only resolve through a universe fork. This can’t be undone.')
	})

	test('withdrawEscalationFromQuestionLedger uses claim wording even for a zero payout', async () => {
		const client = createMockWriteClient(
			() => undefined,
			async request => {
				if (request.functionName === 'universeId') return 9n
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			},
		)
		const previews: TransactionRequestPreview[] = []
		const writeClient = asWriteClient(client)
		writeClient.onTransactionPrepared = preview => previews.push(preview)
		await withdrawEscalationFromQuestionLedger(writeClient, questionLedgerAddress, 'no', [0n], 0n)
		expect(previews[0]?.reviewTitle).toBe('Claim reporting deposits')
		expect(previews[0]?.reviewDescription).toBeUndefined()
	})

	test('a winning claim reviews the selected deposits and wallet REP at the same block', async () => {
		const rep = 10n ** 18n
		const owner = getAddress('0x00000000000000000000000000000000000000a3')
		const client = asWriteClient(createMockWriteClient(() => undefined))
		client.readContract = createReadContractStub(request => {
			if (request.functionName === 'universeId') return 9n
			throw new Error(`Unexpected read ${request.functionName}`)
		})
		client.account = testDouble<typeof client.account>({ address: owner })
		client.getBlockNumber = async () => 11n
		client.getBlock = async () => ({ ...createBlockWithTimestamp(1n), number: 11n, hash: keccak256('0x0b') })
		let depositors = [owner, owner]
		let depositAmount = 2n * rep
		let claimedIndex: bigint | undefined
		let wallet = 12n * rep
		client.multicall = createMulticallStub(async request => {
			expect(request.blockNumber).toBe(11n)
			return request.contracts.map(contract => {
				const name = getContractFunctionName(contract)
				if (name === 'escalationGame') return escalationGameAddress
				if (name === 'systemState') return 0n
				if (name === 'repToken') return repTokenAddress
				if (name === 'getQuestionOutcome') return 1n
				if (name === 'balanceOf') return wallet
				if (name === 'getOutcomeState') return { balanceAttoRep: 5n * rep }
				if (name === 'getBindingCapitalAttoRep') return 0n
				if (name === 'forkContinuation' || name === 'hasReachedNonDecision') return false
				if (name === 'isConsumed') return contract.args?.[0] === (claimedIndex === undefined ? undefined : escalationDepositId(escalationGameAddress, 'yes', claimedIndex))
				if (name === 'getDeposits') {
					const index = contract.args?.[1]
					expect(contract.args?.[2]).toBe(1n)
					expect(index === 2n || index === 4n).toBe(true)
					return [{ depositor: depositors[index === 2n ? 0 : 1], amountAttoRep: depositAmount, cumulativeAmountAttoRep: (index === 2n ? 1n : 2n) * depositAmount }]
				}
				throw new Error(`Unexpected claim review read: ${name}`)
			})
		})
		const plans: (readonly TransactionPlanStep[])[] = []
		client.onTransactionPlan = plan => plans.push(plan)
		await withdrawEscalationFromQuestionLedger(client, questionLedgerAddress, 'yes', [2n, 4n], 4n * rep)
		const step = plans[0]?.[0]
		if (step?.validateBeforeSubmit === undefined) throw new Error('Missing claim review check')
		await step.validateBeforeSubmit()
		expect(step.readReviewRows?.()).toEqual([
			{ label: 'Claim payout', value: '4\u00a0REP' },
			{ label: 'Wallet REP', value: '12\u00a0REP → 16\u00a0REP' },
		])
		wallet = 20n * rep
		await step.validateBeforeSubmit()
		expect(step.readReviewRows?.()[1]?.value).toBe('20\u00a0REP → 24\u00a0REP')
		depositAmount = rep
		await expect(step.validateBeforeSubmit()).rejects.toThrow('The claim payout changed.')
		depositors = [owner, vaultAddress]
		await expect(step.validateBeforeSubmit()).rejects.toThrow('Deposit #4 is no longer available to claim on Yes.')
		// Deposits read as accepted, so a claimed one is rejected through its consumed flag.
		depositors = [owner, owner]
		depositAmount = 2n * rep
		claimedIndex = 2n
		await expect(step.validateBeforeSubmit()).rejects.toThrow('Deposit #2 is no longer available to claim on Yes.')
	})

	test('reportOutcomeInQuestionLedger uses wallet-funded deposits for fork continuations', async () => {
		let capturedData: Hex | undefined
		let capturedTo: Address | null | undefined
		const client = createMockWriteClient(
			request => {
				capturedData = request.data
				capturedTo = request.to
			},
			async request => {
				if (request.functionName === 'universeId') return 9n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'fixedQuestionOutcome') return 3
				if (request.functionName === 'forkResumed') return true
				if (request.functionName === 'getEscalationGameEndDate') return 1000n
				if (request.functionName === 'finalAfter') return 1000n
				if (request.functionName === 'forkContinuation') return true
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			},
		)

		await reportOutcomeInQuestionLedger({ ...asWriteClient(client), getBlock: async () => createBlockWithTimestamp(1n) }, questionLedgerAddress, 'no', 11n)

		expect(capturedTo).toBe(questionLedgerAddress)
		expect(capturedData).toBeDefined()
		const decodedCall = decodeFunctionData({
			abi: statoblast_questions_QuestionLedger_QuestionLedger.abi,
			data: capturedData ?? ('0x' satisfies Hex),
		})
		expect(decodedCall.functionName).toBe('depositWalletRepToEscalationGame')
		expect(decodedCall.args).toEqual([2n, 11n])
	})

	test('loadReportingDetails keeps proof deposits visible after optional unresolved parent escalation-deposit accounting cleanup', async () => {
		const viewerAddress = getAddress('0x00000000000000000000000000000000000000ed')
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const poolHeldVaultRepBackingAttoRep = 70n
		const escrowedRep = 30n
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 1n }),
			getBlockNumber: async () => 1n,
			getCode: async () => '0x1234' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				if (functionName === 'getLocalUnresolvedPrincipalByVaultAndOutcome') {
					const outcome = request.contracts[0]?.args?.[1]
					return [outcome === 1 ? 30n : 0n]
				}
				if (functionName === 'startBondAttoRep') return [7n, 50n, 12n, 22n, 11n, [1n, 14n, 3n], 150n, 3n, 0n, false]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'securityPoolOf') return vaultAddress
				if (request.functionName === 'startBondAttoRep') return 7n
				if (request.functionName === 'nonDecisionThresholdAttoRep') return 50n
				if (request.functionName === 'startTime') return 12n
				if (request.functionName === 'totalCostAttoRep') return 22n
				if (request.functionName === 'getBindingCapitalAttoRep') return 11n
				if (request.functionName === 'getOutcomeState') {
					const args = request.args
					if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected outcome state args')
					if (args[0] === 0) return { balance: 1n }
					if (args[0] === 1) return { balance: 14n }
					if (args[0] === 2) return { balance: 3n }
					throw new Error(`Unexpected outcome state index: ${args[0].toString()}`)
				}
				if (request.functionName === 'getEscalationGameEndDate') return 150n
				if (request.functionName === 'finalAfter') return 150n
				if (request.functionName === 'getQuestionOutcome') return 3
				if (request.functionName === 'getForkTime') return 0n
				if (request.functionName === 'canTriggerOwnFork') return true
				if (request.functionName === 'hasReachedNonDecision') return true
				if (request.functionName === 'forkContinuation') return false
				if (request.functionName === 'repToken') return repTokenAddress
				if (request.functionName === 'balanceOf') return 100n
				if (request.functionName === 'allowance') return 100n
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'disputeStakedRepByVaultAttoRep') return escrowedRep
				if (request.functionName === 'securityVaults') return [100n, 0n, 0n, 0n, 0n]
				if (request.functionName === 'getEscalationMigrationEntitlementStatus') return [true, escrowedRep, [false, true, false]]
				if (request.functionName === 'backingUnitsToAttoRep') return poolHeldVaultRepBackingAttoRep
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'getDeposits') {
					const args = request.args
					if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected deposit outcome args')
					return args[0] === 1 ? [{ amountAttoRep: escrowedRep, cumulativeAmountAttoRep: escrowedRep, depositor: viewerAddress }] : []
				}
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, viewerAddress)

		if (details.status !== 'active') throw new Error('Expected active reporting details')
		expect('viewerVaultDisputeStakedAttoRep' in details).toBe(false)
		expect('viewerPoolHeldVaultRepBackingAttoRep' in details).toBe(false)
		expect(details.viewerEscalationMigrationEntitlement).toBeUndefined()
		const yesSide = details.sides.find(side => side.key === 'yes')
		if (yesSide === undefined) throw new Error('Expected yes side')
		expect(yesSide.localPrincipalAttoRep).toBe(30n)
		expect(yesSide.deposits).toHaveLength(0)
		expect(yesSide.userDeposits).toEqual(yesSide.deposits)
	})

	test('loadReportingDetails marks unrelated external-fork unresolved parent deposits as migration-required, not withdrawable', async () => {
		const viewerAddress = getAddress('0x00000000000000000000000000000000000000ef')
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 1n }),
			getBlockNumber: async () => 1n,
			getCode: async () => '0x1234' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				if (functionName === 'getLocalUnresolvedPrincipalByVaultAndOutcome') {
					const outcome = request.contracts[0]?.args?.[1]
					return [outcome === 1 ? 30n : 0n]
				}
				if (functionName === 'startBondAttoRep') return [7n, 50n, 12n, 22n, 11n, [1n, 14n, 3n], 150n, 3n, 123n, false]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'securityPoolOf') return vaultAddress
				if (request.functionName === 'startBondAttoRep') return 7n
				if (request.functionName === 'nonDecisionThresholdAttoRep') return 50n
				if (request.functionName === 'startTime') return 12n
				if (request.functionName === 'totalCostAttoRep') return 22n
				if (request.functionName === 'getBindingCapitalAttoRep') return 11n
				if (request.functionName === 'getOutcomeState') {
					const args = request.args
					if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected outcome state args')
					if (args[0] === 0) return { balance: 1n }
					if (args[0] === 1) return { balance: 14n }
					if (args[0] === 2) return { balance: 3n }
					throw new Error(`Unexpected outcome state index: ${args[0].toString()}`)
				}
				if (request.functionName === 'getEscalationGameEndDate') return 150n
				if (request.functionName === 'finalAfter') return 150n
				if (request.functionName === 'getQuestionOutcome') return 3
				if (request.functionName === 'getForkTime') return 123n
				if (request.functionName === 'hasReachedNonDecision') return false
				if (request.functionName === 'forkData') return [0n, zeroAddress, 0n, 0n, 0n, 0n, 0n, 0n, false, false, 0n, 0n]
				if (request.functionName === 'forkContinuation') return false
				if (request.functionName === 'repToken') return repTokenAddress
				if (request.functionName === 'balanceOf') return 100n
				if (request.functionName === 'allowance') return 100n
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'disputeStakedRepByVaultAttoRep') return 9n
				if (request.functionName === 'securityVaults') return [0n, 0n, 0n, 0n, 0n]
				if (request.functionName === 'getEscalationMigrationEntitlementStatus') return [false, 0n, [false, false, false]]
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'getDeposits') {
					const args = request.args
					if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected deposit outcome args')
					if (args[0] === 1) {
						return [{ amountAttoRep: 9n, cumulativeAmountAttoRep: 17n, depositor: viewerAddress }]
					}
					return []
				}
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, viewerAddress)

		if (details.status !== 'active') throw new Error('Expected active reporting details')
		expect(details.status).toBe('active')
		expect(details.settlementState).toBe('migration-required')
		expect(details.parentWithdrawalEnabled).toBe(false)
		const yesSide = details.sides.find((side: EscalationSide) => side.key === 'yes')
		if (yesSide === undefined) throw new Error('Expected yes side')
		expect(yesSide.localPrincipalAttoRep).toBe(30n)
		expect(yesSide.userDeposits).toHaveLength(0)
		expect(yesSide.importedUserDeposits).toEqual([])
	})

	// The contracts no longer have a per-pool migration deadline; these cases guard that the loader never reads the removed forker fork data.
	test.each([
		{ blockTimestamp: 123n + 4_838_400n + 1n, forkActivationTime: 500n, expected: 'migration-required' },
		{ blockTimestamp: 500n + 4_838_400n, forkActivationTime: 500n, expected: 'migration-required' },
		{ blockTimestamp: 500n + 4_838_400n + 1n, forkActivationTime: 500n, expected: 'migration-required' },
		{ blockTimestamp: 123n + 4_838_400n + 1n, forkActivationTime: 0n, expected: 'migration-required' },
	] as const)('loadReportingDetails keeps inherited settlement available independently of old per-vault migration deadlines ($forkActivationTime, $blockTimestamp)', async ({ blockTimestamp, forkActivationTime, expected }) => {
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const forkDataReads: unknown[] = []
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(blockTimestamp), number: 88n }),
			getBlockNumber: async () => 1n,
			getCode: async () => '0x1234' as Hex,
			multicall: createMulticallStub(async request => {
				const functionName = getContractFunctionName(request.contracts[0])
				if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'startBondAttoRep') return 7n
				if (request.functionName === 'nonDecisionThresholdAttoRep') return 50n
				if (request.functionName === 'startTime') return 12n
				if (request.functionName === 'totalCostAttoRep') return 22n
				if (request.functionName === 'getBindingCapitalAttoRep') return 11n
				if (request.functionName === 'getOutcomeState') return { balance: 1n }
				if (request.functionName === 'getEscalationGameEndDate') return 150n
				if (request.functionName === 'finalAfter') return 150n
				if (request.functionName === 'getQuestionOutcome') return 3
				if (request.functionName === 'getForkTime') return 123n
				if (request.functionName === 'hasReachedNonDecision') return false
				if (request.functionName === 'forkContinuation') return false
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'getDeposits') return []
				if (request.functionName === 'forkData') {
					forkDataReads.push(request.args)
					return [0n, zeroAddress, 0n, 0n, 0n, 0n, 0n, 0n, false, true, 0n, forkActivationTime]
				}
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, undefined)

		if (details.status !== 'active') throw new Error('Expected active reporting details')
		expect(details.settlementState).toBe(expected)
		expect(forkDataReads).toEqual([])
	})

	test('loadReportingDetails keeps parent settlement locked when the unrelated external fork happened after escalation ended', async () => {
		const viewerAddress = getAddress('0x00000000000000000000000000000000000000ee')
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
			getBlockNumber: async () => 88n,
			getCode: async () => '0x1234' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				if (functionName === 'getLocalUnresolvedPrincipalByVaultAndOutcome') return [0n]
				if (functionName === 'startBondAttoRep') return [7n, 50n, 12n, 22n, 11n, [1n, 14n, 3n], 99n, 3n, 120n, false]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'securityPoolOf') return vaultAddress
				if (request.functionName === 'startBondAttoRep') return 7n
				if (request.functionName === 'nonDecisionThresholdAttoRep') return 50n
				if (request.functionName === 'startTime') return 12n
				if (request.functionName === 'totalCostAttoRep') return 22n
				if (request.functionName === 'getBindingCapitalAttoRep') return 11n
				if (request.functionName === 'getOutcomeState') {
					const args = request.args
					if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected outcome state args')
					if (args[0] === 0) return { balance: 1n }
					if (args[0] === 1) return { balance: 14n }
					if (args[0] === 2) return { balance: 3n }
					throw new Error(`Unexpected outcome state index: ${args[0].toString()}`)
				}
				if (request.functionName === 'getEscalationGameEndDate') return 99n
				if (request.functionName === 'finalAfter') return 99n
				if (request.functionName === 'getQuestionOutcome') return 3
				if (request.functionName === 'getForkTime') return 120n
				if (request.functionName === 'hasReachedNonDecision') return false
				if (request.functionName === 'forkContinuation') return false
				if (request.functionName === 'repToken') return repTokenAddress
				if (request.functionName === 'balanceOf') return 100n
				if (request.functionName === 'allowance') return 100n
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'disputeStakedRepByVaultAttoRep') return 9n
				if (request.functionName === 'securityVaults') return [0n, 0n, 0n, 0n, 0n]
				if (request.functionName === 'getEscalationMigrationEntitlementStatus') return [false, 0n, [false, false, false]]
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'getDeposits') {
					const args = request.args
					if (!Array.isArray(args) || typeof args[0] !== 'number') throw new Error('Expected deposit outcome args')
					if (args[0] === 1) {
						return [{ amountAttoRep: 9n, cumulativeAmountAttoRep: 17n, depositor: viewerAddress }]
					}
					return []
				}
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, viewerAddress)

		if (details.status !== 'active') throw new Error('Expected active reporting details')
		expect(details.settlementState).toBe('locked')
		expect(details.parentWithdrawalEnabled).toBe(false)
	})

	test('loadReportingDetails keeps pool-level finality and previews the live reduced bond when no game exists', async () => {
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
			getBlockNumber: async () => 88n,
			getCode: async () => '0x' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, zeroAddress, 20n, 3n, zoltarAddress, 5n, 0n, 1n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'getForkThresholdAttoRep') return 9n
				if (request.functionName === 'escalationGame') return zeroAddress
				if (request.functionName === 'getEscalationMigrationEntitlementStatus') return [false, 0n, [false, false, false]]
				if (request.functionName === 'securityVaults') return [0n, 0n, 0n, 0n, 0n]
				if (request.functionName === 'repToken') return repTokenAddress
				if (request.functionName === 'balanceOf') return 100n
				if (request.functionName === 'allowance') {
					expect(request.args).toEqual([vaultAddress, questionLedgerAddress])
					return 0n
				}
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, vaultAddress)

		expect(details.status).toBe('not-started')
		expect('viewerVaultExists' in details).toBe(false)
		expect(details.viewerWalletRepBalanceAttoRep).toBe(100n)
		expect(details.viewerWalletRepAllowanceAttoRep).toBe(0n)
		expect(details.questionOutcome).toBe('yes')
		expect(details.settlementState).toBe('resolved')
		expect(details.parentWithdrawalEnabled).toBe(false)
		expect(details.nonDecisionThresholdAttoRep).toBe(5n)
		expect(details.startBondAttoRep).toBe(4n)
	})

	test('loadReportingDetails skips forkContinuation when escalation game code is missing', async () => {
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		let forkContinuationRead = false
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
			getBlockNumber: async () => 88n,
			getCode: async () => '0x' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'forkContinuation') {
					forkContinuationRead = true
					throw new Error(missingForkContinuationGetterMessage)
				}
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, undefined)

		expect(details.status).toBe('not-started')
		expect(forkContinuationRead).toBe(false)
	})

	test('loadReportingDetails requires the forkContinuation getter for deployed escalation games', async () => {
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
			getBlockNumber: async () => 88n,
			getCode: async () => '0x1234' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, escalationGameAddress, 20n, 3n, zoltarAddress, 5n, 0n, 3n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				if (request.functionName === 'forkContinuation') throw new Error(missingForkContinuationGetterMessage)
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		await expect(loadReportingDetails(client, questionLedgerAddress, undefined)).rejects.toThrow(missingForkContinuationGetterMessage)
	})

	test('loadReportingDetails keeps a known child outcome locked until the pool becomes operational', async () => {
		const questionTuple = ['Question', 'Description', 1n, 2n, 2n, 0n, 100n, ''] as const
		const client = testDouble<Parameters<typeof loadReportingDetails>[0]>({
			getBlock: async () => ({ ...createBlockWithTimestamp(88n), number: 88n }),
			getBlockNumber: async () => 88n,
			getCode: async () => '0x' as Hex,
			multicall: createMulticallStub(async request => {
				const firstContract = request.contracts[0]
				const functionName = getContractFunctionName(firstContract)
				if (functionName === 'questionId') return [1n, zeroAddress, 20n, 3n, zoltarAddress, 5n, 2n, 1n, zeroAddress]
				if (functionName === 'questions') return [questionTuple, 10n]
				throw new Error(`Unexpected multicall contract: ${functionName}`)
			}),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'getForkThresholdAttoRep') return 100n
				if (request.functionName === 'securityVaults') return [0n, 0n, 0n, 0n, 0n]
				if (request.functionName === 'getOutcomeLabels') return ['Yes', 'No']
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			}),
		})

		const details = await loadReportingDetails(client, questionLedgerAddress, undefined)

		expect(details.status).toBe('not-started')
		expect(details.questionOutcome).toBe('yes')
		expect(details.systemState).toBe('forkMigration')
		expect(details.settlementState).toBe('locked')
		expect(details.parentWithdrawalEnabled).toBe(false)
	})

	test('loadReportingDetails never searches deposits during a page read', async () => {
		const client = createActiveReportingClient(() => {
			throw new Error('Deposit pages belong to the foreground search.')
		})
		const details = await loadReportingDetails(client, questionLedgerAddress, undefined)
		if (details.status !== 'active') throw new Error('Expected active reporting details')
		expect(details.sides.every(side => side.deposits.length === 0)).toBe(true)
	})

	test('carried claim discovery walks the source lineage and drops deposits the continuation already paid', async () => {
		const sourceGame = getAddress('0x00000000000000000000000000000000000000f1')
		const rootGame = getAddress('0x00000000000000000000000000000000000000f2')
		const otherDepositor = getAddress('0x00000000000000000000000000000000000000c2')
		const deposit = (depositor: Address, amountAttoRep: bigint) => ({ depositor, amountAttoRep, cumulativeAmountAttoRep: amountAttoRep })
		// Root has 31 deposits on Yes, so its list takes two pages; the source has one.
		const rootDeposits = Array.from({ length: 31 }, (_, index) => deposit(index % 2 === 0 ? vaultAddress : otherDepositor, BigInt(index + 1)))
		const depositsByGame = new Map<Address, ReturnType<typeof deposit>[]>([
			[sourceGame, [deposit(vaultAddress, 100n)]],
			[rootGame, rootDeposits],
		])
		const consumedIds = new Set([escalationDepositId(rootGame, 'yes', 2n)])
		const pages: bigint[] = []
		const client = {
			getBlockNumber: async () => 1n,
			getBlock: async () => ({ number: 1n, hash: keccak256('0x01') }),
			readContract: createReadContractStub(async request => {
				const args = request.args ?? []
				switch (request.functionName) {
					case 'sourceGame':
						if (request.address === escalationGameAddress) return sourceGame
						return request.address === sourceGame ? rootGame : zeroAddress
					case 'getDepositCount':
						expect(args[0]).toBe(1)
						return BigInt(depositsByGame.get(request.address)?.length ?? 0)
					case 'getDeposits': {
						const start = args[1]
						if (typeof start !== 'bigint') throw new Error('Missing deposit page start')
						if (request.address === rootGame) pages.push(start)
						return (depositsByGame.get(request.address) ?? []).slice(Number(start), Number(start) + 30)
					}
					case 'isConsumed':
						// Only the paying continuation records consumption.
						expect(request.address).toBe(escalationGameAddress)
						return consumedIds.has(args[0] as bigint)
					default:
						throw new Error(`Unexpected read: ${request.functionName}`)
				}
			}),
		}
		const deposits = await loadForkCarriedEscalationDeposits(client, escalationGameAddress, 'yes', vaultAddress)
		expect(pages).toEqual([0n, 30n])
		expect(deposits.map(({ originGame, depositIndex }) => [originGame, depositIndex])).toEqual([[sourceGame, 0n], ...Array.from({ length: 16 }, (_, offset) => [rootGame, BigInt(offset * 2)]).filter(([, index]) => index !== 2n)])
		expect(deposits[0]?.claimIdentity).toEqual({ escalationGame: escalationGameAddress, outcome: 'yes', originGame: sourceGame, depositIndex: 0n, depositId: escalationDepositId(sourceGame, 'yes', 0n), depositor: vaultAddress, amountAttoRep: 100n, cumulativeAmountAttoRep: 100n })
	})

	test('carried claim discovery rejects a lineage that loops', async () => {
		const client = {
			getBlockNumber: async () => 1n,
			getBlock: async () => ({ number: 1n, hash: keccak256('0x01') }),
			readContract: createReadContractStub(async request => {
				if (request.functionName === 'sourceGame') return escalationGameAddress
				throw new Error(`Unexpected read: ${request.functionName}`)
			}),
		}
		await expect(loadForkCarriedEscalationDeposits(client, escalationGameAddress, 'yes', vaultAddress)).rejects.toThrow('repeats')
	})

	test('a carried claim is rechecked against the lineage, the origin deposit and the continuation before sending', async () => {
		const sourceGame = getAddress('0x00000000000000000000000000000000000000f1')
		const foreignGame = getAddress('0x00000000000000000000000000000000000000f9')
		let consumed = false
		const client = {
			getBlockNumber: async () => 1n,
			getBlock: async () => ({ number: 1n, hash: keccak256('0x01') }),
			readContract: createReadContractStub(async request => {
				switch (request.functionName) {
					case 'escalationGame':
						return escalationGameAddress
					case 'sourceGame':
						return request.address === escalationGameAddress ? sourceGame : zeroAddress
					case 'getDeposit':
						return { depositor: vaultAddress, amountAttoRep: 5n, cumulativeAmountAttoRep: 5n }
					case 'isConsumed':
						return consumed
					default:
						throw new Error(`Unexpected read: ${request.functionName}`)
				}
			}),
		}
		const claim = { escalationGame: escalationGameAddress, outcome: 'yes' as const, originGame: sourceGame, depositIndex: 3n, depositId: escalationDepositId(sourceGame, 'yes', 3n), depositor: vaultAddress, amountAttoRep: 5n, cumulativeAmountAttoRep: 5n }
		await expect(verifyForkCarriedEscalationClaims(client, questionLedgerAddress, vaultAddress, [claim])).resolves.toBeUndefined()
		await expect(verifyForkCarriedEscalationClaims(client, questionLedgerAddress, vaultAddress, [claim, claim])).rejects.toThrow('Deposit #3 in game 0x000000…0000f1 has already been claimed.')
		await expect(verifyForkCarriedEscalationClaims(client, questionLedgerAddress, vaultAddress, [{ ...claim, originGame: foreignGame }])).rejects.toThrow('Deposit #3 in game 0x000000…0000f9 is unavailable.')
		await expect(verifyForkCarriedEscalationClaims(client, questionLedgerAddress, alternateQuestionLedgerAddress, [claim])).rejects.toThrow()
		consumed = true
		await expect(verifyForkCarriedEscalationClaims(client, questionLedgerAddress, vaultAddress, [claim])).rejects.toThrow('Deposit #3 in game 0x000000…0000f1 has already been claimed.')
	})

	test('withdrawForkedEscalationDeposits helper encodes the origin game and index of each claim', async () => {
		let capturedData: Hex | undefined
		let capturedTo: Address | null | undefined
		const client = createMockWriteClient(
			request => {
				capturedData = request.data
				capturedTo = request.to
			},
			async request => {
				if (request.functionName === 'universeId') return 12n
				throw new Error(`Unexpected readContract function: ${request.functionName}`)
			},
		)

		const sourceGame = getAddress('0x00000000000000000000000000000000000000f1')
		const result = await withdrawForkedEscalationDeposits(asWriteClient(client), questionLedgerAddress, 'yes', [{ depositor: vaultAddress, originGame: sourceGame, depositIndex: 3n }])

		expect(capturedTo).toBe(questionLedgerAddress)
		expect(capturedData).toBeDefined()
		const decodedCall = decodeFunctionData({
			abi: statoblast_questions_QuestionLedger_QuestionLedger.abi,
			data: capturedData ?? ('0x' satisfies Hex),
		})
		expect(decodedCall.functionName).toBe('withdrawForkedEscalationDeposits')
		expect(decodedCall.args[0]).toBe(1n)
		expect(decodedCall.args[1]).toEqual([{ originGame: sourceGame, depositIndex: 3n }])
		expect(result).toEqual({
			action: 'settleForkedEscalation',
			hash: mockTransactionHash,
			questionLedgerAddress,
			universeId: 12n,
		})
	})
})

for (const remaining of [0n, 1n, 60n, 61n]) {
	test(`reserves reporting submission time before the escalation cutoff (${remaining})`, async () => {
		let sends = 0
		const writer = createMockWriteClient(
			() => {
				sends += 1
			},
			async request => {
				if (request.functionName === 'universeId') return 0n
				if (request.functionName === 'escalationGame') return escalationGameAddress
				if (request.functionName === 'forkContinuation') return false
				if (request.functionName === 'getEscalationGameEndDate') return 1000n
				if (request.functionName === 'finalAfter') return 1000n
				throw new Error(`Unexpected read: ${request.functionName}`)
			},
		)
		const client = { ...asWriteClient(writer), getBlock: async () => createBlockWithTimestamp(1000n - remaining) }
		const result = reportOutcomeInQuestionLedger(client, questionLedgerAddress, 'no', 2n)
		if (remaining > 60n) {
			await expect(result).resolves.toHaveProperty('action', 'reportOutcome')
			expect(sends).toBe(1)
		} else {
			await expect(result).rejects.toThrow('response window ends too soon')
			expect(sends).toBe(0)
		}
	})
}

for (const _advanceDuring of ['initial', 'deposit', 'preview'] as const) {
	for (const _remaining of [0n, 1n, 60n, 61n]) {
	}
}

for (const _delayedStep of [0, 1]) {
}
