import { beforeAll, beforeEach, describe, expect, test } from 'bun:test'
import { decodeEventLog, encodeDeployData, parseAbi, type Address, type Hash } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as artifact, statoblast_SecurityPoolModuleDeployers_SecurityPoolSettlementBookDeployer as deployerArtifact, test_statoblast_SettlementPersistentMapHarness_SettlementPersistentMapHarness as mapArtifact } from '../../types/contractArtifact'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { createBookWithFees, createChildBookWithSourceFees } from './settlementBookFees'

describe('Statoblast: central internal settlement units', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	let baselineAddress: Address
	test('module deployment surfaces settlement constructor diagnostics (#1414)', async () => {
		const hash = await client.sendTransaction({ data: encodeDeployData({ abi: deployerArtifact.abi, bytecode: `0x${deployerArtifact.evm.bytecode.object}` }) })
		const { contractAddress } = await client.waitForTransactionReceipt({ hash })
		if (contractAddress == null) throw new Error('Settlement book deployer missing')
		const create = (rate: bigint) => client.simulateContract({ abi: deployerArtifact.abi, address: contractAddress, functionName: 'create', args: [client.account.address, rate] })
		await expect(create(0n)).rejects.toThrow('Invalid minimum exchange rate')
		await expect(create(10n ** 18n)).resolves.toBeDefined()
	})

	const target = () => ({ abi: artifact.abi, address })
	const mint = async (book: bigint, question: bigint, cash: bigint, timestamp?: number) => {
		const nowTime = timestamp ?? Number((await client.readContract({ ...target(), functionName: 'totals', args: [book] }))[3])
		return writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'mintWithRecoveryRep', args: [book, question, cash, nowTime] }))
	}
	const redeem = async (book: bigint, question: bigint, shares: bigint, timestamp?: number) => {
		const nowTime = timestamp ?? Number((await client.readContract({ ...target(), functionName: 'totals', args: [book] }))[3])
		return writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'redeem', args: [book, question, shares, nowTime] }))
	}
	const fee = async (bookId: bigint, questionId: bigint, cash: bigint, timestamp?: number) => {
		const nowTime = timestamp ?? Number((await client.readContract({ ...target(), functionName: 'totals', args: [bookId] }))[3])
		const nativeTime = Number(await client.readContract({ ...target(), functionName: 'feeTimestamp', args: [bookId] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [bookId, questionId, cash * 1_000_000_000n, nativeTime + 1, nowTime] }))
		await freeze(bookId, nowTime + 1)
	}
	const seal = async (book: bigint, timestamp?: number) => {
		const nowTime = timestamp ?? Number((await client.readContract({ ...target(), functionName: 'totals', args: [book] }))[3])
		return writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'sealForFork', args: [book, nowTime] }))
	}
	const child = (source: bigint, cash: bigint, recovery = 0n) => createChildBookWithSourceFees(client, address, source, cash, recovery)
	const schedule = async (book: bigint, question: bigint, finalAfter: number, timestamp?: number) => {
		const nowTime = timestamp ?? Number((await client.readContract({ ...target(), functionName: 'totals', args: [book] }))[3])
		return writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'scheduleFinality', args: [book, question, finalAfter, nowTime, 0n] }))
	}
	const freeze = (book: bigint, timestamp: number) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'freezeMatured', args: [book, timestamp] }))
	/** Mints `shares` into questions 1 and 2 of book 1, charges each all but one unit as fees, then forks book 1 into child book 2 with `recoveryRep`. */
	const forkTwoFeeBearingQuestions = async (shares: bigint, recoveryRep: bigint) => {
		for (const q of [1n, 2n]) {
			await mint(1n, q, shares)
			await fee(1n, q, shares - 1n)
		}
		await seal(1n)
		await child(1n, 0n, recoveryRep)
	}
	const book = (id: bigint) => client.readContract({ ...target(), functionName: 'totals', args: [id] })
	const question = (bookId: bigint, id: bigint) => client.readContract({ ...target(), functionName: 'question', args: [bookId, id] })
	const quote = async (bookId: bigint, id: bigint, shares: bigint) => [...(await client.readContract({ ...target(), functionName: 'quoteRedemption', args: [bookId, id, shares] }))]

	const deployBook = async (minimumRate: bigint) => {
		const receipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: encodeDeployData({ abi: artifact.abi, bytecode: `0x${artifact.evm.bytecode.object}`, args: [client.account.address, minimumRate, 1n] }) }) })
		if (receipt.contractAddress === undefined) throw new Error('Settlement ledger deployment address missing')
		address = receipt.contractAddress
		await createBookWithFees(client, address, 0)
	}

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		await ethereum.advanceTime(1_000_000n)
		client = createWriteClient(ethereum, TEST_ADDRESSES[0])
		// The smallest supported floor keeps fractional recovery regressions meaningful.
		await deployBook(1n)
		baselineAddress = address
		await setBaselineSnapshot()
	})

	beforeEach(() => {
		address = baselineAddress
	})

	const repair = (bookId: bigint, cash: bigint) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'topUp', args: [bookId, cash] }))
	const recoveryMintQuote = (bookId: bigint, questionId: bigint, cash: bigint) => client.readContract({ ...target(), functionName: 'quoteMintRecoveryRep', args: [bookId, questionId, cash] })

	test('#1689 executable cash quote includes fees through the redemption checkpoint', async () => {
		await mint(1n, 1n, 1000n)
		await mint(1n, 2n, 1000n)
		await writeContractAndWait(client, () =>
			client.writeContract({
				...target(),
				functionName: 'replaceFeeStream',
				args: [1n, 1n, 1_000_000_000n, 100, 0],
			}),
		)
		const request = {
			...target(),
			functionName: 'redeem' as const,
			args: [1n, 1n, 1000n, 50] as const,
		}
		const execution = await client.simulateContract(request)
		const preview = await client.readContract({
			...target(),
			functionName: 'quoteRedemptionAt',
			args: [1n, 1n, 1000n, 50],
		})
		expect(preview[0]).toBe(execution.result[0])
		expect(preview[0]).toBe(950n)
		const stalePreview = await client.readContract({ ...target(), functionName: 'quoteRedemptionThrough', args: [1n, 1n, 1000n, 50, 25] })
		expect(stalePreview[0]).toBe(975n)
		const zeroFeeControl = await client.readContract({ ...target(), functionName: 'quoteRedemptionAt', args: [1n, 2n, 1000n, 50] })
		expect(zeroFeeControl[0]).toBe(1000n)
	})

	test('#1739 sealed active quotes distinguish payable proceeds from historical cash', async () => {
		await mint(1n, 1n, 100n)
		await seal(1n)
		expect(await quote(1n, 1n, 100n)).toEqual([100n, 100n])
		expect(
			await client.readContract({
				...target(),
				functionName: 'quoteRedemptionAt',
				args: [1n, 1n, 100n, 0],
			}),
		).toEqual([0n, 0n])
		await child(1n, 0n, 100n)
		await seal(2n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 100n] })).toBe(0n)
		expect(await client.readContract({ ...target(), functionName: 'historicalRecoveryRep', args: [2n, 1n, 100n] })).toBe(100n)
	})

	test('#1257 crafted question IDs cannot inflate settlement read or update gas', async () => {
		const measure = async (crafted: boolean) => {
			await deployBook(1n)
			await mint(1n, 0n, 1000n)
			for (let index = 0; index < 24; index++) {
				const id = crafted ? 1n << BigInt(index * 10) : BigInt(index + 1)
				await mint(1n, id, 1000n)
			}
			const read = await client.estimateContractGas({ ...target(), functionName: 'question', args: [1n, 0n] })
			const update = await client.estimateContractGas({ ...target(), functionName: 'mintWithRecoveryRep', args: [1n, 0n, 1000n, 0] })
			const redemption = await client.estimateContractGas({ ...target(), functionName: 'redeem', args: [1n, 0n, 1000n, 0] })
			return { read, update, redemption }
		}
		const sequential = await measure(false)
		const crafted = await measure(true)
		console.log('#1257 settlement gas', { sequential, crafted })
		for (const operation of ['read', 'update', 'redemption'] as const) {
			expect(crafted[operation]).toBeLessThanOrEqual(sequential[operation] + 30_000n)
		}
	})

	test('#1257 full-width question IDs retain independent snapshots across sibling and repeated forks', async () => {
		const first = (1n << 256n) - 1n
		const second = 1n << 255n
		await mint(1n, first, 1000n)
		await mint(1n, 0n, 2000n)
		await seal(1n)
		await child(1n, 3000n)
		await child(1n, 3000n)
		await redeem(2n, first, 400n)
		await mint(2n, second, 500n)
		expect((await question(1n, first))[0].outcomeSupplyAttoShares).toBe(1000n)
		expect((await question(3n, first))[0].outcomeSupplyAttoShares).toBe(1000n)
		expect((await question(2n, first))[0].outcomeSupplyAttoShares).toBe(600n)
		expect((await question(3n, second))[0].outcomeSupplyAttoShares).toBe(0n)
		await mint(3n, second, 700n)
		expect((await question(2n, second))[0].outcomeSupplyAttoShares).toBe(500n)
		await seal(2n)
		await child(2n, 3100n)
		await redeem(4n, second, 200n)
		expect((await question(4n, second))[0].outcomeSupplyAttoShares).toBe(300n)
		expect((await question(2n, second))[0].outcomeSupplyAttoShares).toBe(500n)
		expect((await question(3n, second))[0].outcomeSupplyAttoShares).toBe(700n)
		expect((await question(4n, 0n))[0].outcomeSupplyAttoShares).toBe(2000n)
	})

	test('#1247 a tiny-deficit donation preserves large REP ownership and resumes fees and fresh-question entry', async () => {
		const recovery = 10n ** 24n
		await mint(1n, 1n, 1000n)
		await seal(1n, 0)
		await child(1n, 999n, recovery)
		await repair(2n, 1n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(recovery)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1000n] })).toBe(recovery)
		expect(await recoveryMintQuote(2n, 2n, 100n)).toBe(0n)
		await mint(2n, 2n, 100n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 2n, 100n] })).toBe(0n)
		await fee(2n, 1n, 1n)
		expect((await book(2n))[2]).toBe(1n)
		const oldRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1000n] })
		expect(oldRep).toBeGreaterThanOrEqual(recovery - 1n)
		expect(oldRep).toBeLessThanOrEqual(recovery)
		await redeem(2n, 1n, 1000n)
		await redeem(2n, 2n, 100n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
	})

	test('#1247 inherited-question mint funds proportional REP without diluting existing shares', async () => {
		const recovery = 10n ** 24n
		await mint(1n, 1n, 1000n)
		await seal(1n)
		await child(1n, 999n, recovery)
		await repair(2n, 1n)
		const required = await recoveryMintQuote(2n, 1n, 100n)
		expect(required).toBe(recovery / 10n)
		const request = { ...target(), functionName: 'mintWithRecoveryRep' as const, args: [2n, 1n, 100n, 0] as const }
		expect((await client.simulateContract(request)).result[1]).toBe(required)
		await writeContractAndWait(client, () => client.writeContract(request))
		const oldRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1000n] })
		expect(oldRep).toBeGreaterThanOrEqual(recovery - 1n)
		expect(oldRep).toBeLessThanOrEqual(recovery + 1n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(recovery + required)
		await redeem(2n, 1n, 1000n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 100n] })).toBe(recovery + required - oldRep)
		await redeem(2n, 1n, 100n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
	})

	test('#1247 donation preserves frozen REP and separates inherited and new recovery across another fork', async () => {
		await mint(1n, 1n, 1000n)
		await mint(1n, 2n, 1000n)
		await seal(1n)
		await child(1n, 1998n, 200n)
		const deadline = 3 * 86_400 + 10
		await schedule(2n, 1n, deadline)
		await freeze(2n, deadline + 1)
		const frozenRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1000n] })
		const activeRep = await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })
		await expect(repair(2n, 2n)).rejects.toThrow('Settlement deficit must be exact')
		await repair(2n, 1n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(activeRep)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1000n] })).toBe(frozenRep)
		const partialRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 500n] })
		await redeem(2n, 1n, 500n, deadline + 1)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 500n] })).toBe(frozenRep - partialRep)
		await mint(2n, 3n, 100n, deadline + 1)
		await schedule(2n, 2n, deadline + 20, deadline + 1)
		await schedule(2n, 3n, deadline + 20, deadline + 1)
		await seal(2n, deadline + 1)
		await child(2n, 1000n, 220n)
		const inheritedRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 2n, 1000n] })
		expect(inheritedRep).toBeGreaterThanOrEqual(activeRep - 1n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 3n, 100n] })).toBeLessThanOrEqual(11n)
		await freeze(3n, deadline + 3 * 86_400 + 2)
		const paid = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 2n, 1000n] })
		await redeem(3n, 2n, 1000n, deadline + 3 * 86_400 + 2)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 3n, 100n] })).toBe(220n - paid)
		await redeem(3n, 3n, 100n, deadline + 3 * 86_400 + 2)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 3n, 100n] })).toBe(0n)
	})

	test('#1247 a large old REP correction survives top-up and later finality', async () => {
		await mint(1n, 1n, 3n)
		await mint(1n, 2n, 10n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 1n, 1, 0] }))
		await freeze(1n, 1)
		await seal(1n, 1)
		await child(1n, 10n, 10n ** 24n)
		await redeem(2n, 1n, 1n, 1)
		const deadline = 3 * 86_400 + 10
		await schedule(2n, 1n, deadline, 1)
		const before = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1n] })
		const [cash] = await book(2n)
		const requiredCash = await client.readContract({ ...target(), functionName: 'requiredCash', args: [2n] })
		await repair(2n, requiredCash - cash)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1n] })).toBe(before)
		await freeze(2n, deadline + 1)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 1n] })).toBe(before)
		await redeem(2n, 1n, 1n, deadline + 1)
	})

	test('fees burn internal units without burning outcomes, and entry preserves existing entitlements', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await fee(1n, 1n, 20n)
		expect((await book(1n)).slice(0, 3)).toEqual([280n, 280n, 20n])
		expect((await question(1n, 1n))[0]).toMatchObject({ units: 80n, outcomeSupplyAttoShares: 100n, finalAfter: 0n })
		await mint(1n, 1n, 40n)
		expect((await question(1n, 1n))[0]).toMatchObject({ units: 120n, outcomeSupplyAttoShares: 150n, finalAfter: 0n })
		expect(await quote(1n, 1n, 50n)).toEqual([40n, 40n])
		await redeem(1n, 1n, 50n)
		expect(await quote(1n, 1n, 100n)).toEqual([80n, 80n])
		expect(await quote(1n, 2n, 200n)).toEqual([200n, 200n])
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'collectFees', args: [1n, 20n] }))
		expect((await book(1n)).slice(0, 3)).toEqual([280n, 280n, 0n])
	})

	const scheduleWithFee = async (bookId: bigint, questionId: bigint, finalAfter: number, units: bigint) => {
		const nowTime = Number((await book(bookId))[3])
		return writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'scheduleFinality', args: [bookId, questionId, finalAfter, nowTime, units] }))
	}
	const recoveryRep = (bookId: bigint, questionId: bigint, shares: bigint) => client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [bookId, questionId, shares] })

	test('the resolution fee charges once from a question with recovery REP and leaves every REP entitlement unchanged', async () => {
		const shares = 10n ** 18n
		await mint(1n, 1n, shares)
		await mint(1n, 2n, shares)
		await seal(1n)
		await child(1n, 2n * shares, 2_000n * shares)
		const firstRep = await recoveryRep(2n, 1n, shares)
		const repBefore = [firstRep, await recoveryRep(2n, 2n, shares)]
		expect(firstRep).toBeGreaterThan(999n * shares)
		const cashBefore = (await book(2n))[0]
		// Ten percent of the question's claim weight, in full-precision units.
		await scheduleWithFee(2n, 1n, 0, (shares * 1_000_000_000n) / 10n)
		const charged = (await book(2n))[2]
		expect(charged).toBe(shares / 10n)
		expect((await book(2n))[0]).toBe(cashBefore - charged)
		expect((await question(2n, 1n))[0]).toMatchObject({ units: (shares * 9n) / 10n, outcomeSupplyAttoShares: shares, resolutionFeeCharged: true })
		expect((await question(2n, 2n))[0]).toMatchObject({ units: shares, resolutionFeeCharged: false })
		expect([await recoveryRep(2n, 1n, shares), await recoveryRep(2n, 2n, shares)]).toEqual(repBefore)
		// A later schedule of the same question never charges again.
		const deadline = 3 * 86_400 + 10
		await scheduleWithFee(2n, 1n, deadline, (shares * 1_000_000_000n) / 10n)
		expect((await book(2n))[2]).toBe(charged)
		expect((await question(2n, 1n))[0].units).toBe((shares * 9n) / 10n)
		// The charged question still finalizes with its remaining cash and all of its REP.
		await freeze(2n, deadline + 1)
		expect(await quote(2n, 1n, shares)).toEqual([(shares * 9n) / 10n, (shares * 9n) / 10n])
		expect(await recoveryRep(2n, 1n, shares)).toBe(firstRep)
		await redeem(2n, 1n, shares, deadline + 1)
		await redeem(2n, 2n, shares, deadline + 1)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
	})

	test('a resolution fee charged over lazy holding fees inherited across a fork keeps the question recovery REP', async () => {
		const shares = 10n ** 18n
		await mint(1n, 1n, shares)
		await mint(1n, 2n, shares)
		const start = Number((await book(1n))[3])
		const nativeTime = Number(await client.readContract({ ...target(), functionName: 'feeTimestamp', args: [1n] }))
		// A slow holding stream leaves lazily charged units on question 1 when the book forks.
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 1_000n * 1_000_000_000n, nativeTime + 100_000, start] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'checkpointFees', args: [1n, start + 50] }))
		await seal(1n, start + 100)
		await child(1n, await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [1n] }), 2_000n * shares)
		const later = start + 300
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'checkpointFees', args: [2n, later] }))
		const before = [await recoveryRep(2n, 1n, shares), await recoveryRep(2n, 2n, shares)]
		const unitsBefore = (await question(2n, 1n))[0].units
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'scheduleFinality', args: [2n, 1n, 0, later, (shares * 1_000_000_000n) / 10n] }))
		expect((await question(2n, 1n))[0].units).toBe(unitsBefore - shares / 10n)
		expect([await recoveryRep(2n, 1n, shares), await recoveryRep(2n, 2n, shares)]).toEqual(before)
	})

	test('the resolution fee stops at the backing floor and a book in runoff records the question without charging it', async () => {
		await deployBook(10n ** 12n)
		const supply = 10n ** 18n
		const reserve = 10n ** 12n
		await mint(1n, 1n, supply)
		await mint(1n, 2n, supply)
		await scheduleWithFee(1n, 1n, 0, 10n ** 40n)
		expect((await question(1n, 1n))[0]).toMatchObject({ units: reserve, resolutionFeeCharged: true })
		expect((await book(1n))[2]).toBe(supply - reserve)
		expect(await quote(1n, 1n, supply)).toEqual([reserve, reserve])
		await seal(1n)
		await child(1n, supply)
		expect(await client.readContract({ ...target(), functionName: 'isCashFunded', args: [2n] })).toBe(false)
		await scheduleWithFee(2n, 2n, 0, supply * 1_000_000_000n)
		expect((await question(2n, 2n))[0]).toMatchObject({ units: supply, resolutionFeeCharged: true })
		expect((await book(2n))[2]).toBe(0n)
	})

	test('a child inherits a charged question and charges only questions its parent never charged, after an inherited deadline too', async () => {
		const shares = 10n ** 18n
		await mint(1n, 1n, shares)
		await mint(1n, 2n, shares)
		await scheduleWithFee(1n, 1n, 0, (shares * 1_000_000_000n) / 10n)
		expect((await book(1n))[2]).toBe(shares / 10n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'collectFees', args: [1n, shares / 10n] }))
		await seal(1n)
		await child(1n, shares + (shares * 9n) / 10n)
		expect((await question(2n, 1n))[0].resolutionFeeCharged).toBe(true)
		await scheduleWithFee(2n, 1n, 0, (shares * 1_000_000_000n) / 10n)
		expect((await book(2n))[2]).toBe(0n)
		// An inherited fixed deadline schedules question 2 without a charge; its first report charges it.
		const deadline = 3 * 86_400 + 10
		await schedule(2n, 2n, deadline)
		expect((await question(2n, 2n))[0]).toMatchObject({ resolutionFeeCharged: false, finalAfter: BigInt(deadline) })
		await scheduleWithFee(2n, 2n, deadline + 5, (shares * 1_000_000_000n) / 10n)
		expect((await question(2n, 2n))[0]).toMatchObject({ units: (shares * 9n) / 10n, resolutionFeeCharged: true, finalAfter: BigInt(deadline + 5) })
		expect((await book(2n))[2]).toBe(shares / 10n)
		// The moved deadline carries the charged units: nothing matures at the old deadline.
		await freeze(2n, deadline + 1)
		expect(await quote(2n, 2n, shares)).toEqual([(shares * 9n) / 10n, (shares * 9n) / 10n])
		await freeze(2n, deadline + 6)
		await redeem(2n, 2n, shares, deadline + 6)
		await redeem(2n, 1n, shares, deadline + 6)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
	})

	test('underfunded forks preserve all inherited supply before migration and pause entry and fees', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await seal(1n)
		await child(1n, 150n)
		expect((await question(2n, 1n))[0].outcomeSupplyAttoShares).toBe(100n)
		expect(await quote(2n, 1n, 40n)).toEqual([20n, 40n])
		await expect(mint(2n, 1n, 10n)).rejects.toThrow('Settlement in runoff')
		await fee(2n, 1n, 1n)
		expect((await book(2n))[2]).toBe(0n)
		await expect(redeem(1n, 1n, 1n)).rejects.toThrow('Use child settlement book')
		await redeem(2n, 1n, 40n)
		expect((await book(2n)).slice(0, 2)).toEqual([130n, 260n])
		await expect(mint(2n, 2n, 20n)).rejects.toThrow('Settlement in runoff')
		expect((await book(2n)).slice(0, 2)).toEqual([130n, 260n])
		expect((await question(1n, 1n))[0].outcomeSupplyAttoShares).toBe(100n)
	})

	test('an underfunded fork chain preserves the funding target through zero and partially funded descendants', async () => {
		await mint(1n, 17n, 12347n)
		await mint(1n, 18n, 1251n)
		const fundingTarget = await client.readContract({ ...target(), functionName: 'requiredCash', args: [1n] })
		expect(fundingTarget).toBe(13598n)
		let parent = 1n
		for (const funding of [fundingTarget - 1n, 0n, fundingTarget / 2n, 1n, 0n, fundingTarget - 1n, fundingTarget]) {
			expect(await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [parent] })).toBe(fundingTarget)
			await seal(parent)
			await child(parent, funding, 37n)
			const id = parent + 1n
			expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [id] })).toBe(fundingTarget)
			expect(await client.readContract({ ...target(), functionName: 'isCashFunded', args: [id] })).toBe(funding === fundingTarget)
			expect((await client.readContract({ ...target(), functionName: 'scaledQuestion', args: [id, 17n] }))[0].outcomeSupplyAttoShares).toBe(12347n)
			parent = id
		}
	})
	test('INV-04 near-cap funding targets survive underfunded inheritance and funded minting', async () => {
		const scale = 1_000_000_000n
		const limit = 1n << 128n
		const deposit = (limit - 1n) / scale - 10n
		await mint(1n, 1n, deposit)
		await seal(1n)
		await child(1n, deposit - 1n)
		expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [2n] })).toBe(deposit)
		await seal(2n)
		await child(2n, 0n)
		expect(await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [3n] })).toBe(deposit)
		await repair(3n, deposit)
		await mint(3n, 2n, 1n)
		expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [3n] })).toBe(deposit + 1n)
		expect(await client.readContract({ ...target(), functionName: 'isCashFunded', args: [3n] })).toBe(true)
	})
	test('INV-04 funded snapshots drop fee carry and retain a non-unit target through runoff forks', async () => {
		for (const id of [1n, 2n]) {
			await mint(1n, id, 100n)
			await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, id, 600_000_000n, 100, 0] }))
		}
		await freeze(1n, 1)
		expect(await client.readContract({ ...target(), functionName: 'scaledUnits', args: [1n] })).toBe(198_800_000_000n)
		expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [1n] })).toBe(199n)
		expect(await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [1n] })).toBe(199n)
		await seal(1n, 1)
		await child(1n, 198n)
		expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [2n] })).toBe(199n)
		await seal(2n, 1)
		await child(2n, 0n)
		expect(await client.readContract({ ...target(), functionName: 'requiredForkCash', args: [3n] })).toBe(199n)
		await repair(3n, 199n)
		await mint(3n, 3n, 5n)
		expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [3n] })).toBe(204n)
		expect(await client.readContract({ ...target(), functionName: 'isCashFunded', args: [3n] })).toBe(true)
	})
	test('sole-question recovery funding is exactly minimal pro-rata REP and depends on issued shares', async () => {
		await mint(1n, 1n, 17n)
		await seal(1n)
		let id = 1n
		for (const backing of [1n, 3n, 13n, 17n, 103n]) {
			await child(1n, 17n, backing)
			id++
			for (const deposit of [1n, 2n, 7n, 17n, 19n, 113n]) {
				const added = await client.readContract({ ...target(), functionName: 'quoteMint', args: [id, 1n, deposit] })
				const req = await client.readContract({ ...target(), functionName: 'quoteMintRecoveryRep', args: [id, 1n, deposit] })
				expect(req * 17n >= added * backing).toBe(true)
				expect((req - 1n) * 17n < added * backing).toBe(true)
				expect(await client.readContract({ ...target(), functionName: 'quoteMintRecoveryRep', args: [id, 2n, deposit] })).toBe(0n)
			}
		}
	})
	test('last redemption pays the exact residual across partial burns and zero-funded descendants', async () => {
		await mint(1n, 1n, 7n)
		await mint(1n, 2n, 4n)
		await seal(1n)
		await child(1n, 5n)
		expect(await quote(2n, 1n, 3n)).toEqual([1n, 3n])
		await redeem(2n, 1n, 3n)
		expect(await quote(2n, 2n, 4n)).toEqual([2n, 4n])
		await redeem(2n, 2n, 4n)
		expect(await quote(2n, 1n, 4n)).toEqual([2n, 4n])
		await redeem(2n, 1n, 4n)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
		await child(1n, 0n)
		await redeem(3n, 1n, 7n)
		await redeem(3n, 2n, 4n)
		expect((await book(3n)).slice(0, 2)).toEqual([0n, 0n])
	})

	test('exhausted questions quote zero without making invalid burns payable', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await expect(quote(1n, 1n, 101n)).rejects.toThrow('Invalid outcome burn')
		await redeem(1n, 1n, 100n)
		expect(await quote(1n, 1n, 100n)).toEqual([0n, 0n])
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [1n, 1n, 100n] })).toBe(0n)
		await expect(redeem(1n, 1n, 100n)).rejects.toThrow('Invalid outcome burn')
		expect(await quote(1n, 2n, 200n)).toEqual([200n, 200n])
	})

	test('REP is proportional to shares before nearly exhausted ETH units are rounded', async () => {
		const shares = 10n ** 18n
		await mint(1n, 1n, shares)
		await fee(1n, 1n, shares - 1n)
		await seal(1n)
		await child(1n, 0n, 1_000n * shares)
		const repQuote = (amount: bigint) => client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, amount] })
		expect(await quote(2n, 1n, shares / 2n)).toEqual([0n, 1n])
		const firstRep = await repQuote(shares / 2n)
		expect(firstRep).toBeGreaterThanOrEqual(500n * shares - 1n)
		expect(firstRep).toBeLessThanOrEqual(500n * shares)
		await redeem(2n, 1n, shares / 2n)
		const secondRep = await repQuote(shares / 4n)
		expect(secondRep).toBeGreaterThanOrEqual(250n * shares - 1n)
		expect(secondRep).toBeLessThanOrEqual(250n * shares)
		await redeem(2n, 1n, shares / 4n)
		expect(await repQuote(shares / 4n)).toBe(1_000n * shares - firstRep - secondRep)
		await redeem(2n, 1n, shares / 4n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
	})

	test('partial REP entitlements stay separate across questions, finality and a nested fork', async () => {
		const shares = 10n ** 18n
		await forkTwoFeeBearingQuestions(shares, 2_000n * shares)
		await redeem(2n, 1n, shares / 2n)
		const deadline = 3 * 86_400 + 10
		await schedule(2n, 1n, deadline)
		await freeze(2n, deadline + 1)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(1_000n * shares)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, shares / 2n] })).toBe(500n * shares)
		await seal(2n, deadline + 1)
		await child(2n, 0n, 1_200n * shares)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 1n, shares / 2n] })).toBe(0n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 2n, shares / 4n] })).toBe(300n * shares)
		await redeem(3n, 2n, shares / 4n, deadline + 1)
		await redeem(2n, 1n, shares / 2n, deadline + 1)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 2n, (3n * shares) / 4n] })).toBe(900n * shares)
	})

	test('a nested fork preserves old REP and assigns new REP by remaining precise units', async () => {
		const shares = 10n ** 18n
		await forkTwoFeeBearingQuestions(shares, 2_000n * shares)
		await redeem(2n, 1n, shares / 2n)
		await seal(2n)
		await child(2n, 0n, 3_500n * shares)
		// The first question retains half a raw unit; the second retains one.
		// Newly surrendered REP follows that 1:2 ratio, while old REP stays owned.
		const expectedFirst = 250n * shares + (1_000n * shares) / 3n
		const expectedSecond = 1_000n * shares + (4_000n * shares) / 3n
		const firstRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 1n, shares / 4n] })
		const secondRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 2n, shares] })
		expect(firstRep).toBeGreaterThanOrEqual(expectedFirst - 1n)
		expect(firstRep).toBeLessThanOrEqual(expectedFirst + 1n)
		expect(secondRep).toBeGreaterThanOrEqual(expectedSecond - 1n)
		expect(secondRep).toBeLessThanOrEqual(expectedSecond + 1n)
		await redeem(3n, 1n, shares / 4n)
		await redeem(3n, 2n, shares)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 1n, shares / 4n] })).toBe(3_500n * shares - firstRep - secondRep)
		await redeem(3n, 1n, shares / 4n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [3n] })).toBe(0n)
	})

	test.each([false, true])('partial REP claims and moved deadlines preserve shared finality corrections (named: %s)', async named => {
		const shares = 10n ** 18n
		await forkTwoFeeBearingQuestions(shares, 2_000n * shares)
		const deadline = 3 * 86_400 + 10
		await schedule(2n, 1n, deadline)
		await schedule(2n, 2n, deadline)
		await redeem(2n, 1n, shares / 2n)
		await redeem(2n, 2n, shares / 4n)
		await schedule(2n, 1n, deadline + 100)
		if (named) await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'finalizeQuestion', args: [2n, 2n, deadline + 1] }))
		await freeze(2n, deadline + 1)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(500n * shares)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, shares / 2n] })).toBe(500n * shares)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 2n, (3n * shares) / 4n] })).toBe(750n * shares)
		await freeze(2n, deadline + 101)
		await redeem(2n, 1n, shares / 2n, deadline + 101)
		await redeem(2n, 2n, (3n * shares) / 4n, deadline + 101)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
	})

	test('repeated nested forks wrap the REP index without changing partial-share ownership', async () => {
		const shares = 10n ** 18n
		const recovery = 1n << 127n
		await mint(1n, 1n, shares)
		await fee(1n, 1n, shares - 1n)
		await seal(1n)
		await child(1n, 0n, recovery)
		let supply = shares
		for (let bookId = 2n; bookId <= 7n; bookId++) {
			const payout = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [bookId, 1n, supply / 2n] })
			// Each Q128 allocation can retain at most one raw REP unit as dust.
			expect(payout).toBeGreaterThanOrEqual(recovery / 2n - (bookId - 1n))
			expect(payout).toBeLessThanOrEqual(recovery / 2n)
			await redeem(bookId, 1n, supply / 2n)
			expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [bookId] })).toBe(recovery - payout)
			supply /= 2n
			await seal(bookId)
			await child(bookId, 0n, recovery)
		}
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [8n, 1n, supply] })).toBe(recovery)
	})

	test('lazy fees before a later fork cannot allocate new REP to already exhausted units', async () => {
		await mint(1n, 1n, 1_000n)
		await seal(1n)
		await child(1n, 1_000n, 1_000n)
		await redeem(2n, 1n, 1_000n)
		await mint(2n, 1n, 1_000n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [2n, 1n, 5n * 1_000_000_000n, 100, 0] }))
		await seal(2n, 100)
		await child(2n, 0n, 500n * 10n ** 18n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 1n, 500n] })).toBe(250n * 10n ** 18n)
		await redeem(3n, 1n, 500n, 100)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 1n, 500n] })).toBe(250n * 10n ** 18n)
	})

	test('REP precision bounds reject oversized books and allocations before modular accounting', async () => {
		const scale = 1n << 128n
		await expect(mint(1n, 1n, scale)).rejects.toThrow('Settlement cash too large')
		const maximumRaw = (scale - 1n) / 1_000_000_000n
		await expect(mint(1n, 1n, maximumRaw + 1n)).rejects.toThrow('Settlement units too large')
		await mint(1n, 1n, maximumRaw)
		await seal(1n)
		await expect(child(1n, 0n, scale)).rejects.toThrow('Invalid child recovery REP')
		await child(1n, 0n, scale - 1n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, maximumRaw] })).toBe(scale - 1n)
		await createBookWithFees(client, address, 0)
		await mint(3n, 1n, 1000n)
		await seal(3n)
		await child(3n, 1000n, scale - 1n)
		await expect(recoveryMintQuote(4n, 1n, 1n)).rejects.toThrow('Recovery REP too large')
		await expect(client.writeContract({ ...target(), functionName: 'mintWithRecoveryRep', args: [4n, 1n, 1n, 0] })).rejects.toThrow('Recovery REP too large')
	})

	test('#1320 a recovery REP quote beyond 2^256 scaled REP reverts with the precision bound instead of panicking', async () => {
		// One remaining outcome share carries nearly 2^127 REP; adding 3e29 shares would need about 1e52 attoREP.
		await mint(1n, 1n, 1n)
		await seal(1n, 0)
		await child(1n, 1n, (1n << 127n) - 1n)
		const cash = 300_000_000_000n * 10n ** 18n
		await expect(recoveryMintQuote(2n, 1n, cash)).rejects.toThrow('Recovery REP too large')
		await expect(client.writeContract({ ...target(), functionName: 'mintWithRecoveryRep', args: [2n, 1n, cash, 0] })).rejects.toThrow('Recovery REP too large')
	})

	test('partial basket redemptions conserve every REP unit and the final holder receives the remainder', async () => {
		await mint(1n, 1n, 7n)
		await mint(1n, 2n, 4n)
		await seal(1n)
		await child(1n, 5n, 19n)
		const repQuote = (q: bigint, shares: bigint) => client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, q, shares] })
		expect(await repQuote(1n, 3n)).toBe(5n)
		await redeem(2n, 1n, 3n)
		expect(await repQuote(2n, 4n)).toBe(6n)
		await redeem(2n, 2n, 4n)
		expect(await repQuote(1n, 4n)).toBe(8n)
		await redeem(2n, 1n, 4n)
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
	})

	test('cash-funded recovery books require proportional REP for old questions and give fresh questions no old REP', async () => {
		await mint(1n, 1n, 100n)
		await seal(1n)
		await child(1n, 100n, 200n)
		const required = await recoveryMintQuote(2n, 1n, 100n)
		expect(required).toBeGreaterThan(0n)
		expect((await client.simulateContract({ ...target(), functionName: 'mintWithRecoveryRep', args: [2n, 1n, 100n, 0] })).result[1]).toBe(required)
		await mint(2n, 2n, 100n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 2n, 100n] })).toBe(0n)
		await fee(2n, 1n, 1n)
		expect((await book(2n)).slice(0, 3)).toEqual([199n, 199n, 1n])
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(200n)
		const oldRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 100n] })
		expect(oldRep).toBeGreaterThanOrEqual(199n)
		expect(oldRep).toBeLessThanOrEqual(200n)
	})

	test('finalized REP stays in its source tranche across another fork', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await seal(1n)
		await child(1n, 150n, 600n)
		const deadline = 3 * 86_400 + 10
		await schedule(2n, 1n, deadline)
		await freeze(2n, deadline + 1)
		const activeRep = await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })
		const frozenRep = await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 100n] })
		expect(activeRep).toBeGreaterThanOrEqual(400n)
		expect(activeRep).toBeLessThanOrEqual(401n)
		expect(activeRep + frozenRep).toBe(600n)
		await seal(2n, deadline + 1)
		await child(2n, 50n, activeRep)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 100n] })).toBe(frozenRep)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 1n, 100n] })).toBe(0n)
		await expect(redeem(3n, 1n, 100n, deadline + 1)).rejects.toThrow('Use source final claim')
		await redeem(2n, 1n, 100n, deadline + 1)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [3n, 2n, 200n] })).toBe(activeRep)
	})

	test('trader shares exhaust their inherited cash and REP baskets', async () => {
		await mint(1n, 1n, 100n)
		await expect(redeem(1n, 1n, 101n)).rejects.toThrow('Invalid outcome burn')
		await seal(1n)
		await child(1n, 50n, 200n)
		expect(await client.readContract({ ...target(), functionName: 'quoteRecoveryRep', args: [2n, 1n, 100n] })).toBe(200n)
		await redeem(2n, 1n, 100n)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(0n)
	})
	test('a fully chosen child preserves cash after a fractional redemption carries its dust to fees', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 100n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 600_000_000n, 100, 0] }))
		await freeze(1n, 1)
		await redeem(1n, 1n, 1n, 1)
		const cash = (await book(1n))[0]
		// #1827: the dropped fraction joins the fee carry instead of raising the remaining units' value.
		expect(cash).toBe((await book(1n))[1])
		await seal(1n, 1)
		await child(1n, cash)
		expect((await book(2n))[0]).toBe(cash)
		expect(await client.readContract({ ...target(), functionName: 'scaledUnits', args: [2n] })).toBe(await client.readContract({ ...target(), functionName: 'scaledUnits', args: [1n] }))
		await redeem(2n, 1n, 99n, 1)
		await redeem(2n, 2n, 100n, 1)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
	})

	test('fractional streams preserve exact aggregate claim units and carry cash dust across checkpoints', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 100n)
		for (const id of [1n, 2n]) await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, id, 600_000_000n, 100, 0] }))
		for (const timestamp of [1, 2, 3]) {
			await freeze(1n, timestamp)
			const [a] = await client.readContract({ ...target(), functionName: 'scaledQuestion', args: [1n, 1n] })
			const [b] = await client.readContract({ ...target(), functionName: 'scaledQuestion', args: [1n, 2n] })
			expect(a.units + b.units).toBe(await client.readContract({ ...target(), functionName: 'scaledUnits', args: [1n] }))
			expect((await book(1n))[2]).toBe((BigInt(timestamp) * 12n) / 10n)
			// The 1:1 target plus fractional fee carry still requires the remaining raw cash.
			expect(await client.readContract({ ...target(), functionName: 'requiredCash', args: [1n] })).toBe((await book(1n))[0])
		}
		const first = (await client.simulateContract({ ...target(), functionName: 'redeem', args: [1n, 1n, 100n, 3] })).result[0]
		await redeem(1n, 1n, 100n, 3)
		const second = (await client.simulateContract({ ...target(), functionName: 'redeem', args: [1n, 2n, 100n, 3] })).result[0]
		await redeem(1n, 2n, 100n, 3)
		expect(first + second + (await book(1n))[2]).toBe(200n)
		expect(await client.readContract({ ...target(), functionName: 'scaledUnits', args: [1n] })).toBe(0n)
	})

	test('minimum backing floor prevents fee exhaustion and keeps proportional entry available', async () => {
		await deployBook(10n ** 12n)
		const supply = 10n ** 18n
		const reserve = 10n ** 12n
		await mint(1n, 1n, supply)
		await fee(1n, 1n, supply - reserve + 1n)
		expect((await question(1n, 1n))[0].units).toBe(supply)
		await fee(1n, 1n, supply - reserve)
		expect(await quote(1n, 1n, supply)).toEqual([reserve, reserve])
		await mint(1n, 1n, reserve)
		expect((await question(1n, 1n))[0]).toMatchObject({ units: 2n * reserve, outcomeSupplyAttoShares: 2n * supply })
		await redeem(1n, 1n, supply)
		await fee(1n, 1n, 1n)
		expect((await question(1n, 1n))[0].units).toBe(reserve)
		await redeem(1n, 1n, supply)
		await mint(1n, 1n, 10n)
		expect((await question(1n, 1n))[0].outcomeSupplyAttoShares).toBe(10n)
	})

	test('lazy fee streams stop above the backing floor without a question checkpoint', async () => {
		await deployBook(10n ** 12n)
		const supply = 10n ** 18n
		const rate = 10n ** 12n
		await mint(1n, 1n, supply)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, rate * 1_000_000_000n, 1_000_000, 0] }))
		await freeze(1n, 1_000_000)
		expect((await book(1n)).slice(0, 3)).toEqual([rate, rate, supply - rate])
		expect((await question(1n, 1n))[0].units).toBe(rate)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, rate * 1_000_000_000n, 1_000_001, 1_000_000] }))
		expect((await question(1n, 1n))[0].feeRateAttoEthPerSecond).toBe(0n)
	})

	test('rounded backing floors survive partial burns, replacement and later finality', async () => {
		const minimum = 37n * 10n ** 16n
		await deployBook(minimum)
		await mint(1n, 1n, 101n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 9n * 1_000_000_000n, 100, 0] }))
		await redeem(1n, 1n, 13n, 3)
		await freeze(1n, 100)
		const state = (await question(1n, 1n))[0]
		const reserve = (state.outcomeSupplyAttoShares * minimum + 10n ** 18n - 1n) / 10n ** 18n
		expect(state.units).toBeGreaterThanOrEqual(reserve)
		expect((await book(1n))[0]).toBe(state.units)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 1n * 1_000_000_000n, 200, 100] }))
		await freeze(1n, 200)
		const finalBacking = (await question(1n, 1n))[0].units
		// Whole-second streams may leave less than one raw unit above the floor.
		expect(finalBacking).toBeGreaterThanOrEqual(reserve)
		expect(finalBacking).toBeLessThanOrEqual(reserve + 1n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 0n * 1_000_000_000n, 0, 200] }))
		await schedule(1n, 1n, 201, 200)
		await freeze(1n, 202)
		expect(await quote(1n, 1n, state.outcomeSupplyAttoShares)).toEqual([finalBacking, finalBacking])
		await redeem(1n, 1n, state.outcomeSupplyAttoShares, 202)
	})

	test('individual finalization and fork sealing reserve disjoint claims at a shared deadline', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await mint(1n, 3n, 300n)
		for (const id of [1n, 2n]) await schedule(1n, id, 100)
		const finalize = (timestamp: number) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'finalizeQuestion', args: [1n, 1n, timestamp] }))
		await finalize(100)
		expect((await question(1n, 1n))[1]).toBe(0n)
		await finalize(101)
		const frozen = (await question(1n, 1n))[1]
		expect(frozen).not.toBe(0n)
		expect((await question(1n, 2n))[1]).toBe(0n)
		expect((await book(1n)).slice(0, 2)).toEqual([500n, 500n])
		await seal(1n, 101)
		expect((await book(1n)).slice(0, 2)).toEqual([300n, 300n])
		expect((await question(1n, 1n))[1]).toBe(frozen)
		expect((await question(1n, 2n))[1]).not.toBe(0n)
		await child(1n, 300n)
		expect(await quote(2n, 1n, 100n)).toEqual([0n, 0n])
		expect(await quote(2n, 2n, 200n)).toEqual([0n, 0n])
		expect(await quote(2n, 3n, 300n)).toEqual([300n, 300n])
		await redeem(1n, 1n, 100n, 101)
		await redeem(1n, 2n, 200n, 101)
		expect(await quote(1n, 1n, 100n)).toEqual([0n, 0n])
	})

	test('frozen-claim and child-book events report units in the same descaled measure as totals and redemptions', async () => {
		const settlementEvents = async (hash: Hash) => (await client.getTransactionReceipt({ hash })).logs.map(log => decodeEventLog({ abi: artifact.abi, data: log.data, topics: log.topics }))
		const frozenClaims = async (hash: Hash) => {
			for (const event of await settlementEvents(hash)) if (event.eventName === 'FinalClaimsFrozen') return event.args
			throw new Error('Missing FinalClaimsFrozen event')
		}
		const redemption = async (hash: Hash) => {
			for (const event of await settlementEvents(hash)) if (event.eventName === 'SettlementRedeemed') return event.args
			throw new Error('Missing SettlementRedeemed event')
		}
		const createdBook = async (hash: Hash) => {
			for (const event of await settlementEvents(hash)) if (event.eventName === 'BookCreated') return event.args
			throw new Error('Missing BookCreated event')
		}
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 300n)
		await schedule(1n, 1n, 100)
		const frozen = await frozenClaims(await freeze(1n, 101))
		expect((await book(1n))[1]).toBe(300n)
		expect(frozen.units).toBe(100n)
		expect(frozen.cashAttoEth).toBe(100n)
		const redeemed = await redemption(await redeem(1n, 1n, 100n, 101))
		expect(redeemed.units).toBe(frozen.units)
		await seal(1n, 101)
		const created = await createdBook(await child(1n, 300n))
		expect(created.units).toBe((await book(2n))[1])
		expect(created.units).toBe(300n)
	})

	test('strict finality cutoff preserves finalized parent money and interrupts equal-deadline claims', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await mint(1n, 3n, 300n)
		await schedule(1n, 1n, 99)
		await schedule(1n, 2n, 100)
		await seal(1n, 100)
		expect((await book(1n)).slice(0, 2)).toEqual([500n, 500n])
		expect((await question(1n, 1n))[1]).toBe(1n)
		expect((await question(1n, 2n))[1]).toBe(0n)
		await child(1n, 250n)
		await expect(redeem(2n, 1n, 100n, 100)).rejects.toThrow('Use source final claim')
		await redeem(1n, 1n, 100n, 100)
		expect(await quote(2n, 1n, 100n)).toEqual([0n, 0n])
		expect([...(await client.readContract({ ...target(), functionName: 'frozenBooks', args: [1n] }))]).toEqual([0n, 0n, 1n, 0n])
		expect((await book(2n)).slice(0, 2)).toEqual([250n, 500n])
		await freeze(2n, 100)
		expect((await book(2n)).slice(0, 2)).toEqual([250n, 500n])
		expect((await question(2n, 2n))[1]).toBe(0n)
		await freeze(2n, 101)
		expect((await book(2n)).slice(0, 2)).toEqual([150n, 300n])
		expect((await question(2n, 2n))[1]).toBe(2n)
		expect(await quote(2n, 2n, 200n)).toEqual([100n, 200n])
	})

	test('a real partial maturity on a full timestamp path does not charge the caller for copied ancestors', async () => {
		for (let bit = 0; bit < 48; bit++) {
			const questionId = BigInt(bit + 1)
			await mint(1n, questionId, 1n)
			await schedule(1n, questionId, Number(1n << BigInt(bit)))
		}
		const hash = await freeze(1n, 2)
		const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ partialTimestampMaturityGas: gas })
		expect(gas).toBeLessThan(600_000n)
		expect((await book(1n)).slice(0, 2)).toEqual([47n, 47n])
		expect(await quote(1n, 1n, 1n)).toEqual([1n, 1n])
		expect((await question(1n, 2n))[1]).toBe(0n)
	})

	test('quotes the first partial final redemption after reservation rounding and conserves the residual', async () => {
		await mint(1n, 1n, 3n)
		await mint(1n, 2n, 1n)
		await seal(1n, 0)
		await child(1n, 2n)
		const cutoff = 3 * 86_400 + 2
		await schedule(2n, 1n, cutoff - 1)
		for (const timestamp of [cutoff - 1, cutoff]) {
			await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'checkpointFees', args: [2n, timestamp] }))
			for (const shares of [1n, 2n, 3n]) {
				const preview = await client.readContract({ ...target(), functionName: 'quoteRedemptionAt', args: [2n, 1n, shares, timestamp] })
				const { result } = await client.simulateContract({ ...target(), functionName: 'redeem', args: [2n, 1n, shares, timestamp] })
				expect([...preview]).toEqual(result.slice(0, 2))
				if (shares === 2n) expect(preview[0]).toBe(timestamp < cutoff ? 1n : 0n)
			}
		}
		const [cash] = await client.readContract({ ...target(), functionName: 'quoteRedemption', args: [2n, 1n, 2n] })
		expect(cash).toBe(0n)
		await redeem(2n, 1n, 2n, cutoff)
		const [residual] = await client.readContract({ ...target(), functionName: 'quoteRedemption', args: [2n, 1n, 1n] })
		const [remainingCash] = await book(2n)
		expect(cash + residual + remainingCash).toBe(2n)
	})

	test('named and fork-bulk finality preserve custody with bounded rounding dust', async () => {
		for (const id of [1n, 2n, 3n, 4n]) await mint(1n, id, 1_000n)
		await seal(1n, 0)
		await child(1n, 2_002n, 2_003n)
		const cutoff = 3 * 86_400 + 2
		for (const id of [1n, 2n]) await schedule(2n, id, cutoff - 1)
		await schedule(2n, 3n, cutoff)
		const ethereum = getAnvilWindowEthereum()
		const prior = await ethereum.anvilSnapshot()
		const settle = async (named: boolean) => {
			if (named) {
				for (const id of [1n, 2n]) {
					await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'finalizeQuestion', args: [2n, id, cutoff] }))
				}
			}
			await seal(2n, cutoff)
			const frozenIds = await Promise.all([1n, 2n, 3n, 4n].map(async id => (await question(2n, id))[1]))
			expect(frozenIds.slice(0, 2).every(id => id !== 0n)).toBe(true)
			expect(frozenIds.slice(2)).toEqual([0n, 0n])
			const frozen = await Promise.all([...new Set(frozenIds.slice(0, 2))].map(id => client.readContract({ ...target(), functionName: 'frozenBooks', args: [id] })))
			const [liveCash] = await book(2n)
			const liveRep = await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })
			expect(frozen.reduce((sum, [cash]) => sum + cash, liveCash)).toBe(2_002n)
			expect(frozen.reduce((sum, [, , , rep]) => sum + rep, liveRep)).toBe(2_003n)
			return { liveCash, liveRep }
		}
		const named = await settle(true)
		await ethereum.anvilRevert(prior)
		const bulk = await settle(false)
		// With two individually rounded reservations, the live basket can retain one extra raw unit of each asset.
		expect(named.liveCash - bulk.liveCash).toBe(1n)
		expect(named.liveRep - bulk.liveRep).toBe(1n)
	})

	test('the first child finalization stays within budget on a full-depth shared deadline path', async () => {
		for (let bit = 0; bit < 48; bit++) {
			const id = BigInt(bit + 1)
			await mint(1n, id, 1n)
			await schedule(1n, id, Number(1n << BigInt(bit)))
		}
		// Keep the deepest leaf populated when one claim is finalized. That
		// forces the write to copy the path instead of pruning its last node.
		await mint(1n, 49n, 1n)
		await schedule(1n, 49n, 3)
		await mint(1n, 50n, 1n)
		await schedule(1n, 50n, 2)
		await seal(1n, 0)
		await child(1n, 50n)
		const hash = await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'finalizeQuestion', args: [2n, 2n, 3 * 86_400 + 1] }))
		const gas = (await client.getTransactionReceipt({ hash })).gasUsed
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ fullDepthChildFinalizationGas: gas })
		expect(gas).toBeLessThan(3_000_000n)
		expect((await question(2n, 2n))[1]).not.toBe(0n)
		expect((await question(2n, 50n))[1]).toBe(0n)
		expect((await question(1n, 2n))[1]).toBe(0n)
	})

	test('lifetime finality prefixes can exceed live precision bounds while inherited claims remain exact', async () => {
		const maximum = ((1n << 128n) - 1n) / 1_000_000_000n
		await mint(1n, 1n, maximum)
		await schedule(1n, 1n, 10)
		await freeze(1n, 11)
		await redeem(1n, 1n, maximum, 11)
		expect((await book(1n)).slice(0, 2)).toEqual([0n, 0n])
		await mint(1n, 2n, maximum, 12)
		await schedule(1n, 2n, 20, 12)
		await schedule(1n, 2n, 0, 12)
		await freeze(1n, 21)
		expect((await book(1n)).slice(0, 2)).toEqual([maximum, maximum])
		await schedule(1n, 2n, 30, 21)
		await freeze(1n, 31)
		expect((await book(1n)).slice(0, 2)).toEqual([0n, 0n])
		expect(await quote(1n, 2n, maximum)).toEqual([maximum, maximum])
		await freeze(1n, 31)
		await seal(1n, 31)
		await child(1n, 0n)
		await mint(2n, 3n, maximum, 31)
		const deadline = 31 + 3 * 86_400 + 1
		await schedule(2n, 3n, deadline, 31)
		await freeze(2n, deadline + 1)
		expect((await book(2n)).slice(0, 2)).toEqual([0n, 0n])
		expect(await quote(2n, 3n, maximum)).toEqual([maximum, maximum])
		expect(await quote(2n, 2n, maximum)).toEqual([0n, 0n])
		expect(await quote(1n, 2n, maximum)).toEqual([maximum, maximum])
	})

	test('zero-unit final claims stay in the source when a fork has no funded final tranche', async () => {
		await mint(1n, 1n, 100n)
		await redeem(1n, 1n, 100n)
		await schedule(1n, 1n, 99)
		expect(await client.readContract({ ...target(), functionName: 'hasLiveForkRecoveryRight', args: [1n, 1n, 100] })).toBe(false)
		await seal(1n, 100)
		expect((await question(1n, 1n))[1]).toBe(0n)
		expect(await client.readContract({ ...target(), functionName: 'hasLiveForkRecoveryRight', args: [1n, 1n, 0] })).toBe(false)
	})

	test('fork recovery eligibility preserves exact cutoffs without adding a child response floor', async () => {
		const live = (bookId: bigint, questionId: bigint, timestamp: number) => client.readContract({ address, abi: parseAbi(['function hasLiveForkRecoveryRight(uint64 bookId,uint256 questionId,uint48 forkTimestamp) view returns(bool)']), functionName: 'hasLiveForkRecoveryRight', args: [bookId, questionId, timestamp] })
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await mint(1n, 3n, 300n)
		await schedule(1n, 1n, 99)
		await schedule(1n, 2n, 100)
		expect(await live(1n, 1n, 100)).toBe(false)
		expect(await live(1n, 2n, 100)).toBe(true)
		expect(await live(1n, 3n, 100)).toBe(true)
		expect(await live(1n, 4n, 100)).toBe(false)
		await seal(1n, 100)
		expect(await live(1n, 1n, 100)).toBe(false)
		expect(await live(1n, 2n, 1_000_000)).toBe(true)
		await child(1n, 250n)
		expect(await live(2n, 1n, 101)).toBe(false)
		expect(await live(2n, 2n, 100)).toBe(true)
		expect(await live(2n, 2n, 101)).toBe(false)
		expect(await live(2n, 2n, 101 + 3 * 86_400)).toBe(false)
		await seal(2n, 100)
		expect(await live(2n, 2n, 1_000_000)).toBe(true)
	})

	test('same-deadline aggregation, canceled deadlines and partial redemption preserve frozen budgets', async () => {
		await mint(1n, 1n, 100n)
		await mint(1n, 2n, 200n)
		await fee(1n, 2n, 20n)
		await schedule(1n, 1n, 50)
		await schedule(1n, 2n, 50)
		await redeem(1n, 1n, 10n)
		await schedule(1n, 2n, 0)
		await freeze(1n, 50)
		expect((await book(1n)).slice(0, 3)).toEqual([270n, 270n, 20n])
		await freeze(1n, 51)
		expect((await book(1n)).slice(0, 3)).toEqual([180n, 180n, 20n])
		await expect(schedule(1n, 1n, 100, 51)).rejects.toThrow('Final claim fees closed')
		await expect(fee(1n, 1n, 1n, 51)).rejects.toThrow('Final claim fees closed')
		await redeem(1n, 1n, 90n, 51)
		expect((await book(1n)).slice(0, 3)).toEqual([180n, 180n, 20n])
	})

	test('nested branches isolate current state without replaying ancestors', async () => {
		await mint(1n, 1n << 255n, 100n)
		await mint(1n, (1n << 255n) + 1n, 100n)
		let current = 1n
		for (let depth = 0; depth < 12; depth++) {
			await seal(current)
			await child(current, 200n - BigInt(depth) * 2n)
			current++
			await redeem(current, 1n << 255n, 1n)
			await redeem(current, (1n << 255n) + 1n, 1n)
		}
		expect((await question(current, 1n << 255n))[0].outcomeSupplyAttoShares).toBe(88n)
		expect((await question(1n, 1n << 255n))[0].outcomeSupplyAttoShares).toBe(100n)
		const estimate = await client.estimateContractGas({ ...target(), functionName: 'redeem', args: [current, 1n << 255n, 1n, 0] })
		expect(estimate).toBeLessThan(500_000n)
	})

	test('unauthorized callers cannot create virtual funding or consume claims', async () => {
		const outsider = createWriteClient(getAnvilWindowEthereum(), TEST_ADDRESSES[1])
		await expect(writeContractAndWait(outsider, () => outsider.writeContract({ ...target(), functionName: 'mintWithRecoveryRep', args: [1n, 1n, 100n, 0] }))).rejects.toThrow('Only security pool')
		await expect(writeContractAndWait(outsider, () => outsider.writeContract({ ...target(), functionName: 'createChildBook', args: [1n, 0n, 0n] }))).rejects.toThrow('Only security pool')
	})

	test('aggregate time fees materialize question units once and preserve replacement boundaries', async () => {
		await mint(1n, 1n, 1_000n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 7n * 1_000_000_000n, 100, 0] }))
		await freeze(1n, 40)
		expect((await book(1n)).slice(0, 3)).toEqual([720n, 720n, 280n])
		expect((await question(1n, 1n))[0].units).toBe(720n)
		await mint(1n, 2n, 200n, 40)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 2n, 2n * 1_000_000_000n, 100, 40] }))
		await freeze(1n, 80)
		expect((await question(1n, 1n))[0].units).toBe(440n)
		expect((await question(1n, 2n))[0].units).toBe(120n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 3n * 1_000_000_000n, 140, 80] }))
		await freeze(1n, 140)
		expect((await book(1n)).slice(0, 3)).toEqual([340n, 340n, 860n])
		expect((await question(1n, 1n))[0].units).toBe(260n)
		expect((await question(1n, 2n))[0].units).toBe(80n)
		await redeem(1n, 1n, 1_000n, 140)
		await redeem(1n, 2n, 200n, 140)
		expect((await book(1n)).slice(0, 3)).toEqual([0n, 0n, 860n])
	})

	test('runoff never charges paused fees even after the old stream expires', async () => {
		await mint(1n, 1n, 1_000n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 10n * 1_000_000_000n, 90, 0] }))
		await seal(1n, 20)
		await child(1n, 400n, 200n)
		await freeze(2n, 60)
		expect((await question(2n, 1n))[0].units).toBe(800n)
		await freeze(2n, 1_000)
		expect((await book(2n)).slice(0, 3)).toEqual([400n, 800n, 0n])
		expect(await client.readContract({ ...target(), functionName: 'recoveryRep', args: [2n] })).toBe(200n)
		await child(1n, 0n, 400n)
		await freeze(3n, 1_000)
		expect((await question(3n, 1n))[0].units).toBe(800n)
		expect((await book(3n)).slice(0, 3)).toEqual([0n, 800n, 0n])
	})

	test('price validity pauses exact prospective fees and a full burn removes future stream liability', async () => {
		await mint(1n, 1n, 1_000n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 10n * 1_000_000_000n, 100, 0] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'setFeeAccrualEnabled', args: [1n, false, 30] }))
		await freeze(1n, 70)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'setFeeAccrualEnabled', args: [1n, true, 70] }))
		await freeze(1n, 90)
		expect((await question(1n, 1n))[0].units).toBe(500n)
		expect((await book(1n)).slice(0, 3)).toEqual([500n, 500n, 500n])
		await redeem(1n, 1n, 1_000n, 90)
		await freeze(1n, 1_000)
		expect((await book(1n)).slice(0, 3)).toEqual([0n, 0n, 500n])
	})

	test('native fee deadlines expire during fork pauses and never back-charge across two forks or runoff', async () => {
		const clockAbi = parseAbi(['function setFeeClock(uint64 bookId,uint48 nativeTimestamp)', 'function feeTimestamp(uint64 bookId) view returns(uint48)'])
		const enabled = (bookId: bigint, on: boolean, time: number) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'setFeeAccrualEnabled', args: [bookId, on, time] }))
		const clock = (bookId: bigint, time: number) => writeContractAndWait(client, () => client.writeContract({ address, abi: clockAbi, functionName: 'setFeeClock', args: [bookId, time] }))
		await mint(1n, 1n, 1_000n)
		await mint(1n, 2n, 1_000n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 1n * 1_000_000_000n, 200, 0] }))
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 2n, 2n * 1_000_000_000n, 500, 0] }))
		await seal(1n, 100)
		await child(1n, 1_700n)
		await enabled(2n, false, 100)
		await clock(2n, 400)
		await enabled(2n, true, 100)
		await freeze(2n, 150)
		expect((await question(2n, 1n))[0].units).toBe(900n)
		expect((await question(2n, 2n))[0].units).toBe(700n)
		await expect(clock(2n, 500)).rejects.toThrow('Pause fees before clock change')
		await seal(2n, 150)
		await child(2n, 1_000n)
		await enabled(3n, false, 150)
		await clock(3n, 475)
		await enabled(3n, true, 150)
		await freeze(3n, 160)
		expect((await question(3n, 2n))[0].units).toBe(700n)
		await freeze(3n, 200)
		expect(await client.readContract({ address, abi: clockAbi, functionName: 'feeTimestamp', args: [3n] })).toBe(525n)
		expect((await question(3n, 1n))[0].units).toBe(900n)
		expect((await question(3n, 2n))[0].units).toBe(700n)
		expect((await book(3n)).slice(0, 3)).toEqual([1_000n, 1_600n, 0n])
		await schedule(3n, 2n, 300, 200)
		await enabled(3n, false, 200)
		await expect(clock(3n, 524)).rejects.toThrow('Fee clock cannot go backwards')
	})

	test('a prepared child may hold a future native fee anchor while accrual stays disabled', async () => {
		const clockAbi = parseAbi(['function setFeeClock(uint64 bookId,uint48 nativeTimestamp)', 'function feeTimestamp(uint64 bookId) view returns(uint48)'])
		await seal(1n)
		await child(1n, 0n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'setFeeAccrualEnabled', args: [2n, false, 0] }))
		const future = Number((await client.getBlock()).timestamp) + 100
		await writeContractAndWait(client, () => client.writeContract({ address, abi: clockAbi, functionName: 'setFeeClock', args: [2n, future] }))
		expect(await client.readContract({ address, abi: clockAbi, functionName: 'feeTimestamp', args: [2n] })).toBe(BigInt(future))
		await expect(writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'setFeeAccrualEnabled', args: [2n, true, 0] }))).rejects.toThrow('Fee activation is in the future')
	})

	test('a bound finality schedule stops the time fee instead of hiding future deductions', async () => {
		await mint(1n, 1n, 1_000n)
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'replaceFeeStream', args: [1n, 1n, 5n * 1_000_000_000n, 100, 0] }))
		await schedule(1n, 1n, 80, 40)
		expect((await client.readContract({ ...target(), functionName: 'scaledQuestion', args: [1n, 1n] }))[0].feeRateAttoEthPerSecond).toBe(0n)
		await freeze(1n, 81)
		expect((await book(1n)).slice(0, 3)).toEqual([0n, 0n, 200n])
		expect(await quote(1n, 1n, 1_000n)).toEqual([800n, 800n])
	})
})

describe('Statoblast: immutable settlement Patricia roots', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	const target = () => ({ abi: mapArtifact.abi, address })
	// A synthetic 256-level key path exceeds the per-transaction gas cap; production keys are far shallower, so stress writes may set gas.
	const set = (root: bigint, key: bigint, value: bigint, gas?: bigint) => writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'set', args: [root, key, value], ...(gas === undefined ? {} : { gas }) }))
	const get = (root: bigint, key: bigint) => client.readContract({ ...target(), functionName: 'get', args: [root, key] })
	const floor = (root: bigint, key: bigint) => client.readContract({ ...target(), functionName: 'floor', args: [root, key] })

	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		client = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const receipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: `0x${mapArtifact.evm.bytecode.object}` }) })
		if (receipt.contractAddress === undefined) throw new Error('Persistent map deployment address missing')
		address = receipt.contractAddress
		await setBaselineSnapshot()
	})

	test('full-width keys, replacements, deletions and predecessor reads preserve old snapshots', async () => {
		const high = 1n << 255n
		await set(0n, high, 7n)
		await set(1n, 0n, 3n)
		await set(2n, high + 1n, 11n)
		await set(3n, 99n, 13n)
		await set(4n, high, 17n)
		await set(5n, 99n, 0n)
		expect(await get(4n, high)).toBe(7n)
		expect(await get(6n, high)).toBe(17n)
		expect(await floor(6n, high - 1n)).toBe(3n)
		expect(await floor(6n, high)).toBe(17n)
		expect(await floor(6n, (1n << 256n) - 1n)).toBe(11n)
		expect(await floor(4n, high - 1n)).toBe(13n)
		expect(await get(4n, 99n)).toBe(13n)
		expect(await get(6n, 99n)).toBe(0n)
	})

	test('constant-work frozen history appends match sorted ceilings across immutable fork snapshots', async () => {
		const histories: { timestamp: number; value: bigint }[][] = [[]]
		let seed = 31n
		let maximumGas = 0n
		for (let index = 1; index <= 150; index++) {
			seed = (seed * 1664525n + 1013904223n) % (1n << 32n)
			const parent = index > 128 && index % 3 === 0 ? Number(seed % BigInt(histories.length)) : index - 1
			const prior = histories[parent]
			if (prior === undefined) throw new Error('Missing frozen history model')
			const timestamp = (prior.at(-1)?.timestamp ?? 0) + 1 + Number(seed % 13n)
			const value = (1n << 248n) + BigInt(index)
			const hash = await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'appendFrozen', args: [BigInt(parent), timestamp, value] }))
			await set(BigInt(parent), BigInt(timestamp), value)
			expect(await client.readContract({ ...target(), functionName: 'frozenRoots', args: [BigInt(index)] })).toBe(BigInt(index))
			const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
			if (gas > maximumGas) maximumGas = gas
			const entries = [...prior, { timestamp, value }]
			histories.push(entries)
			for (const root of [parent, index]) {
				const model = histories[root]
				if (model === undefined) throw new Error('Missing frozen fork model')
				for (const cutoff of [0, timestamp, timestamp + 1, Number(seed % BigInt(timestamp + 1))]) {
					const expected = model.find(entry => entry.timestamp >= cutoff)?.value ?? 0n
					expect(await client.readContract({ ...target(), functionName: 'floor', args: [BigInt(root), BigInt(cutoff)] })).toBe(model.filter(entry => entry.timestamp <= cutoff).at(-1)?.value ?? 0n)
					expect(await client.readContract({ ...target(), functionName: 'frozenCeiling', args: [BigInt(root), cutoff] })).toBe(expected)
				}
			}
		}
		expect(maximumGas).toBeLessThan(200_000n)
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ frozenHistoryMaximumAppendGas: maximumGas })
		const last = histories.at(-1)?.at(-1)
		if (last === undefined) throw new Error('Missing latest frozen checkpoint')
		await expect(writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'appendFrozen', args: [150n, last.timestamp, 1n] }))).rejects.toThrow('Frozen checkpoints must advance')
		const maximumTime = Number((1n << 48n) - 1n)
		const maximumValue = (1n << 256n) - 1n
		await writeContractAndWait(client, () => client.writeContract({ ...target(), functionName: 'appendFrozen', args: [150n, maximumTime, maximumValue] }))
		expect(await client.readContract({ ...target(), functionName: 'frozenCeiling', args: [151n, maximumTime] })).toBe(maximumValue)
		expect(await client.readContract({ ...target(), functionName: 'frozenCeiling', args: [150n, maximumTime] })).toBe(0n)
	})

	test('maximum uint48 timestamp depth preserves replacement and production fee-history reads', async () => {
		await set(0n, 0n, 1n)
		for (let bit = 0; bit < 48; bit++) await set(BigInt(bit + 1), 1n << BigInt(bit), 1n)
		const replacement = await client.waitForTransactionReceipt({ hash: await set(49n, 0n, 2n) })
		expect(replacement.gasUsed).toBeLessThanOrEqual(16_777_216n)
		expect(await get(50n, 0n)).toBe(2n)
		expect(await get(49n, 0n)).toBe(1n)
		expect(await floor(50n, 0n)).toBe(2n)
		expect(await floor(50n, (1n << 48n) - 1n)).toBe(1n)
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ timestampDepth: 48, replacementGas: replacement.gasUsed })
	})

	test('mixed immutable updates agree with independent sorted-map lookups and prefix boundaries', async () => {
		const values = new Map<bigint, bigint>()
		const snapshots = [new Map<bigint, bigint>()]
		let seed = 19n
		let root = 0n
		for (let index = 0; index < 48; index++) {
			seed = (seed * 6364136223846793005n + 1442695040888963407n) % (1n << 64n)
			const key = (seed % 97n) << BigInt(index % 192)
			const value = BigInt(index + 1)
			await set(root, key, value)
			root++
			values.set(key, value)
			snapshots.push(new Map(values))
		}
		const keys = [...values.keys()].sort((a, b) => {
			if (a === b) return 0
			return a < b ? -1 : 1
		})
		for (const key of keys.filter((_, index) => index % 4 === 0)) {
			const expectedValue = values.get(key)
			if (expectedValue === undefined) throw new Error('Missing test value')
			expect(await get(root, key)).toBe(expectedValue)
			for (const snapshot of [0, 17, 31, Number(root)]) {
				const model = snapshots[snapshot]
				if (model === undefined) throw new Error('Missing persistent map snapshot')
				for (const cutoff of [key - 1n, key, key + 1n, (1n << 256n) - 1n]) {
					if (cutoff < 0n) continue
					const predecessor = [...model.keys()].filter(candidate => candidate <= cutoff).reduce<bigint | undefined>((best, candidate) => (best === undefined || candidate > best ? candidate : best), undefined)
					expect(await floor(BigInt(snapshot), cutoff)).toBe(predecessor === undefined ? 0n : (model.get(predecessor) ?? 0n))
				}
			}
		}
	})

	test('adversarial keys exercise the full 256-bit path without a historical traversal', async () => {
		await set(0n, 0n, 1n)
		let root = 1n
		for (let bit = 0; bit < 256; bit++) {
			await set(root, 1n << BigInt(bit), 1n)
			root++
		}
		expect(await get(root, 1n << 255n)).toBe(1n)
		const gas = await client.estimateContractGas({ ...target(), functionName: 'set', args: [root, 0n, 2n] })
		expect(gas).toBeLessThan(25_000_000n)
		await set(root, 0n, 2n, 25_000_000n)
		expect(await get(root + 1n, 0n)).toBe(2n)
		expect(await get(root, 0n)).toBe(1n)
		expect(await floor(root + 1n, 0n)).toBe(2n)
		expect(await floor(root, 0n)).toBe(1n)
		expect(await floor(root + 1n, (1n << 256n) - 1n)).toBe(1n)
		await set(root + 1n, 0n, 0n, 25_000_000n)
		expect(await get(root + 2n, 0n)).toBe(0n)
		expect(await floor(root + 2n, 0n)).toBe(0n)
		expect(await floor(root + 2n, 1n)).toBe(1n)
		expect(await get(root + 1n, 0n)).toBe(2n)
	})
})
