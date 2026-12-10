import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, encodeDeployData, getAddress, getCreateAddress, parseAbiParameters, zeroAddress, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { addressCloneBindings, boundCloneInitCode, boundCloneRuntimeCode, capitalCloneBindings, feeStreamsCloneBindings } from '@zoltar/statoblast-shared/statoblast/securityPool'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate as lifecycleArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate as capitalRepairAuctionArtifact,
	statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as indexArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as streamsArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_securityPool_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction as repairAuctionArtifact,
} from '../types/contractArtifact'
import { deployContract } from '../testSupport/deployContract'
import { createWriteClient } from '../testSupport/simulator/utils/clients'
import { getInfraContractAddresses } from '../testSupport/simulator/utils/contracts/deployStatoblast'
import { getTestSecurityPoolModules } from '../testSupport/simulator/utils/contracts/deployTestSecurityPool'
import { getRepTokenAddress, getZoltarAddress } from '../testSupport/simulator/utils/contracts/zoltar'
import { maximumQuestionHorizonSeconds, securityPoolEconomics, unit, useSecurityPoolFixture } from './statoblast/securityPoolFixture'

// Audit regression: registering with the factory used to prove nothing. Any contract could open a pool namespace and
// obtain canonical pools, and a security pool creator chose the modules that hold provider REP and trader collateral.
// The factory now deploys every security pool itself as a clone of the implementation its constructor created with
// pinned module implementations, and initializes it in the same transaction.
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
	const origin = () => ({ collateralToken: weth, minimumReportCollateral: 10n ** 16n, universeId: fixture.base.genesisUniverse, securityMultiplierBps: fixture.base.statoblastSecurityMultiplierBps, reportPriorityFeeAttoEthPerGas: 10_000_000_000n })
	const configuration = () => encodeAbiParameters(securityPoolConfigurationInputs, [origin(), maximumQuestionHorizonSeconds, fixture.questionAdmissionPolicy, securityPoolEconomics])
	/** The pre-fix route: the creator deploys the security pool implementation and a clone of it, and so chooses its module implementations. */
	const deployOutsideFactory = async (modules = getTestSecurityPoolModules()) => {
		const implementation = await deployContract(fixture.owner(), encodeDeployData({ abi: securityPoolArtifact.abi, bytecode: `0x${securityPoolArtifact.evm.bytecode.object}`, args: [getZoltarAddress(), modules] }))
		return deployContract(fixture.owner(), boundCloneInitCode(implementation, configuration()))
	}
	const isSecurityPool = (address: Address) => fixture.owner().readContract({ ...factory(), functionName: 'isSecurityPool', args: [address] })
	const securityPoolCount = () => fixture.owner().readContract({ ...factory(), functionName: 'securityPoolCount' })
	const poolCount = () => fixture.owner().readContract({ ...factory(), functionName: 'questionLedgerDeploymentCount' })
	const isOriginReady = async (address: Address) => {
		const forks = await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address, functionName: 'forkController' })
		// An uninitialized pool has created no modules, so it has no fork coordinator.
		if (forks === zeroAddress) return false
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
		await expect(stranger.writeContract({ ...factory(), functionName: 'ensurePriceFeed', args: [stranger.account.address, base.genesisUniverse] })).rejects.toThrow('Security pool is not canonical')
		await expect(stranger.writeContract({ ...factory(), functionName: 'deploySecurityPoolQuestionLedger', args: [base.genesisUniverse, base.questionId] })).rejects.toThrow('Security pool is not canonical')

		// Genuine security pool code with the pinned implementations is still not canonical when the factory did not create it.
		const outsider = await deployOutsideFactory()
		expect(await isSecurityPool(outsider)).toBe(false)
		// Only the factory may initialize it, so its origin never activates and it cannot accept questions.
		await expect(initializeFrom(outsider)).rejects.toThrow('Only security pool factory')
		expect(await isOriginReady(outsider)).toBe(false)
		// Its implementation trusts the account that deployed it as its factory, never the canonical factory, so it cannot register a question.
		expect(getAddress(await fixture.owner().readContract({ abi: securityPoolArtifact.abi, address: outsider, functionName: 'factory' }))).toBe(getAddress(fixture.owner().account.address))
		await expect(fixture.register(base.questionId, outsider)).rejects.toThrow()
		const asOutsider = await impersonate(outsider)
		await expect(asOutsider.writeContract({ ...factory(), functionName: 'ensurePriceFeed', args: [outsider, base.genesisUniverse] })).rejects.toThrow('Security pool is not canonical')
		await expect(asOutsider.writeContract({ ...factory(), functionName: 'deploySecurityPoolQuestionLedger', args: [base.genesisUniverse, fixture.secondQuestionId] })).rejects.toThrow('Security pool is not canonical')

		// A creator-chosen capital implementation still constructs and clones. It stays outside the factory's record.
		const chosenCapital = await deployContract(fixture.owner(), `0x${capitalArtifact.evm.bytecode.object}`)
		const withChosenModule = await deployOutsideFactory({ ...getTestSecurityPoolModules(), capital: chosenCapital })
		expect(await isSecurityPool(withChosenModule)).toBe(false)
		await expect(initializeFrom(withChosenModule)).rejects.toThrow('Only security pool factory')
		await expect(fixture.register(base.questionId, withChosenModule)).rejects.toThrow()

		expect(await securityPoolCount()).toBe(securityPoolsBefore)
		expect(await poolCount()).toBe(poolsBefore)
		for (const address of [outsider, withChosenModule, stranger.account.address]) expect(await fixture.owner().readContract({ ...factory(), functionName: 'sharedPriceFeeds', args: [address, base.genesisUniverse] })).toBe(zeroAddress)
	})

	test('the factory clones only its own implementation with a configuration of exactly the 13 bound words', async () => {
		const owner = fixture.owner()
		const deploy = (encodedConfiguration: Hex) => owner.writeContract({ ...factory(), functionName: 'deploySecurityPool', args: [encodedConfiguration], gas: 16_777_216n })
		// The factory's constructor creates the question ledger implementation and then the security pool implementation.
		expect(getAddress(await owner.readContract({ ...factory(), functionName: 'securityPoolImplementation' }))).toBe(getCreateAddress({ from: infrastructure().securityPoolFactory, nonce: 2n }))
		const before = await securityPoolCount()
		// A longer configuration would bind a word the pool never reads, a shorter one would shift them.
		await expect(deploy(`${configuration()}${'00'.repeat(32)}`)).rejects.toThrow('Security pool configuration length invalid')
		await expect(deploy(`0x${configuration().slice(2 + 64)}`)).rejects.toThrow('Security pool configuration length invalid')
		await expect(deploy('0x')).rejects.toThrow('Security pool configuration length invalid')
		// A word outside its type fails decoding in `initialize`, so no getter ever truncates it.
		const dirtyUniverse: Hex = `0x${configuration().slice(2, 2 + 64 * 2)}${'ff'.repeat(32)}${configuration().slice(2 + 64 * 3)}`
		await expect(deploy(dirtyUniverse)).rejects.toThrow()
		expect(await securityPoolCount()).toBe(before)
		// The shared implementation binds nothing, so it can never be initialized or used.
		const implementation = await owner.readContract({ ...factory(), functionName: 'securityPoolImplementation' })
		await expect(owner.readContract({ abi: securityPoolArtifact.abi, address: implementation, functionName: 'originUniverseId' })).rejects.toThrow('Module requires a clone')
		await expect(initializeFrom(implementation, await impersonate(infrastructure().securityPoolFactory))).rejects.toThrow('Module requires a clone')
	})

	test('a factory-deployed security pool is canonical, set up in its creation transaction and registers a question', async () => {
		const { base } = fixture
		const before = await securityPoolCount()
		// The fixture's single factory transaction deploys the pool and creates its origin price feed.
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
		const read = <const functionName extends 'settlement' | 'reporters' | 'forkController' | 'services' | 'collateralToken' | 'repairAuctionImplementation' | 'statoblastSecurityMultiplierBps' | 'minimumCommitmentAttoEth' | 'minimumOutcomeRate' | 'purchaseFeePeriod' | 'resolutionFeePeriod'>(
			functionName: functionName,
		) => owner.readContract({ abi: securityPoolArtifact.abi, address: created, functionName })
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
					services: await read('services'),
					forkAuthority: await read('forkController'),
				}),
				capitalArtifact,
			],
			['commitment index', await owner.readContract({ ...ledger, functionName: 'commitmentIndex' }), infra.securityPoolCommitmentIndexImplementation, addressCloneBindings(capital), indexArtifact],
			['fee streams', await owner.readContract({ ...ledger, functionName: 'feeStreams' }), infra.securityPoolCapitalFeeStreamsImplementation, feeStreamsCloneBindings({ capitalLedger: capital, purchaseFeePeriod: await read('purchaseFeePeriod'), resolutionFeePeriod: await read('resolutionFeePeriod') }), streamsArtifact],
		]
		const securityPoolImplementation = await owner.readContract({ ...factory(), functionName: 'securityPoolImplementation' })
		expect((await owner.getCode({ address: created }))?.toLowerCase()).toBe(boundCloneRuntimeCode(securityPoolImplementation, configuration()).toLowerCase())
		const implementations: readonly [string, Address, RuntimeArtifact][] = [
			['security pool', securityPoolImplementation, securityPoolArtifact],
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
