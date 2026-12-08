import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, encodeDeployData, getAddress, keccak256, parseAbiParameters, zeroAddress, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { addressCloneBindings, boundCloneRuntimeCode, capitalCloneBindings } from '@zoltar/statoblast-shared/statoblast/securityPool'
import {
	statoblast_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate as lifecycleArtifact,
	statoblast_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate as capitalRepairAuctionArtifact,
	statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact,
	statoblast_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
	statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	statoblast_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	statoblast_SecurityPoolRepairAuction_SecurityPoolRepairAuction as repairAuctionArtifact,
	statoblast_SecurityPoolOpenAdmissionPolicy_SecurityPoolOpenAdmissionPolicy as openAdmissionArtifact,
} from '../types/contractArtifact'
import { deployContract } from '../testSupport/deployContract'
import { createWriteClient } from '../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../testSupport/simulator/utils/contracts/deployStatoblast'
import { getTestSecurityPoolModules } from '../testSupport/simulator/utils/contracts/deployTestSecurityPool'
import { getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { maximumQuestionHorizonSeconds, securityPoolEconomics, unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// Audit regression: registering with the factory used to prove nothing. Any contract could open a pool namespace and
// obtain canonical pools, and a security pool creator chose the modules that hold provider REP and trader collateral.
// The factory now deploys every security pool itself from pinned creation code and pinned module implementations,
// and initializes it in the same transaction.
const securityPoolConfigurationInputs = parseAbiParameters(
	'(address collateralToken,uint256 minimumReportCollateral,uint248 universeId,uint256 securityMultiplierBps,uint256 reportPriorityFeeAttoEthPerGas) origin,uint256 horizon,address admission,(uint256 annualFeeBps,uint256 minimumPurchaseFeeAttoEth,uint256 minimumCommitmentAttoEth,uint256 minimumOutcomeRate,uint48 purchaseFeePeriod,uint48 resolutionFeePeriod) economics',
)
const weth: Address = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2'

type RuntimeArtifact = { evm: { deployedBytecode: { object: string; immutableReferences: Readonly<Record<string, readonly { start: number; length: number }[]>> } } }
/** Runtime code with its constructor-set immutables blanked, so only the compiled logic is compared. */
function withoutImmutables(code: Hex, artifact: RuntimeArtifact) {
	let masked = code.toLowerCase()
	for (const reference of Object.values(artifact.evm.deployedBytecode.immutableReferences).flat()) {
		const start = 2 + reference.start * 2
		masked = masked.slice(0, start) + '0'.repeat(reference.length * 2) + masked.slice(start + reference.length * 2)
	}
	return masked
}

describe('audit: only security pools the factory deployed are canonical', () => {
	const fixture = useSecurityPoolFixture()
	const infrastructure = () => getInfraContractAddresses()
	const factory = () => ({ abi: factoryArtifact.abi, address: infrastructure().securityPoolFactory })
	const creationCode = (): Hex => `0x${securityPoolArtifact.evm.bytecode.object}`
	const origin = () => ({ collateralToken: weth, minimumReportCollateral: 10n ** 16n, universeId: fixture.base.genesisUniverse, securityMultiplierBps: fixture.base.statoblastSecurityMultiplierBps, reportPriorityFeeAttoEthPerGas: 10_000_000_000n })
	const configuration = () => encodeAbiParameters(securityPoolConfigurationInputs, [origin(), maximumQuestionHorizonSeconds, fixture.questionAdmissionPolicy, securityPoolEconomics])
	/** The pre-fix route: the creator deploys the security pool contract and so chooses its module implementations. */
	const deployOutsideFactory = (modules = getTestSecurityPoolModules()) =>
		deployContract(fixture.owner(), encodeDeployData({ abi: securityPoolArtifact.abi, bytecode: creationCode(), args: [infrastructure().securityPoolFactory, modules, origin(), maximumQuestionHorizonSeconds, fixture.questionAdmissionPolicy, securityPoolEconomics] }))
	const isSecurityPool = (address: Address) => fixture.owner().readContract({ ...factory(), functionName: 'isSecurityPool', args: [address] })
	const securityPoolCount = () => fixture.owner().readContract({ ...factory(), functionName: 'securityPoolCount' })
	const poolCount = () => fixture.owner().readContract({ ...factory(), functionName: 'questionLedgerDeploymentCount' })
	const isOriginReady = async (address: Address) => {
		const forks = await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address, functionName: 'forkController' })
		return fixture.owner().readContract({ abi: forkArtifact.abi, address: forks, functionName: 'isReady', args: [fixture.base.genesisUniverse] })
	}
	const initializeFrom = (address: Address, sender = fixture.other()) => sender.writeContract({ abi: securityPoolArtifact.abi, address, functionName: 'initialize', gas: 16_777_216n })
	const impersonate = async (address: Address) => {
		await fixture.base.mockWindow.impersonateAccount(address)
		await fixture.base.mockWindow.setBalance(address, unit)
		return createWriteClient(fixture.base.mockWindow, BigInt(address))
	}

	test('a contract the factory did not deploy cannot open a namespace or obtain a pool', async () => {
		const { base } = fixture
		const securityPoolsBefore = await securityPoolCount()
		const poolsBefore = await poolCount()
		const stranger = fixture.other()
		await expect(stranger.writeContract({ ...factory(), functionName: 'initializeSecurityPoolPriceFeed', args: [base.genesisUniverse, 10_000_000_000n] })).rejects.toThrow('Security pool is not canonical')
		await expect(stranger.writeContract({ ...factory(), functionName: 'deploySecurityPoolQuestionLedger', args: [base.genesisUniverse, base.questionId, base.statoblastSecurityMultiplierBps, 10_000_000_000n] })).rejects.toThrow('Security pool configuration missing')

		// Genuine security pool code with the pinned implementations is still not canonical when the factory did not create it.
		const outsider = await deployOutsideFactory()
		expect(await isSecurityPool(outsider)).toBe(false)
		// Only the factory may initialize it, so its origin never activates and it cannot accept questions.
		await expect(initializeFrom(outsider)).rejects.toThrow('Only security pool factory')
		expect(await isOriginReady(outsider)).toBe(false)
		await expect(fixture.register(base.questionId, outsider)).rejects.toThrow('Security pool configuration missing')
		const asOutsider = await impersonate(outsider)
		await expect(asOutsider.writeContract({ ...factory(), functionName: 'initializeSecurityPoolPriceFeed', args: [base.genesisUniverse, 10_000_000_000n] })).rejects.toThrow('Security pool is not canonical')
		await expect(asOutsider.writeContract({ ...factory(), functionName: 'deploySecurityPoolQuestionLedger', args: [base.genesisUniverse, fixture.secondQuestionId, base.statoblastSecurityMultiplierBps, 10_000_000_000n] })).rejects.toThrow('Security pool configuration missing')

		// The constructor accepts any implementation that holds code, so a creator-chosen capital implementation still constructs. It stays outside the factory's record.
		const chosenCapital = await deployContract(fixture.owner(), `0x${capitalArtifact.evm.bytecode.object}`)
		const withChosenModule = await deployOutsideFactory({ ...getTestSecurityPoolModules(), capital: chosenCapital })
		expect(await isSecurityPool(withChosenModule)).toBe(false)
		await expect(initializeFrom(withChosenModule)).rejects.toThrow('Only security pool factory')
		await expect(fixture.register(base.questionId, withChosenModule)).rejects.toThrow('Security pool configuration missing')

		expect(await securityPoolCount()).toBe(securityPoolsBefore)
		expect(await poolCount()).toBe(poolsBefore)
		for (const address of [outsider, withChosenModule, stranger.account.address]) expect(await fixture.owner().readContract({ ...factory(), functionName: 'sharedPriceFeeds', args: [address, base.genesisUniverse] })).toBe(zeroAddress)
	})

	test('the factory deploys only its pinned creation code with a configuration of exactly the constructor tail', async () => {
		const owner = fixture.owner()
		const deploy = (code: Hex, encodedConfiguration: Hex) => owner.writeContract({ ...factory(), functionName: 'deploySecurityPool', args: [code, encodedConfiguration], gas: 16_777_216n })
		expect(await owner.readContract({ ...factory(), functionName: 'securityPoolCreationCodeHash' })).toBe(keccak256(creationCode()))
		const before = await securityPoolCount()
		// One appended byte, and another contract's code, both hash differently.
		await expect(deploy(`${creationCode()}00`, configuration())).rejects.toThrow('Security pool creation code is not canonical')
		await expect(deploy(`0x${openAdmissionArtifact.evm.bytecode.object}`, configuration())).rejects.toThrow('Security pool creation code is not canonical')
		// A longer configuration would otherwise be read as extra constructor arguments, a shorter one would shift them.
		await expect(deploy(creationCode(), `${configuration()}${'00'.repeat(32)}`)).rejects.toThrow('Security pool configuration length invalid')
		await expect(deploy(creationCode(), `0x${configuration().slice(2 + 64)}`)).rejects.toThrow('Security pool configuration length invalid')
		await expect(deploy(creationCode(), '0x')).rejects.toThrow('Security pool configuration length invalid')
		expect(await securityPoolCount()).toBe(before)
	})

	test('a factory-deployed security pool is canonical, set up in its creation transaction and registers a question', async () => {
		const { base } = fixture
		const before = await securityPoolCount()
		// The fixture's single factory transaction deploys and initializes the pool.
		const created = await fixture.deploySecurityPool()
		expect(await isSecurityPool(created)).toBe(true)
		expect(await isOriginReady(created)).toBe(true)
		expect(await fixture.owner().readContract({ ...factory(), functionName: 'sharedPriceFeeds', args: [created, base.genesisUniverse] })).not.toBe(zeroAddress)
		expect(await securityPoolCount()).toBe(before + 1n)
		expect(getAddress(await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: created, functionName: 'factory' }))).toBe(getAddress(infrastructure().securityPoolFactory))
		// Only the factory may initialize, and only once.
		await expect(initializeFrom(created)).rejects.toThrow('Only security pool factory')
		await expect(initializeFrom(created, await impersonate(infrastructure().securityPoolFactory))).rejects.toThrow('Security pool initialized')
		await fixture.register(base.questionId, created)
		const pool = fixture.poolFor(base.questionId, base.genesisUniverse, zeroAddress, created).questionLedger
		expect(getAddress(await fixture.owner().readContract({ ...factory(), functionName: 'securityPoolOf', args: [pool] }))).toBe(getAddress(created))
		// Every pool the factory registers therefore belongs to a canonical security pool.
		expect(await isSecurityPool(await fixture.owner().readContract({ ...factory(), functionName: 'securityPoolOf', args: [fixture.poolFor(base.questionId).questionLedger] }))).toBe(true)
	})

	test('every module of a factory-deployed security pool is a correctly bound clone of its pinned implementation', async () => {
		const owner = fixture.owner()
		const infra = infrastructure()
		const created = await fixture.deploySecurityPool()
		const read = <const functionName extends 'settlement' | 'reporters' | 'forkController' | 'services' | 'collateralToken' | 'repairAuctionImplementation' | 'statoblastSecurityMultiplierBps' | 'minimumCommitmentAttoEth' | 'minimumOutcomeRate'>(functionName: functionName) =>
			owner.readContract({ abi: securityPoolArtifact.abi, address: created, functionName })
		expect(getAddress(await read('repairAuctionImplementation'))).toBe(getAddress(infra.securityPoolRepairAuctionImplementation))
		const settlement = await read('settlement')
		const capital = await fixture.capitalFor(created)
		const ledger = { abi: capitalArtifact.abi, address: capital } as const
		const zoltar = getZoltarAddress()
		const universeId = fixture.base.genesisUniverse
		const clones: readonly [string, Address, Address, Hex, RuntimeArtifact][] = [
			['settlement', settlement, infra.securityPoolSettlementImplementation, encodeAbiParameters(parseAbiParameters('address, address'), [created, await read('collateralToken')]), settlementArtifact],
			['settlement book', await owner.readContract({ abi: settlementArtifact.abi, address: settlement, functionName: 'ledger' }), infra.securityPoolSettlementBookImplementation, encodeAbiParameters(parseAbiParameters('address, uint256'), [settlement, await read('minimumOutcomeRate')]), bookArtifact],
			['reporter ledger', await read('reporters'), infra.securityPoolReporterLedgerImplementation, encodeAbiParameters(parseAbiParameters('address, address'), [created, zoltar]), reporterArtifact],
			['fork coordinator', await read('forkController'), infra.securityPoolForkCoordinatorImplementation, encodeAbiParameters(parseAbiParameters('address, address, uint248'), [created, zoltar, universeId]), forkArtifact],
			['services', await read('services'), infra.securityPoolServicesImplementation, addressCloneBindings(created), servicesArtifact],
			[
				'capital ledger',
				capital,
				infra.securityPoolCapitalLedgerImplementation,
				capitalCloneBindings({
					universeId,
					repToken: getRepTokenAddress(universeId),
					securityPool: created,
					zoltar,
					securityMultiplierBps: await read('statoblastSecurityMultiplierBps'),
					minimumCommitmentAttoEth: await read('minimumCommitmentAttoEth'),
					lifecycleDelegate: infra.securityPoolCapitalLifecycleDelegate,
					repairAuctionDelegate: infra.securityPoolCapitalRepairAuctionDelegate,
				}),
				capitalArtifact,
			],
			['commitment index', await owner.readContract({ ...ledger, functionName: 'commitmentIndex' }), infra.securityPoolCommitmentIndexImplementation, addressCloneBindings(capital), indexArtifact],
			['fee streams', await owner.readContract({ ...ledger, functionName: 'feeStreams' }), infra.securityPoolCapitalFeeStreamsImplementation, addressCloneBindings(capital), streamsArtifact],
		]
		const implementations: readonly [string, Address, RuntimeArtifact][] = [
			...clones.map(([label, , implementation, , artifact]): [string, Address, RuntimeArtifact] => [label, implementation, artifact]),
			['capital lifecycle delegate', infra.securityPoolCapitalLifecycleDelegate, lifecycleArtifact],
			['capital repair-auction delegate', infra.securityPoolCapitalRepairAuctionDelegate, capitalRepairAuctionArtifact],
			['repair auction', infra.securityPoolRepairAuctionImplementation, repairAuctionArtifact],
		]
		for (const [label, clone, implementation, bindings] of clones) {
			expect({ label, code: (await owner.getCode({ address: clone }))?.toLowerCase() }).toEqual({ label, code: boundCloneRuntimeCode(implementation, bindings).toLowerCase() })
		}
		for (const [label, implementation, artifact] of implementations) {
			const code = await owner.getCode({ address: implementation })
			if (code === undefined) throw new Error(`${label} implementation code missing`)
			expect({ label, code: withoutImmutables(code, artifact) }).toEqual({ label, code: withoutImmutables(`0x${artifact.evm.deployedBytecode.object}`, artifact) })
		}
		expect(getAddress(await owner.readContract({ ...ledger, functionName: 'securityPool' }))).toBe(getAddress(created))
	})
})
