import { securityPoolRuntimeIdentities } from '@zoltar/bot-shared/contracts/abi'
import { encodeAbiParameters, getAddress, parseAbiItem, type Address, type Hex } from '@zoltar/bot-shared/ethereum'
import { verifyRuntimeIdentity } from '@zoltar/bot-shared/monitoring/runtime-identity'
import { addressCloneBindings, boundCloneImplementation, capitalCloneBindings, feeStreamsCloneBindings, type SecurityPoolCapitalSnapshot } from '@zoltar/statoblast-shared/statoblast/securityPool'
import type { ReadClient } from './read-client.ts'

const links = [
	parseAbiItem('function forkAuthority() view returns (address)'),
	parseAbiItem('function zoltar() view returns (address)'),
	parseAbiItem('function securityPool() view returns (address)'),
	parseAbiItem('function capitalLedger() view returns (address)'),
	parseAbiItem('function implementation() view returns (address)'),
	parseAbiItem('function ledger() view returns (address)'),
	parseAbiItem('function settlement() view returns (address)'),
	parseAbiItem('function reporters() view returns (address)'),
	parseAbiItem('function forkController() view returns (address)'),
	parseAbiItem('function feeStreams() view returns (address)'),
	parseAbiItem('function services() view returns (address)'),
	parseAbiItem('function lifecycleDelegate() view returns (address)'),
	parseAbiItem('function repairAuctionDelegate() view returns (address)'),
	parseAbiItem('function collateralToken() view returns (address)'),
] as const
const poolConfiguration = [
	parseAbiItem('function originUniverseId() view returns (uint248)'),
	parseAbiItem('function statoblastSecurityMultiplierBps() view returns (uint256)'),
	parseAbiItem('function minimumCommitmentAttoEth() view returns (uint256)'),
	parseAbiItem('function minimumOutcomeRate() view returns (uint256)'),
	parseAbiItem('function purchaseFeePeriod() view returns (uint48)'),
	parseAbiItem('function resolutionFeePeriod() view returns (uint48)'),
] as const

type RuntimeName = keyof typeof securityPoolRuntimeIdentities

/** Every security pool module is a clone of a shared implementation with the pool's bindings appended. Authenticate each implementation and the exact bindings before trusting returned links. */
export async function verifySecurityPoolCustody(client: ReadClient, snapshot: SecurityPoolCapitalSnapshot, protocol: Address) {
	const blockNumber = snapshot.blockNumber
	const readAddress = async (address: Address, functionName: string) => {
		const value = await client.readContract({ address, abi: links, functionName, blockNumber })
		if (typeof value !== 'string') throw new Error(`Invalid security pool ${functionName} address`)
		return getAddress(value)
	}
	const readUint = async (functionName: string) => {
		const value = await client.readContract({ address: snapshot.securityPool, abi: poolConfiguration, functionName, blockNumber })
		if (typeof value !== 'bigint') throw new Error(`Invalid security pool ${functionName}`)
		return value
	}
	const readPeriod = async (functionName: string) => {
		const value = await client.readContract({ address: snapshot.securityPool, abi: poolConfiguration, functionName, blockNumber })
		if (typeof value !== 'number' && typeof value !== 'bigint') throw new Error(`Invalid security pool ${functionName}`)
		return value
	}
	const verifyCode = async (address: Address, name: RuntimeName) => verifyRuntimeIdentity(await client.getCode({ address, blockNumber }), securityPoolRuntimeIdentities[name], name)
	const verifyClone = async (address: Address, name: RuntimeName, bindings: Hex) => {
		await verifyCode(boundCloneImplementation(await client.getCode({ address, blockNumber }), bindings, name), name)
	}
	const verifyDelegate = async (address: Address, name: RuntimeName) => {
		await verifyCode(address, name)
		if ((await readAddress(address, 'implementation')) !== address) throw new Error(`${name} belongs to another authority`)
	}
	// The pool is a clone of the security pool implementation that binds its 13-word configuration; the factory authenticates that configuration.
	const poolCode = await client.getCode({ address: snapshot.securityPool, blockNumber })
	if (poolCode === undefined || poolCode.length !== 92 + 13 * 64) throw new Error('Unrecognized SecurityPool runtime code')
	await verifyClone(snapshot.securityPool, 'SecurityPool', `0x${poolCode.slice(92)}`)
	const [settlement, reporters, fork, services, collateralToken, originUniverseId, securityMultiplierBps, minimumCommitmentAttoEth, minimumOutcomeRate] = await Promise.all([
		readAddress(snapshot.securityPool, 'settlement'),
		readAddress(snapshot.securityPool, 'reporters'),
		readAddress(snapshot.securityPool, 'forkController'),
		readAddress(snapshot.securityPool, 'services'),
		readAddress(snapshot.securityPool, 'collateralToken'),
		readUint('originUniverseId'),
		readUint('statoblastSecurityMultiplierBps'),
		readUint('minimumCommitmentAttoEth'),
		readUint('minimumOutcomeRate'),
	])
	const [purchaseFeePeriod, resolutionFeePeriod] = await Promise.all([readPeriod('purchaseFeePeriod'), readPeriod('resolutionFeePeriod')])
	const [fees, lifecycleDelegate, repairAuctionDelegate, book, capitalServices, forkAuthority] = await Promise.all([
		readAddress(snapshot.capitalLedger, 'feeStreams'),
		readAddress(snapshot.capitalLedger, 'lifecycleDelegate'),
		readAddress(snapshot.capitalLedger, 'repairAuctionDelegate'),
		readAddress(settlement, 'ledger'),
		readAddress(snapshot.capitalLedger, 'services'),
		readAddress(snapshot.capitalLedger, 'forkAuthority'),
	])
	if (capitalServices !== services) throw new Error('Capital ledger uses another services authority')
	if (forkAuthority !== fork) throw new Error('Capital ledger uses another fork authority')
	const pool = snapshot.securityPool
	const capitalBindings = capitalCloneBindings({ universeId: snapshot.universeId, repToken: snapshot.repToken, securityPool: pool, zoltar: protocol, securityMultiplierBps, minimumCommitmentAttoEth, lifecycleDelegate, repairAuctionDelegate, services, forkAuthority: fork })
	const ledgerBindings = addressCloneBindings(snapshot.capitalLedger)
	await Promise.all([
		verifyClone(snapshot.capitalLedger, 'SecurityPoolCapitalLedger', capitalBindings),
		verifyClone(snapshot.commitmentIndex, 'SecurityPoolCommitmentIndex', ledgerBindings),
		verifyClone(fees, 'SecurityPoolCapitalFeeStreams', feeStreamsCloneBindings({ capitalLedger: snapshot.capitalLedger, purchaseFeePeriod, resolutionFeePeriod })),
		verifyClone(settlement, 'SecurityPoolSettlement', encodeAbiParameters([{ type: 'address' }, { type: 'address' }], [pool, collateralToken])),
		verifyClone(book, 'SecurityPoolSettlementBook', encodeAbiParameters([{ type: 'address' }, { type: 'uint256' }], [settlement, minimumOutcomeRate])),
		verifyClone(reporters, 'SecurityPoolReporterLedger', encodeAbiParameters([{ type: 'address' }, { type: 'address' }], [pool, protocol])),
		verifyClone(fork, 'SecurityPoolForkCoordinator', encodeAbiParameters([{ type: 'address' }, { type: 'address' }, { type: 'uint248' }], [pool, protocol, originUniverseId])),
		verifyClone(services, 'SecurityPoolServices', addressCloneBindings(pool)),
		verifyDelegate(lifecycleDelegate, 'SecurityPoolCapitalLifecycleDelegate'),
		verifyDelegate(repairAuctionDelegate, 'SecurityPoolCapitalRepairAuctionDelegate'),
	])
}
