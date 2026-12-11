import { capitalPoolStateFixture, capitalOwnerStateFixture } from '../../../../tooling/testing/capitalLensFixture.js'
import { addressCloneBindings, boundCloneRuntimeCode, capitalCloneBindings, feeStreamsCloneBindings, repairAuctionCloneBindings, SECURITY_POOL_BINDING_WORDS } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { readFileSync } from 'node:fs'
import { encodeAbiParameters, getAddress, createPublicClient, type Address, type Hex } from '@zoltar/bot-shared/ethereum'
import { custom } from '@zoltar/bot-shared/ethereum/rpc-transport'
import { chainFor } from '../../src/monitoring/operator-chain.ts'
import { securityPoolObservation, securityPoolSettings, targetAddress } from './security-pool-observation.ts'

const contractSourcePaths: Readonly<Record<string, string>> = {
	SecurityPool: 'contracts/statoblast/securityPool/SecurityPool.sol',
	SecurityPoolCapitalLedger: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalLedger.sol',
	SecurityPoolCommitmentIndex: 'contracts/statoblast/securityPool/commitments/SecurityPoolCommitmentIndex.sol',
	SecurityPoolCapitalFeeStreams: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalFeeStreams.sol',
	SecurityPoolSettlement: 'contracts/statoblast/securityPool/settlement/SecurityPoolSettlement.sol',
	SecurityPoolSettlementBook: 'contracts/statoblast/securityPool/settlement/SecurityPoolSettlementBook.sol',
	SecurityPoolReporterLedger: 'contracts/statoblast/securityPool/reporting/SecurityPoolReporterLedger.sol',
	SecurityPoolForkCoordinator: 'contracts/statoblast/securityPool/fork/SecurityPoolForkCoordinator.sol',
	SecurityPoolCapitalLifecycleDelegate: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalLifecycleDelegate.sol',
	SecurityPoolCapitalRepairAuctionDelegate: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalRepairAuctionDelegate.sol',
	SecurityPoolRepairAuction: 'contracts/statoblast/securityPool/repair/SecurityPoolRepairAuction.sol',
	Multicall3: 'contracts/statoblast/Multicall3.sol',
}

export function securityPoolClient(overrides: Record<string, unknown> = {}) {
	const settings = securityPoolSettings()
	const observation = securityPoolObservation()
	const snapshot = observation.snapshot
	const names = [
		'SecurityPool',
		'SecurityPoolCapitalLedger',
		'SecurityPoolCommitmentIndex',
		'SecurityPoolCapitalFeeStreams',
		'SecurityPoolSettlement',
		'SecurityPoolSettlementBook',
		'SecurityPoolReporterLedger',
		'SecurityPoolForkCoordinator',
		'SecurityPoolCapitalLifecycleDelegate',
		'SecurityPoolCapitalRepairAuctionDelegate',
		'SecurityPoolRepairAuction',
	]
	const modules = new Map(names.map((name, index) => [name, index === 0 ? snapshot.securityPool : getAddress(`0x${(256 + index).toString(16).padStart(40, '0')}`)]))
	const module = (name: string) => {
		const address = modules.get(name)
		if (address === undefined) throw new Error('Fixture module missing')
		return address
	}
	snapshot.capitalLedger = module('SecurityPoolCapitalLedger')
	snapshot.commitmentIndex = module('SecurityPoolCommitmentIndex')
	const raw: unknown = JSON.parse(readFileSync(new URL('../../../../solidity/artifacts/Contracts.json', import.meta.url), 'utf8'))
	if (typeof raw !== 'object' || raw === null) throw new Error('Fixture artifacts missing')
	const contracts: unknown = Reflect.get(raw, 'contracts')
	if (typeof contracts !== 'object' || contracts === null) throw new Error('Fixture contracts missing')
	const codes = new Map(
		[...modules].map(([name, address]) => {
			const sourcePath = contractSourcePaths[name]
			if (sourcePath === undefined) throw new Error(`Missing source path for ${name}`)
			const source: unknown = Reflect.get(contracts, sourcePath)
			if (typeof source !== 'object' || source === null) throw new Error(`Fixture artifact missing ${name}`)
			const artifact: unknown = Reflect.get(source, name)
			if (typeof artifact !== 'object' || artifact === null) throw new Error('Fixture artifact invalid')
			const evm: unknown = Reflect.get(artifact, 'evm')
			if (typeof evm !== 'object' || evm === null) throw new Error('Fixture EVM artifact invalid')
			const deployed: unknown = Reflect.get(evm, 'deployedBytecode')
			if (typeof deployed !== 'object' || deployed === null) throw new Error('Fixture runtime invalid')
			return [address, `0x${String(Reflect.get(deployed, 'object'))}`]
		}),
	)
	const setClone = (address: Address, implementation: Address, bindings: Hex) => {
		const runtime = codes.get(address)
		if (runtime === undefined) throw new Error('Fixture clone implementation missing')
		codes.set(implementation, runtime)
		codes.set(address, boundCloneRuntimeCode(implementation, bindings))
	}
	const implementation = (index: number) => getAddress(`0x${(170 + index).toString(16).padStart(40, '0')}`)
	const pool = snapshot.securityPool
	const protocol = settings.deployment.zoltar
	const securityMultiplierBps = 10_500n
	const word = (type: string, value: Address | bigint) => encodeAbiParameters([{ type }], [value]).slice(2)
	setClone(
		snapshot.capitalLedger,
		implementation(0),
		capitalCloneBindings({
			universeId: snapshot.universeId,
			repToken: snapshot.repToken,
			securityPool: pool,
			zoltar: protocol,
			securityMultiplierBps,
			minimumCommitmentAttoEth: snapshot.economics.minimumCommitmentAttoEth,
			lifecycleDelegate: module('SecurityPoolCapitalLifecycleDelegate'),
			repairAuctionDelegate: module('SecurityPoolCapitalRepairAuctionDelegate'),
			settlementAuthority: module('SecurityPoolSettlement'),
			forkAuthority: module('SecurityPoolForkCoordinator'),
		}),
	)
	setClone(snapshot.commitmentIndex, implementation(1), addressCloneBindings(snapshot.capitalLedger))
	// The pool itself is a clone of the security pool implementation that binds its configuration.
	setClone(pool, implementation(20), `0x${'00'.repeat(SECURITY_POOL_BINDING_WORDS * 32)}`)
	setClone(module('SecurityPoolCapitalFeeStreams'), implementation(2), feeStreamsCloneBindings({ capitalLedger: snapshot.capitalLedger, purchaseFeePeriod: snapshot.economics.purchaseFeePeriod, resolutionFeePeriod: snapshot.economics.resolutionFeePeriod }))
	setClone(module('SecurityPoolSettlement'), implementation(3), `0x${word('address', pool)}${word('address', settings.deployment.weth)}`)
	setClone(module('SecurityPoolSettlementBook'), implementation(4), `0x${word('address', module('SecurityPoolSettlement'))}${word('uint256', snapshot.economics.minimumOutcomeRate)}`)
	setClone(module('SecurityPoolReporterLedger'), implementation(5), `0x${word('address', pool)}${word('address', protocol)}`)
	setClone(module('SecurityPoolForkCoordinator'), implementation(7), `0x${word('address', pool)}${word('address', protocol)}${word('uint248', 0n)}`)
	const auctionTerms = { closesAt: 1_000n, inventoryAttoRep: 2_000n, shortfallAttoEth: 30n }
	setClone(
		module('SecurityPoolRepairAuction'),
		implementation(9),
		repairAuctionCloneBindings({
			forkAuthority: module('SecurityPoolForkCoordinator'),
			securityPool: pool,
			universeId: snapshot.universeId,
			...auctionTerms,
			capitalLedger: snapshot.capitalLedger,
			collateralToken: settings.deployment.weth,
			minimumCommitmentAttoEth: snapshot.economics.minimumCommitmentAttoEth,
			securityMultiplierBps,
		}),
	)
	const reads: { address: string; functionName: string; blockNumber?: bigint; args?: readonly unknown[] }[] = []
	const values: Record<string, unknown> = {
		collateralToken: settings.deployment.weth,
		factory: settings.deployment.securityPoolFactory,
		zoltar: settings.deployment.zoltar,
		securityPoolFactory: settings.deployment.securityPoolFactory,
		isSecurityPool: (args: readonly unknown[]) => typeof args[0] === 'string' && getAddress(args[0]) === snapshot.securityPool,
		parent: '0x0000000000000000000000000000000000000000',
		originUniverseId: 0n,
		capitalLedger: snapshot.capitalLedger,
		statoblastSecurityMultiplierBps: securityMultiplierBps,
		settlement: module('SecurityPoolSettlement'),
		ledger: module('SecurityPoolSettlementBook'),
		reporters: module('SecurityPoolReporterLedger'),
		forkController: module('SecurityPoolForkCoordinator'),
		forkAuthority: module('SecurityPoolForkCoordinator'),
		feeStreams: module('SecurityPoolCapitalFeeStreams'),
		lifecycleDelegate: module('SecurityPoolCapitalLifecycleDelegate'),
		repairAuctionDelegate: module('SecurityPoolCapitalRepairAuctionDelegate'),
		repairAuctions: '0x0000000000000000000000000000000000000000',
		...auctionTerms,
		bidderBidCount: 0n,
		unclaimedRepairAuctionBids: 0n,
		repairAuctionCohort: ['0x0000000000000000000000000000000000000000', 0n, 0n, 0n, 0n, 0n, 0n, 0n],
		priceFeed: snapshot.priceFeed,
		sponsorOperationReport: 0n,
		...snapshot.economics,
		minimumOutcomeExchangeRate: 1n,
		repToken: snapshot.repToken,
		commitmentIndex: snapshot.commitmentIndex,
		acceptedPrice: snapshot.acceptedPrice,
		conservativePrice: snapshot.conservativePrice,
		liquidationPrice: snapshot.liquidationPrice,
		ownerConservativePrice: snapshot.ownerConservativePrice,
		acceptedExposureLimitAttoEth: snapshot.oracleExposureLimitAttoEth,
		securityMultiplierBps: snapshot.securityMultiplierBps,
		priceValidUntil: snapshot.priceValidUntil,
		isPriceValid: true,
		demandAttoEth: snapshot.demandAttoEth,
		availableMintCapacity: snapshot.availableMintCapacityAttoEth,
		totalFreeAttoRep: 0n,
		frozen: false,
		importing: false,
		exported: false,
		ownerAccount: snapshot.ownerAccount,
		lens: snapshot.capitalLedger,
		ownerCollateral: [0n, 0n, 0n],
		totals: [snapshot.totalPledgedAttoRep, snapshot.totalCommitmentAttoEth, 0n],
		getForkTime: 0n,
		getForkChoiceDeadline: 0n,
		getForkRecapitalizationDeadline: 0n,
		currentBatch: 0n,
		nextBatch: 1n,
		securityPool: snapshot.securityPool,
		universeId: 0n,
		getRepToken: snapshot.repToken,
		acceptedPriceEpoch: observation.acceptedPriceEpoch,
		lastPositionId: 1n,
		balanceOf: observation.walletRep,
		liquidationStarted: 100n,
		liquidationPenaltyPaid: 0n,
		liquidationElapsed: snapshot.timestamp - 100n,
		accountOf: { owner: targetAddress, batch: 0n, rep: 99n * 10n ** 18n, commitment: snapshot.totalCommitmentAttoEth, maxHealthyPrice: 1n, releasedRep: 0n, ethFees: 0n, remainingCommitment: 0n },
		...overrides,
	}
	const network = createPublicClient({
		chain: chainFor(settings),
		transport: custom({
			request: async () => {
				throw new Error('Unexpected network request')
			},
		}),
	})
	const client = new Proxy(network, {
		get(target, property) {
			if (property === 'multicall')
				return async (parameters: { contracts: readonly { address: string; functionName: string }[]; blockNumber: bigint; allowFailure: boolean }) => {
					if (parameters.allowFailure || parameters.blockNumber !== snapshot.blockNumber) throw new Error('Expected pinned required multicall')
					return parameters.contracts.map(call => {
						reads.push({ ...call, blockNumber: parameters.blockNumber })
						if (call.functionName === 'checkpoint') return undefined
						return values[`projected:${call.functionName}`] ?? values[call.functionName]
					})
				}
			if (property === 'simulateContract')
				return async (parameters: { gasPrice?: bigint }) => {
					if (values['recoveryAllowed'] !== true) throw new Error('Base fee too high')
					if (parameters.gasPrice !== values['baseFeePerGas']) throw new Error('Recovery simulation lost the pinned BASEFEE')
					return { result: undefined }
				}
			if (property === 'getLogs') return async () => values['reportLogs'] ?? []
			if (property === 'getChainId') return async () => 1
			if (property === 'getBlock') return async () => ({ number: snapshot.blockNumber, hash: snapshot.blockHash, timestamp: snapshot.timestamp, baseFeePerGas: values['baseFeePerGas'] ?? 0n })
			if (property === 'getCode') return async (parameters: { address: string }) => codes.get(getAddress(parameters.address))
			if (property === 'getBalance') return async () => observation.walletAttoEth
			if (property === 'readContract')
				return async (parameters: { address: string; functionName: string; blockNumber?: bigint; args?: readonly unknown[] }) => {
					reads.push(parameters)
					if (parameters.functionName === 'capitalLedger' && [snapshot.commitmentIndex, module('SecurityPoolCapitalFeeStreams')].includes(getAddress(parameters.address))) return snapshot.capitalLedger
					if (parameters.functionName === 'securityPool') {
						if (getAddress(parameters.address) === module('SecurityPoolSettlementBook')) return module('SecurityPoolSettlement')
					}
					if (parameters.functionName === 'implementation') return getAddress(parameters.address)
					if (parameters.functionName === 'poolState') return values['poolState'] ?? capitalPoolStateFixture(values)
					if (parameters.functionName === 'ownerState') return values['ownerState'] ?? capitalOwnerStateFixture(values)
					if (!(parameters.functionName in values)) throw new Error(`Unexpected read ${parameters.functionName}`)
					const value = values[parameters.functionName]
					return typeof value === 'function' ? value(parameters.args ?? [], parameters.blockNumber) : value
				}
			return Reflect.get(target, property, target)
		},
	})
	return { client, settings, observation, values, reads, codes, module }
}
