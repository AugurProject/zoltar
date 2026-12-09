import { describe, expect, test } from 'bun:test'
import { addressCloneBindings, boundCloneRuntimeCode, capitalCloneBindings, feeStreamsCloneBindings } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { priceFeedCloneBindings } from '../../testSupport/boundClones'
import { decodeEventLog, getAddress, parseAbiItem, toFunctionSelector, zeroAddress, type Address, type Hash } from '@zoltar/core-shared/evm/ethereum'
import { QuestionOutcome } from '../../testSupport/simulator/types/types'
import { SystemState } from '../../testSupport/simulator/types/statoblastTypes'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { createWriteClient, writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { approveToken, getChildUniverseId } from '../../testSupport/simulator/utils/utilities'
import { forkUniverse, getRepTokenAddress, getUniverseData, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { getQuestionLedgersEscalationGame, getSystemState } from '../../testSupport/simulator/utils/contracts/questionLedger'
import { initiateQuestionLedgerFork } from '../../testSupport/simulator/utils/contracts/questionForker'
import { getEscalationGameOutcomeState } from '../../testSupport/simulator/utils/contracts/escalationGame'
import {
	statoblast_QuestionLedger_QuestionLedger as poolArtifact,
	statoblast_QuestionForker_QuestionForker as forkerArtifact,
	statoblast_EscalationGame_EscalationGame as gameArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact,
	statoblast_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
	statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact,
	ReputationToken_ReputationToken as tokenArtifact,
	Zoltar_Zoltar as zoltarArtifact,
} from '../../types/contractArtifact'
import { useSecurityPoolFixture } from './securityPoolFixture'
import { forkCoordinatorOf } from '../../testSupport/securityPoolModules'

const outcomes = [QuestionOutcome.Invalid, QuestionOutcome.Yes, QuestionOutcome.No]
const transactionGasLimit = 16_777_216n

/** The first call frame to `target` whose calldata starts with `selector`. */
function findCallFrame(frame: unknown, target: Address, selector: string): object | undefined {
	if (typeof frame !== 'object' || frame === null) return undefined
	const to: unknown = Reflect.get(frame, 'to')
	const input: unknown = Reflect.get(frame, 'input')
	if (typeof to === 'string' && to.toLowerCase() === target.toLowerCase() && typeof input === 'string' && input.toLowerCase().startsWith(selector.toLowerCase())) return frame
	const calls: unknown = Reflect.get(frame, 'calls')
	if (Array.isArray(calls)) {
		for (const call of calls) {
			const found = findCallFrame(call, target, selector)
			if (found !== undefined) return found
		}
	}
	return undefined
}

/** Gas of the direct subcalls and creations of `frame` that reach any of `targets`. */
function subcallGasTo(frame: object, targets: readonly Address[]) {
	const calls: unknown = Reflect.get(frame, 'calls')
	if (!Array.isArray(calls)) return 0n
	let total = 0n
	for (const call of calls) {
		if (typeof call !== 'object' || call === null) continue
		const to: unknown = Reflect.get(call, 'to')
		const gasUsed: unknown = Reflect.get(call, 'gasUsed')
		if (typeof to === 'string' && typeof gasUsed === 'string' && targets.some(target => target.toLowerCase() === to.toLowerCase())) total += BigInt(gasUsed)
	}
	return total
}

describe('Statoblast: bounded fork initialization', () => {
	const fixture = useSecurityPoolFixture()

	test('one fresh branch preparation and subsequent question materialization fit tight gas caps', async () => {
		const { owner, other, base, poolFor, secondQuestionId } = fixture
		const parent = poolFor(secondQuestionId).questionLedger
		const forker = getInfraContractAddresses().questionForker
		const factory = getInfraContractAddresses().securityPoolFactory
		const coordinator = await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'forkController' })
		const gasMeasurements: Record<string, string> = {}
		const checkGas = async (hash: Hash, stage: string, limit = transactionGasLimit) => {
			const { gasUsed } = await owner().waitForTransactionReceipt({ hash })
			expect(gasUsed).toBeLessThanOrEqual(limit)
			gasMeasurements[stage] = gasUsed.toString()
		}
		const outcomeIndex = BigInt(QuestionOutcome.No)
		const childUniverse = getChildUniverseId(base.genesisUniverse, QuestionOutcome.No)
		const prepare = { abi: coordinatorArtifact.abi, address: coordinator, functionName: 'prepareBranch', args: [base.genesisUniverse, outcomeIndex], gas: 3_300_000n } as const
		const readCapital = () => owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'capitalLedger', args: [childUniverse] })
		const originToken = getRepTokenAddress(base.genesisUniverse)
		expect(await owner().readContract({ abi: tokenArtifact.abi, address: originToken, functionName: 'allowance', args: [fixture.capitalLedger, getZoltarAddress()] })).toBe((1n << 256n) - 1n)
		const infrastructure = getInfraContractAddresses()
		const ledgerImplementation = infrastructure.securityPoolCapitalLedgerImplementation
		const implementation = { abi: capitalArtifact.abi, address: ledgerImplementation } as const
		const securityPoolCaller = createWriteClient(base.mockWindow, BigInt(fixture.securityPool))
		const emptyModules = [zeroAddress, zeroAddress] as const
		await expect(owner().readContract({ ...implementation, functionName: 'universeId' })).rejects.toThrow('Module requires a clone')
		await expect(securityPoolCaller.simulateContract({ ...implementation, functionName: 'initialize', args: emptyModules })).rejects.toThrow('Module requires a clone')
		await base.mockWindow.setTime(fixture.secondEndTime + 1n)
		await approveToken(owner(), getRepTokenAddress(base.genesisUniverse), parent)
		for (const outcome of outcomes) {
			await writeContractAndWait(owner(), () => owner().writeContract({ abi: poolArtifact.abi, address: parent, functionName: 'depositWalletRepToEscalationGame', args: [outcome, 11n * 10n ** 17n * BigInt(outcome + 1)] }))
		}
		const parentGame = await getQuestionLedgersEscalationGame(owner(), parent)
		// The installed carry is three totals and three balances whatever the parent's deposit history.
		const parentStates = await Promise.all(outcomes.map(outcome => getEscalationGameOutcomeState(owner(), parentGame, outcome)))
		const parentCarryTotals = await owner().readContract({ abi: gameArtifact.abi, address: parentGame, functionName: 'getCarryTotalsAttoRep' })
		await approveToken(owner(), getRepTokenAddress(base.genesisUniverse), getZoltarAddress())
		await forkUniverse(owner(), base.genesisUniverse, base.questionId)
		const forkTime = (await getUniverseData(owner(), base.genesisUniverse)).forkTime
		const readNativeToken = () => owner().readContract({ abi: zoltarArtifact.abi, address: getZoltarAddress(), functionName: 'getRepToken', args: [childUniverse] })
		expect((await owner().readContract({ ...prepare, functionName: 'forks', args: [base.genesisUniverse] })).frozen).toBe(false)
		expect(await readCapital()).toBe(zeroAddress)
		expect(await readNativeToken()).toBe(zeroAddress)
		const branchHash = await writeContractAndWait(other(), () => other().writeContract(prepare))
		await checkGas(branchHash, 'fresh branch preparation including native REP and source freeze', prepare.gas)
		const childLedger = await readCapital()
		expect(childLedger).not.toBe(zeroAddress)
		expect(await readNativeToken()).toBe(getRepTokenAddress(childUniverse))
		expect((await owner().readContract({ ...prepare, functionName: 'forks', args: [base.genesisUniverse] })).frozen).toBe(true)
		const ledger = { abi: capitalArtifact.abi, address: childLedger } as const
		expect(await owner().readContract({ abi: tokenArtifact.abi, address: getRepTokenAddress(childUniverse), functionName: 'allowance', args: [childLedger, getZoltarAddress()] })).toBe(0n)
		await expect(other().simulateContract({ ...ledger, functionName: 'initialize', args: emptyModules })).rejects.toThrow('Only security pool')
		for (const functionName of ['lifecycleDelegate', 'repairAuctionDelegate'] as const) {
			const origin = await owner().readContract({ ...ledger, address: fixture.capitalLedger, functionName })
			expect(await owner().readContract({ ...ledger, functionName })).toBe(origin)
		}
		expect(await owner().readContract({ ...ledger, functionName: 'universeId' })).toBe(childUniverse)
		expect(await owner().readContract({ ...ledger, functionName: 'repToken' })).toBe(getRepTokenAddress(childUniverse))
		const childBindings = capitalCloneBindings({
			universeId: childUniverse,
			repToken: getRepTokenAddress(childUniverse),
			securityPool: fixture.securityPool,
			zoltar: getZoltarAddress(),
			securityMultiplierBps: await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'statoblastSecurityMultiplierBps' }),
			minimumCommitmentAttoEth: await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'minimumCommitmentAttoEth' }),
			lifecycleDelegate: infrastructure.securityPoolCapitalLifecycleDelegate,
			repairAuctionDelegate: infrastructure.securityPoolCapitalRepairAuctionDelegate,
			services: await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'services' }),
			forkAuthority: await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'forkController' }),
		})
		expect((await owner().getCode({ address: childLedger }))?.toLowerCase()).toBe(boundCloneRuntimeCode(ledgerImplementation, childBindings).toLowerCase())
		await expect(securityPoolCaller.simulateContract({ ...ledger, functionName: 'initialize', args: emptyModules })).rejects.toThrow('Capital already initialized')
		await expect(other().call({ to: childLedger, value: 1n, gas: 23_300n })).rejects.toThrow()
		const index = { abi: indexArtifact.abi, address: await owner().readContract({ ...ledger, functionName: 'commitmentIndex' }) } as const
		const streams = { abi: streamsArtifact.abi, address: await owner().readContract({ ...ledger, functionName: 'feeStreams' }) } as const
		if (process.env['REPORT_BOUNDED_FORK_GAS'] === '1') {
			// The security pool creates the ledger, index and stream clones itself in `prepareForkChild`;
			// this reports their creation and initialization within that call.
			const trace = await base.mockWindow.request({ method: 'debug_traceTransaction', params: [branchHash, { tracer: 'callTracer' }] })
			const preparation = findCallFrame(trace, fixture.securityPool, toFunctionSelector(parseAbiItem('function prepareForkChild(uint248,uint256)')))
			if (preparation === undefined) throw new Error('The branch trace did not contain the security pool fork child preparation')
			gasMeasurements['ledger branch creation'] = subcallGasTo(preparation, [childLedger, index.address, streams.address]).toString()
		}
		const indexImplementation = infrastructure.securityPoolCommitmentIndexImplementation
		const streamsImplementation = infrastructure.securityPoolCapitalFeeStreamsImplementation
		// The ledger initialized its clones in their creation transaction; even it cannot initialize them again.
		const ledgerCaller = createWriteClient(base.mockWindow, BigInt(childLedger))
		const branchBlock = await owner().getBlock({ blockNumber: (await owner().waitForTransactionReceipt({ hash: branchHash })).blockNumber })
		const streamArgs = [await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'purchaseFeePeriod' }), await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'resolutionFeePeriod' })] as const
		expect(await owner().readContract({ ...streams, functionName: 'releasedThrough' })).toBe(branchBlock.timestamp)
		// Purchase fees vest in schedule 0 over the purchase-fee period and resolution fees in schedule 1 over the resolution-fee period.
		expect(await owner().readContract({ ...streams, functionName: 'rewardDuration', args: [0] })).toBe(streamArgs[0])
		expect(await owner().readContract({ ...streams, functionName: 'rewardDuration', args: [1] })).toBe(streamArgs[1])
		expect(await owner().readContract({ ...index, functionName: 'nextBatch' })).toBe(2n)
		for (const [address, implementation, bindings] of [
			[index.address, indexImplementation, addressCloneBindings(childLedger)],
			[streams.address, streamsImplementation, feeStreamsCloneBindings({ capitalLedger: childLedger, purchaseFeePeriod: streamArgs[0], resolutionFeePeriod: streamArgs[1] })],
		] as const) {
			expect((await owner().getCode({ address }))?.toLowerCase()).toBe(boundCloneRuntimeCode(implementation, bindings).toLowerCase())
			expect(await owner().readContract({ ...index, address, functionName: 'capitalLedger' })).toBe(childLedger)
			await expect(owner().readContract({ ...index, address: implementation, functionName: 'capitalLedger' })).rejects.toThrow('Module requires a clone')
			await expect(other().call({ to: address, value: 1n, gas: 23_300n })).rejects.toThrow()
		}
		await expect(other().simulateContract({ ...index, functionName: 'initialize' })).rejects.toThrow('Only capital ledger')
		await expect(ledgerCaller.simulateContract({ ...index, functionName: 'initialize' })).rejects.toThrow('Commitment index initialized')
		await expect(ledgerCaller.simulateContract({ ...index, address: indexImplementation, functionName: 'initialize' })).rejects.toThrow('Module requires a clone')
		await expect(other().simulateContract({ ...streams, functionName: 'initialize' })).rejects.toThrow('Only capital ledger')
		await expect(ledgerCaller.simulateContract({ ...streams, functionName: 'initialize' })).rejects.toThrow('Fee streams initialized')
		await expect(ledgerCaller.simulateContract({ ...streams, address: streamsImplementation, functionName: 'initialize' })).rejects.toThrow('Module requires a clone')

		await checkGas(await initiateQuestionLedgerFork(owner(), parent), 'question fork initiation')
		const prepareFeedHash = await writeContractAndWait(other(), () => other().writeContract({ abi: factoryArtifact.abi, address: factory, functionName: 'ensurePriceFeed', args: [fixture.securityPool, childUniverse], gas: 200_000n }))
		await checkGas(prepareFeedHash, 'price feed deployment', 180_000n)
		const createdFeed = await owner().readContract({ abi: factoryArtifact.abi, address: factory, functionName: 'sharedPriceFeeds', args: [fixture.securityPool, childUniverse] })
		const preparation = await owner().waitForTransactionReceipt({ hash: prepareFeedHash })
		const factoryEvents = preparation.logs.filter(log => getAddress(log.address) === getAddress(factory)).map(log => decodeEventLog({ abi: factoryArtifact.abi, topics: log.topics, data: log.data }))
		expect(factoryEvents).toEqual([{ eventName: 'SharedPriceFeedRegistered', args: { securityPool: getAddress(fixture.securityPool), universeId: childUniverse, priceFeed: getAddress(createdFeed) } }])
		await base.mockWindow.setTime(forkTime + 56n * DAY + 1n)
		await checkGas(await writeContractAndWait(other(), () => other().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'startBranch', args: [base.genesisUniverse, BigInt(QuestionOutcome.No)], gas: transactionGasLimit })), 'shared branch migration')

		const feed = await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [childUniverse] })
		const originFeed = await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [base.genesisUniverse] })
		// Every pool's feeds, in every universe, clone the one shared implementation.
		const feedImplementation = getInfraContractAddresses().sharedPoolPriceFeedImplementation
		expect(await owner().readContract({ abi: factoryArtifact.abi, address: factory, functionName: 'sharedPriceFeedImplementation' })).toBe(feedImplementation)
		for (const [universe, address] of [
			[base.genesisUniverse, originFeed],
			[childUniverse, feed],
		] as const) {
			const token = getRepTokenAddress(universe)
			const feedRef = { abi: feedArtifact.abi, address } as const
			expect((await owner().getCode({ address }))?.toLowerCase()).toBe(boundCloneRuntimeCode(feedImplementation, priceFeedCloneBindings({ securityPool: fixture.securityPool, universeId: universe, repToken: token })).toLowerCase())
			expect(await owner().readContract({ ...feedRef, functionName: 'universeId' })).toBe(universe)
			expect(await owner().readContract({ ...feedRef, functionName: 'reputationToken' })).toBe(token)
			await expect(other().call({ to: address, value: 1n, gas: 23_300n })).rejects.toThrow()
		}
		await expect(other().simulateContract({ abi: feedArtifact.abi, address: feedImplementation, functionName: 'requestSecurityPoolPrice', args: [1n, 0n, 0n] })).rejects.toThrow('Module requires a clone')
		expect(await owner().readContract({ abi: feedArtifact.abi, address: feed, functionName: 'universeId' })).toBe(childUniverse)
		expect(await owner().readContract({ abi: feedArtifact.abi, address: feed, functionName: 'reputationToken' })).toBe(getRepTokenAddress(childUniverse))
		await expect(other().simulateContract({ abi: forkerArtifact.abi, address: forker, functionName: 'prepareSecurityPoolQuestion', args: [parent, childUniverse] })).rejects.toThrow('Fork activation window still open')
		await base.mockWindow.setTime(forkTime + 63n * DAY)
		await checkGas(await writeContractAndWait(other(), () => other().writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'finalizeBranch', args: [childUniverse] })), 'shared branch activation', 2_000_000n)
		await checkGas(await writeContractAndWait(other(), () => other().writeContract({ abi: forkerArtifact.abi, address: forker, functionName: 'prepareSecurityPoolQuestion', args: [parent, childUniverse] })), 'question preparation')
		const child = await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'getQuestionLedger', args: [secondQuestionId, childUniverse] })
		expect(await getQuestionLedgersEscalationGame(owner(), child)).toBe(zeroAddress)
		expect(await getSystemState(owner(), child)).toBe(SystemState.ForkMigration)
		await expect(owner().simulateContract({ abi: poolArtifact.abi, address: child, functionName: 'depositWalletRepToEscalationGame', args: [QuestionOutcome.Yes, 1n] })).rejects.toThrow()
		await expect(owner().simulateContract({ abi: poolArtifact.abi, address: child, functionName: 'activate' })).rejects.toThrow('Only forker')
		await checkGas(await writeContractAndWait(other(), () => other().writeContract({ abi: forkerArtifact.abi, address: forker, functionName: 'materializeSecurityPoolQuestion', args: [parent, childUniverse], gas: transactionGasLimit })), 'question materialization with carry')
		const childGame = await getQuestionLedgersEscalationGame(owner(), child)
		expect(await getSystemState(owner(), child)).toBe(SystemState.Operational)
		expect(await owner().readContract({ abi: gameArtifact.abi, address: childGame, functionName: 'forkCarryInitialized' })).toBe(true)
		expect(await owner().readContract({ abi: gameArtifact.abi, address: childGame, functionName: 'sourceGame' })).toBe(parentGame)
		expect(await owner().readContract({ abi: gameArtifact.abi, address: childGame, functionName: 'getCarryTotalsAttoRep' })).toEqual(parentCarryTotals)
		const [, activatedAt] = await owner().readContract({ ...(await forkCoordinatorOf(owner(), fixture.securityPool)), functionName: 'clocks', args: [childUniverse] })
		// Activation counts as the child's first second of security pool time, so the inherited game resumes one second before it.
		expect(await owner().readContract({ abi: gameArtifact.abi, address: childGame, functionName: 'forkResumedAt' })).toBe(BigInt(activatedAt) - 1n)
		for (const [index, outcome] of outcomes.entries()) {
			const state = await getEscalationGameOutcomeState(owner(), childGame, outcome)
			const expected = parentStates[index]
			if (expected === undefined) throw new Error('Missing parent outcome state')
			expect(parentCarryTotals.at(index)).toBe(state.inheritedUnresolvedTotalAttoRep)
			expect(state.depositCount).toBe(0n)
			expect(state.balanceAttoRep).toBe(expected.balanceAttoRep)
		}
		if (process.env['REPORT_BOUNDED_FORK_GAS'] === '1') console.log('Bounded central fork gas', gasMeasurements)
	})

	test('choose and startBranch each initialize a fresh branch with no native child', async () => {
		const { base, owner, other } = fixture
		const source = base.genesisUniverse
		const coordinator = { abi: coordinatorArtifact.abi, address: await owner().readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'forkController' }) } as const
		const nativeToken = (universe: bigint) => owner().readContract({ abi: zoltarArtifact.abi, address: getZoltarAddress(), functionName: 'getRepToken', args: [universe] })
		await fixture.prepare()
		await base.mockWindow.setTime(base.questionData.endTime + 1n)
		await approveToken(owner(), getRepTokenAddress(source), getZoltarAddress())
		await forkUniverse(owner(), source, base.questionId)
		const yes = getChildUniverseId(source, QuestionOutcome.Yes)
		const no = getChildUniverseId(source, QuestionOutcome.No)
		expect(await nativeToken(yes)).toBe(zeroAddress)
		expect(await nativeToken(no)).toBe(zeroAddress)
		const choiceHash = await writeContractAndWait(owner(), () => owner().writeContract({ ...coordinator, functionName: 'choose', args: [source, BigInt(QuestionOutcome.Yes)], gas: 4_000_000n }))
		expect(await nativeToken(yes)).toBe(getRepTokenAddress(yes))
		expect([...(await owner().readContract({ ...coordinator, functionName: 'choices', args: [source, owner().account.address] }))]).toEqual([BigInt(QuestionOutcome.Yes), true])
		const forkTime = (await getUniverseData(owner(), source)).forkTime
		await base.mockWindow.setTime(forkTime + 56n * DAY + 1n)
		const startHash = await writeContractAndWait(other(), () => other().writeContract({ ...coordinator, functionName: 'startBranch', args: [source, BigInt(QuestionOutcome.No)], gas: 4_000_000n }))
		expect(await nativeToken(no)).toBe(getRepTokenAddress(no))
		expect((await owner().readContract({ ...coordinator, functionName: 'branches', args: [no] })).slice(5, 7)).toEqual([true, true])
		expect(await owner().readContract({ ...coordinator, functionName: 'isReady', args: [no] })).toBe(false)
		if (process.env['REPORT_BOUNDED_FORK_GAS'] === '1') console.log('Fresh branch entrypoint gas', { choose: (await owner().getTransactionReceipt({ hash: choiceHash })).gasUsed, startBranch: (await owner().getTransactionReceipt({ hash: startHash })).gasUsed })
	})
})
