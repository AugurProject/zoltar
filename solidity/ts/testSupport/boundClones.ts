import { concatHex, encodeAbiParameters, encodeDeployData, parseAbiParameters, toHex, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { boundCloneRuntimeCode } from '@zoltar/statoblast-shared/statoblast/securityPoolBoundClone'
import {
	statoblast_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams as feeStreamsArtifact,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate as lifecycleArtifact,
	statoblast_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate as capitalRepairAuctionArtifact,
	statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as commitmentIndexArtifact,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	statoblast_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	statoblast_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
	statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook as bookArtifact,
} from '../types/contractArtifact'
import { deployContract } from './deployContract'
import type { WriteClient } from './simulator/utils/clients'

/** Bindings of a shared price feed clone, as the security pool factory appends them. */
export function priceFeedCloneBindings(feed: { securityPoolFactory: Address; securityPool: Address; universeId: bigint; repToken: Address }): Hex {
	return encodeAbiParameters(parseAbiParameters('address, address, uint248, address'), [feed.securityPoolFactory, feed.securityPool, feed.universeId, feed.repToken])
}

/** Init code of an EIP-1167 clone of `implementation` with `bindings` appended, as `SecurityPoolBoundClones.initCode` builds it. */
export function boundCloneInitCode(implementation: Address, bindings: Hex): Hex {
	const runtime = boundCloneRuntimeCode(implementation, bindings)
	return concatHex(['0x3d61', toHex((runtime.length - 2) / 2, { size: 2 }), '0x80600b3d3981f3', runtime])
}

function deployBoundClone(client: WriteClient, implementation: Address, bindings: Hex) {
	return deployContract(client, boundCloneInitCode(implementation, bindings))
}

/** A settlement book clone bound to `authority`, over a fresh implementation with `feeEndGranularity`. */
export async function deploySettlementBook(client: WriteClient, authority: Address, minimumOutcomeRate: bigint, feeEndGranularity: number) {
	const implementation = await deployContract(client, encodeDeployData({ abi: bookArtifact.abi, bytecode: `0x${bookArtifact.evm.bytecode.object}`, args: [feeEndGranularity] }))
	return deployBoundClone(client, implementation, encodeAbiParameters(parseAbiParameters('address, uint256'), [authority, minimumOutcomeRate]))
}

/** A settlement custody clone bound to `securityPool` and its collateral `token`. */
export async function deploySettlement(client: WriteClient, securityPool: Address, token: Address) {
	const implementation = await deployContract(client, `0x${settlementArtifact.evm.bytecode.object}`)
	return deployBoundClone(client, implementation, encodeAbiParameters(parseAbiParameters('address, address'), [securityPool, token]))
}

/** A reporter ledger clone bound to `securityPool`; the security pool must still call `initialize(originUniverseId)`. */
export async function deployReporterLedger(client: WriteClient, securityPool: Address, zoltar: Address) {
	const implementation = await deployContract(client, `0x${reporterArtifact.evm.bytecode.object}`)
	return deployBoundClone(client, implementation, encodeAbiParameters(parseAbiParameters('address, address'), [securityPool, zoltar]))
}

/** A fork coordinator clone bound to `securityPool`, `zoltar` and the pool's origin universe. */
export async function deployForkCoordinator(client: WriteClient, securityPool: Address, zoltar: Address, originUniverseId: bigint) {
	const implementation = await deployContract(client, `0x${forkArtifact.evm.bytecode.object}`)
	return deployBoundClone(client, implementation, encodeAbiParameters(parseAbiParameters('address, address, uint256'), [securityPool, zoltar, originUniverseId]))
}

/** A services clone bound to `securityPool`, which also quotes purchases and mint capacity. */
export async function deployServices(client: WriteClient, securityPool: Address) {
	const implementation = await deployContract(client, `0x${servicesArtifact.evm.bytecode.object}`)
	return deployBoundClone(client, implementation, encodeAbiParameters(parseAbiParameters('address'), [securityPool]))
}

/** Fresh shared implementations of the capital ledger and the modules each ledger clone binds or creates. */
export async function deployCapitalImplementations(client: WriteClient) {
	return {
		capital: await deployContract(client, `0x${capitalArtifact.evm.bytecode.object}`),
		lifecycle: await deployContract(client, `0x${lifecycleArtifact.evm.bytecode.object}`),
		repairAuction: await deployContract(client, `0x${capitalRepairAuctionArtifact.evm.bytecode.object}`),
		commitments: await deployContract(client, `0x${commitmentIndexArtifact.evm.bytecode.object}`),
		fees: await deployContract(client, `0x${feeStreamsArtifact.evm.bytecode.object}`),
	}
}
