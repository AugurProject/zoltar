import * as deploymentCopy from '../copy/deployment.js'
import type { Hex } from '@zoltar/core-shared/evm/ethereum'
import { getCreateAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { constructorArgumentsFromInitCode } from '@zoltar/core-shared/deployment/deploymentAddresses'
import type { DeploymentStepId } from '@zoltar/ui-core-shared/types/contracts.js'
import { createStatoblastInitCodes } from '@zoltar/statoblast-shared/deployment/initCodes'
import { mapSecurityPoolModules, SECURITY_POOL_MODULE_IDS, type SecurityPoolModuleId } from '@zoltar/statoblast-shared/deployment/deploymentAddresses'
import { statoblast_Multicall3_Multicall3 } from '@zoltar/ui-core-shared/contractArtifact.js'
import {
	statoblast_questions_QuestionForker_QuestionForker,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger,
	statoblast_securityPool_capital_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate,
	statoblast_securityPool_capital_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate,
	statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex,
	statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams,
	statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator,
	statoblast_securityPool_SecurityPoolServices_SecurityPoolServices,
	statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction,
	statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed,
	statoblast_factories_EscalationGameFactory_EscalationGameFactory,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory,
	statoblast_factories_ShareTokenFactory_ShareTokenFactory,
	statoblast_openOracle_OpenOracle_OpenOracle,
} from '../contractArtifact.js'
import { getRuntimeNetworkProfile, type NetworkProfile } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { getZoltarContractAddresses, PROXY_DEPLOYER_ADDRESS, ZERO_SALT } from '@zoltar/ui-zoltar-shared/protocol/zoltarDeploymentHelpers.js'

export { getZoltarAddress, PROXY_DEPLOYER_ADDRESS, ZERO_SALT } from '@zoltar/ui-zoltar-shared/protocol/zoltarDeploymentHelpers.js'

type ModuleArtifact = { evm: { bytecode: { object: string }; deployedBytecode: { object: string; immutableReferences: Readonly<Record<string, readonly { start: number; length: number }[]>> } } }

/** Compiled artifact and deployment label of each shared security pool module implementation. */
const SECURITY_POOL_MODULES: Readonly<Record<SecurityPoolModuleId, { artifact: ModuleArtifact; label: string }>> = {
	securityPoolCapitalLedgerImplementation: { artifact: statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger, label: deploymentCopy.poolCapitalLedgerImplementation },
	securityPoolCapitalLifecycleDelegate: { artifact: statoblast_securityPool_capital_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate, label: deploymentCopy.poolCapitalLifecycleDelegate },
	securityPoolCapitalRepairAuctionDelegate: { artifact: statoblast_securityPool_capital_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate, label: deploymentCopy.poolCapitalRepairAuctionDelegate },
	securityPoolCommitmentIndexImplementation: { artifact: statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex, label: deploymentCopy.poolCommitmentIndexImplementation },
	securityPoolCapitalFeeStreamsImplementation: { artifact: statoblast_securityPool_capital_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams, label: deploymentCopy.poolFeeStreamsImplementation },
	securityPoolSettlementBookImplementation: { artifact: statoblast_securityPool_settlement_SecurityPoolSettlementBook_SecurityPoolSettlementBook, label: deploymentCopy.poolSettlementBookImplementation },
	securityPoolSettlementImplementation: { artifact: statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement, label: deploymentCopy.poolSettlementImplementation },
	securityPoolReporterLedgerImplementation: { artifact: statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger, label: deploymentCopy.poolReporterLedgerImplementation },
	securityPoolForkCoordinatorImplementation: { artifact: statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator, label: deploymentCopy.poolForkCoordinatorImplementation },
	securityPoolServicesImplementation: { artifact: statoblast_securityPool_SecurityPoolServices_SecurityPoolServices, label: deploymentCopy.poolServicesImplementation },
	securityPoolRepairAuctionImplementation: { artifact: statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction, label: deploymentCopy.repairAuctionImplementation },
}

const statoblastInitCodes = createStatoblastInitCodes(
	{
		escalationGameFactory: statoblast_factories_EscalationGameFactory_EscalationGameFactory,
		multicall3: statoblast_Multicall3_Multicall3,
		openOracle: statoblast_openOracle_OpenOracle_OpenOracle,
		sharedPoolPriceFeed: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed,
		securityPoolFactory: statoblast_factories_SecurityPoolFactory_SecurityPoolFactory,
		questionForker: statoblast_questions_QuestionForker_QuestionForker,
		securityPoolModules: mapSecurityPoolModules(id => SECURITY_POOL_MODULES[id].artifact),
		shareTokenFactory: statoblast_factories_ShareTokenFactory_ShareTokenFactory,
	},
	{ proxyDeployerAddress: PROXY_DEPLOYER_ADDRESS, zeroSalt: ZERO_SALT },
)

const { escalationGameFactoryByteCode, getSharedPoolPriceFeedImplementationByteCode, getSecurityPoolFactoryByteCode, getQuestionForkerByteCode, getSecurityPoolModuleByteCode, getShareTokenFactoryByteCode } = statoblastInitCodes

export { escalationGameFactoryByteCode, getSharedPoolPriceFeedImplementationByteCode, getSecurityPoolFactoryByteCode, getQuestionForkerByteCode, getShareTokenFactoryByteCode }

/** The security pool implementation, the second contract the canonical factory's constructor creates. */
export function getSecurityPoolImplementationAddress(profile: NetworkProfile = getRuntimeNetworkProfile()): Address {
	return getCreateAddress({ from: getInfraContractAddresses(profile).securityPoolFactory, nonce: 2n })
}

type InfrastructureAddresses = ReturnType<ReturnType<typeof statoblastInitCodes.createInfraContractAddresses>>
const infrastructureAddresses = new Map<string, InfrastructureAddresses>()

export function getInfraContractAddresses(profile: NetworkProfile = getRuntimeNetworkProfile()) {
	// These are the only profile inputs embedded in the fixed artifacts' init code.
	const key = `${profile.genesisRepTokenAddress.toLowerCase()}:${profile.wethAddress.toLowerCase()}`
	const cached = infrastructureAddresses.get(key)
	if (cached !== undefined) return { ...cached }
	const zoltarAddresses = getZoltarContractAddresses(profile)
	const addresses = statoblastInitCodes.createInfraContractAddresses(profile.wethAddress, {
		getZoltarAddress: () => zoltarAddresses.zoltar,
		getZoltarQuestionDataAddress: () => zoltarAddresses.zoltarQuestionData,
	})()
	infrastructureAddresses.set(key, addresses)
	return { ...addresses }
}

// Constructor arguments for the statoblast infrastructure steps, keyed by step
// id, as appended to each step's init code. Deployment manifests record these
// so explorer source verification never re-derives deployment parameters.
export function getInfraStepConstructorArguments(profile: NetworkProfile = getRuntimeNetworkProfile()): Partial<Record<DeploymentStepId, string>> {
	const addresses = getInfraContractAddresses(profile)
	return {
		openOracle: '',
		shareTokenFactory: constructorArgumentsFromInitCode(getShareTokenFactoryByteCode(addresses.zoltar), statoblast_factories_ShareTokenFactory_ShareTokenFactory.evm.bytecode.object),
		sharedPoolPriceFeedImplementation: constructorArgumentsFromInitCode(getSharedPoolPriceFeedImplementationByteCode(profile.wethAddress, addresses.openOracle), statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.evm.bytecode.object),
		...mapSecurityPoolModules(id => constructorArgumentsFromInitCode(getSecurityPoolModuleByteCode(id), SECURITY_POOL_MODULES[id].artifact.evm.bytecode.object)),
		questionForker: constructorArgumentsFromInitCode(getQuestionForkerByteCode(addresses.zoltar), statoblast_questions_QuestionForker_QuestionForker.evm.bytecode.object),
		escalationGameFactory: '',
		securityPoolFactory: constructorArgumentsFromInitCode(getSecurityPoolFactoryByteCode(addresses), statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.evm.bytecode.object),
	}
}

type BootstrapDescendantAddresses = {
	[id: string]: Address
	escalationGameImplementation: Address
	questionLedgerImplementation: Address
	securityPoolImplementation: Address
	securityPoolSettlementWriter: Address
	sharedPoolReportCallback: Address
}

export function getBootstrapDescendantAddresses(profile: NetworkProfile = getRuntimeNetworkProfile()): BootstrapDescendantAddresses {
	const infrastructure = getInfraContractAddresses(profile)
	return {
		// Each factory constructor creates the implementations its clones forward to.
		escalationGameImplementation: getCreateAddress({ from: infrastructure.escalationGameFactory, nonce: 1n }),
		questionLedgerImplementation: getCreateAddress({ from: infrastructure.securityPoolFactory, nonce: 1n }),
		securityPoolImplementation: getCreateAddress({ from: infrastructure.securityPoolFactory, nonce: 2n }),
		securityPoolSettlementWriter: getCreateAddress({ from: infrastructure.securityPoolSettlementBookImplementation, nonce: 1n }),
		// The shared price feed implementation constructor creates only the report settlement relay.
		sharedPoolReportCallback: getCreateAddress({ from: infrastructure.sharedPoolPriceFeedImplementation, nonce: 1n }),
	}
}

export function getOpenOracleAddress() {
	return getInfraContractAddresses().openOracle
}

type SecurityPoolModuleDeployment = { id: SecurityPoolModuleId; label: string; bytecode: () => Hex; artifact: ModuleArtifact }
export const securityPoolModuleDeployments: readonly SecurityPoolModuleDeployment[] = SECURITY_POOL_MODULE_IDS.map(id => ({ id, ...SECURITY_POOL_MODULES[id], bytecode: () => getSecurityPoolModuleByteCode(id) }))
