import { describe, expect, test } from 'bun:test'
import { decodeEventLog, getAddress, zeroAddress, type Address, type Hash } from '@zoltar/core-shared/evm/ethereum'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { DAY } from '../../testSupport/simulator/utils/constants'
import { forkUniverse, getRepTokenAddress, getUniverseData, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion } from '../../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { approveToken, getChildUniverseId, sortStringArrayByKeccak } from '../../testSupport/simulator/utils/utilities'
import {
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	statoblast_QuestionForker_QuestionForker as forkerArtifact,
	statoblast_QuestionLedger_QuestionLedger as ledgerArtifact,
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as coordinatorArtifact,
} from '../../types/contractArtifact'
import { useSecurityPoolFixture } from './securityPoolFixture'

describe('Statoblast: security pool canonical question registration', () => {
	const fixture = useSecurityPoolFixture()

	/** The ledger's accounting checkpoints and the factory's deployment event in `hash`, in log order. */
	type DeploymentEvent = { name: string; args?: { reason: bigint; settlementCollateralAttoEth: bigint; shareTokenSupplyAttoShares: bigint; lastSettlementSecurityPoolTime: bigint } }
	const deploymentEvents = async (hash: Hash, ledger: Address) => {
		const factory = getAddress(getInfraContractAddresses().securityPoolFactory)
		const receipt = await fixture.owner().getTransactionReceipt({ hash })
		return receipt.logs.flatMap((log): DeploymentEvent[] => {
			if (getAddress(log.address) === getAddress(ledger)) {
				const event = decodeEventLog({ abi: ledgerArtifact.abi, topics: log.topics, data: log.data })
				return event.eventName === 'QuestionAccountingCheckpoint'
					? [{ name: event.eventName, args: { reason: event.args.reason, settlementCollateralAttoEth: event.args.settlementCollateralAttoEth, shareTokenSupplyAttoShares: event.args.shareTokenSupplyAttoShares, lastSettlementSecurityPoolTime: event.args.lastSettlementSecurityPoolTime } }]
					: []
			}
			if (getAddress(log.address) !== factory) return []
			const event = decodeEventLog({ abi: factoryArtifact.abi, topics: log.topics, data: log.data })
			return event.eventName === 'DeployQuestionLedger' && getAddress(event.args.questionLedger) === getAddress(ledger) ? [{ name: event.eventName }] : []
		})
	}

	test('a new ledger emits its PoolInitialization checkpoint at deployment, before the factory deployment event', async () => {
		const owner = fixture.owner()
		const question = { ...fixture.base.questionData, title: 'Initialization checkpoint timing' }
		await createQuestion(owner, question, fixture.base.outcomes)
		const questionId = getQuestionId(question, fixture.base.outcomes)
		const hash = await fixture.register(questionId)
		const ledger = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'getQuestionLedger', args: [questionId, fixture.base.genesisUniverse] })
		const time = await owner.readContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'lastSettlementSecurityPoolTime' })
		expect(time).toBeGreaterThan(0n)
		// Registration's settlement sync reproduces these figures, so it adds no second checkpoint.
		expect(await deploymentEvents(hash, ledger)).toEqual([{ name: 'QuestionAccountingCheckpoint', args: { reason: 1n, settlementCollateralAttoEth: 0n, shareTokenSupplyAttoShares: 0n, lastSettlementSecurityPoolTime: time } }, { name: 'DeployQuestionLedger' }])
	})

	test.each([0n, 1n])('rejects registration at question end plus %s seconds', async offset => {
		const question = { ...fixture.base.questionData, title: `Ended registration ${offset}` }
		await createQuestion(fixture.owner(), question, fixture.base.outcomes)
		await fixture.base.mockWindow.setTime(question.endTime + offset)
		await expect(fixture.register(getQuestionId(question, fixture.base.outcomes))).rejects.toThrow()
	})

	test.each([
		{ labels: ['Apple', 'Banana', 'Cherry'], error: 'Question must have two outcomes' },
		{ labels: ['Apple', 'Banana'], error: 'First outcome must be Yes' },
		{ labels: ['Yes', 'Apple'], error: 'Second outcome must be No' },
	])('rejects noncanonical labels $labels', async ({ labels, error }) => {
		const outcomes = sortStringArrayByKeccak(labels)
		const question = { ...fixture.base.questionData, title: `Noncanonical ${labels.join('/')}` }
		await createQuestion(fixture.owner(), question, outcomes)
		await expect(fixture.register(getQuestionId(question, outcomes))).rejects.toThrow(error)
	})

	test('rejects scalar questions and nonexistent question IDs', async () => {
		const scalar = { ...fixture.base.questionData, title: 'Scalar registration', numTicks: 100n, displayValueMax: 100n, answerUnit: 'dollars' }
		await createQuestion(fixture.owner(), scalar, [])
		await expect(fixture.register(getQuestionId(scalar, []))).rejects.toThrow('Question must have two outcomes')
		await expect(fixture.register(999999999999n)).rejects.toThrow('Question does not exist')
	})

	test('lists registered ledgers by range and prepares a prepared branch feed', async () => {
		const owner = fixture.owner()
		const ledger = fixture.poolFor(fixture.base.questionId).questionLedger
		const factory = { abi: factoryArtifact.abi, address: await owner.readContract({ abi: ledgerArtifact.abi, address: ledger, functionName: 'securityPoolFactory' }) }
		const count = await owner.readContract({ ...factory, functionName: 'questionLedgerDeploymentCount' })
		expect(count).toBeGreaterThanOrEqual(2n)
		const deployments = await owner.readContract({ ...factory, functionName: 'questionLedgerDeploymentsRange', args: [0n, count] })
		expect(deployments.length).toBe(Number(count))
		expect(deployments.map(deployment => getAddress(deployment.questionLedger))).toContain(getAddress(ledger))
		const source = fixture.base.genesisUniverse
		const child = getChildUniverseId(source, 1)
		// Only the pool itself may create a feed for a universe its fork coordinator does not know yet.
		await expect(owner.simulateContract({ ...factory, functionName: 'ensurePriceFeed', args: [fixture.securityPool, child] })).rejects.toThrow('Unknown security pool universe')
		await fixture.base.mockWindow.setTime(fixture.base.questionData.endTime + 1n)
		await approveToken(owner, getRepTokenAddress(source), getZoltarAddress())
		await forkUniverse(owner, source, fixture.base.questionId)
		await writeContractAndWait(owner, () => owner.writeContract({ abi: forkerArtifact.abi, address: getInfraContractAddresses().questionForker, functionName: 'initiateQuestionLedgerFork', args: [ledger] }))
		// Anyone may prepare the branch, which deploys its REP, and then create its shared feed.
		const other = fixture.other()
		const coordinator = await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'forkController' })
		await writeContractAndWait(other, () => other.writeContract({ abi: coordinatorArtifact.abi, address: coordinator, functionName: 'prepareBranch', args: [source, 1n] }))
		const { result: feed } = await other.simulateContract({ ...factory, functionName: 'ensurePriceFeed', args: [fixture.securityPool, child] })
		await writeContractAndWait(other, () => other.writeContract({ ...factory, functionName: 'ensurePriceFeed', args: [fixture.securityPool, child] }))
		expect(getAddress(feed)).not.toBe(zeroAddress)
		expect(getAddress(await owner.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'priceFeed', args: [child] }))).toBe(getAddress(feed))
		const { result: again } = await other.simulateContract({ ...factory, functionName: 'ensurePriceFeed', args: [fixture.securityPool, child] })
		expect(getAddress(again)).toBe(getAddress(feed))

		// A fork child also checkpoints at deployment; registration adds a reconciliation only for settlement its universe already holds.
		const forker = { abi: forkerArtifact.abi, address: getInfraContractAddresses().questionForker }
		await fixture.base.mockWindow.setTime((await getUniverseData(owner, source)).forkTime + 63n * DAY)
		const { result: childLedger } = await other.simulateContract({ ...forker, functionName: 'prepareSecurityPoolQuestion', args: [ledger, child] })
		const preparation = await writeContractAndWait(other, () => other.writeContract({ ...forker, functionName: 'prepareSecurityPoolQuestion', args: [ledger, child] }))
		const childRead = { abi: ledgerArtifact.abi, address: childLedger }
		const [childCash, childSupply, childTime] = await Promise.all([owner.readContract({ ...childRead, functionName: 'settlementCollateralAttoEth' }), owner.readContract({ ...childRead, functionName: 'shareTokenSupplyAttoShares' }), owner.readContract({ ...childRead, functionName: 'lastSettlementSecurityPoolTime' })])
		const [initialization, deployment, ...rest] = await deploymentEvents(preparation, childLedger)
		expect(initialization).toEqual({ name: 'QuestionAccountingCheckpoint', args: { reason: 1n, settlementCollateralAttoEth: 0n, shareTokenSupplyAttoShares: 0n, lastSettlementSecurityPoolTime: expect.any(BigInt) } })
		expect(deployment).toEqual({ name: 'DeployQuestionLedger' })
		const initializationTime = initialization?.args?.lastSettlementSecurityPoolTime
		const reconciled = childCash !== 0n || childSupply !== 0n || childTime !== initializationTime
		expect(rest).toEqual(reconciled ? [{ name: 'QuestionAccountingCheckpoint', args: { reason: 2n, settlementCollateralAttoEth: childCash, shareTokenSupplyAttoShares: childSupply, lastSettlementSecurityPoolTime: childTime } }] : [])
	})
})
