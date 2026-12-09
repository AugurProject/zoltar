import * as deploymentCopy from '../copy/deployment.js'
import type { Hex } from '@zoltar/core-shared/evm/ethereum'
import { getCreateAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { constructorArgumentsFromInitCode } from '@zoltar/core-shared/deployment/deploymentAddresses'
import type { DeploymentStepId } from '@zoltar/ui-core-shared/types/contracts.js'
import { createStatoblastInitCodes } from '@zoltar/statoblast-shared/deployment/initCodes'
import { mapSecurityPoolModules, SECURITY_POOL_MODULE_IDS, type SecurityPoolModuleId } from '@zoltar/statoblast-shared/deployment/deploymentAddresses'
import { statoblast_Multicall3_Multicall3 } from '@zoltar/ui-core-shared/contractArtifact.js'
import {
	statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate,
	statoblast_QuestionForker_QuestionForker,
	statoblast_SecurityPool_SecurityPool,
	statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger,
	statoblast_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate,
	statoblast_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate,
	statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex,
	statoblast_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams,
	statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook,
	statoblast_SecurityPoolSettlement_SecurityPoolSettlement,
	statoblast_SecurityPoolReporterLedger_SecurityPoolReporterLedger,
	statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator,
	statoblast_SecurityPoolServices_SecurityPoolServices,
	statoblast_SecurityPoolRepairAuction_SecurityPoolRepairAuction,
	statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed,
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
	securityPoolCapitalLedgerImplementation: { artifact: statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger, label: deploymentCopy.poolCapitalLedgerImplementation },
	securityPoolCapitalLifecycleDelegate: { artifact: statoblast_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate, label: deploymentCopy.poolCapitalLifecycleDelegate },
	securityPoolCapitalRepairAuctionDelegate: { artifact: statoblast_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate, label: deploymentCopy.poolCapitalRepairAuctionDelegate },
	securityPoolCommitmentIndexImplementation: { artifact: statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex, label: deploymentCopy.poolCommitmentIndexImplementation },
	securityPoolCapitalFeeStreamsImplementation: { artifact: statoblast_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams, label: deploymentCopy.poolFeeStreamsImplementation },
	securityPoolSettlementBookImplementation: { artifact: statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook, label: deploymentCopy.poolSettlementBookImplementation },
	securityPoolSettlementImplementation: { artifact: statoblast_SecurityPoolSettlement_SecurityPoolSettlement, label: deploymentCopy.poolSettlementImplementation },
	securityPoolReporterLedgerImplementation: { artifact: statoblast_SecurityPoolReporterLedger_SecurityPoolReporterLedger, label: deploymentCopy.poolReporterLedgerImplementation },
	securityPoolForkCoordinatorImplementation: { artifact: statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator, label: deploymentCopy.poolForkCoordinatorImplementation },
	securityPoolServicesImplementation: { artifact: statoblast_SecurityPoolServices_SecurityPoolServices, label: deploymentCopy.poolServicesImplementation },
	securityPoolRepairAuctionImplementation: { artifact: statoblast_SecurityPoolRepairAuction_SecurityPoolRepairAuction, label: deploymentCopy.repairAuctionImplementation },
}

const statoblastInitCodes = createStatoblastInitCodes(
	{
		escalationGameDepositDelegate: statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate,
		escalationGameFactory: statoblast_factories_EscalationGameFactory_EscalationGameFactory,
		multicall3: statoblast_Multicall3_Multicall3,
		openOracle: statoblast_openOracle_OpenOracle_OpenOracle,
		sharedPoolPriceFeed: statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed,
		securityPoolFactory: statoblast_factories_SecurityPoolFactory_SecurityPoolFactory,
		securityPool: statoblast_SecurityPool_SecurityPool,
		questionForker: statoblast_QuestionForker_QuestionForker,
		securityPoolModules: mapSecurityPoolModules(id => SECURITY_POOL_MODULES[id].artifact),
		shareTokenFactory: statoblast_factories_ShareTokenFactory_ShareTokenFactory,
	},
	{ proxyDeployerAddress: PROXY_DEPLOYER_ADDRESS, zeroSalt: ZERO_SALT },
)

const { getEscalationGameFactoryByteCode, getSharedPoolPriceFeedImplementationByteCode, getSecurityPoolFactoryByteCode, getQuestionForkerByteCode, getSecurityPoolModuleByteCode, getShareTokenFactoryByteCode } = statoblastInitCodes

export { getEscalationGameFactoryByteCode, getSharedPoolPriceFeedImplementationByteCode, getSecurityPoolFactoryByteCode, getQuestionForkerByteCode, getShareTokenFactoryByteCode }

/** The linked creation code the canonical factory pins by hash and deploys for every security pool. */
export const getSecurityPoolCreationCode = statoblastInitCodes.getSecurityPoolCreationCode

export const getSecurityPoolRuntimeCode = (): Hex => `0x${statoblast_SecurityPool_SecurityPool.evm.deployedBytecode.object}`

export function getInfraContractAddresses(profile: NetworkProfile = getRuntimeNetworkProfile()) {
	const zoltarAddresses = getZoltarContractAddresses(profile)
	return statoblastInitCodes.createInfraContractAddresses(profile.wethAddress, {
		getZoltarAddress: () => zoltarAddresses.zoltar,
		getZoltarQuestionDataAddress: () => zoltarAddresses.zoltarQuestionData,
	})()
}

// Constructor arguments for the statoblast infrastructure steps, keyed by step
// id, as appended to each step's init code. Deployment manifests record these
// so explorer source verification never re-derives deployment parameters.
export function getInfraStepConstructorArguments(profile: NetworkProfile = getRuntimeNetworkProfile()): Partial<Record<DeploymentStepId, string>> {
	const addresses = getInfraContractAddresses(profile)
	return {
		openOracle: '',
		shareTokenFactory: constructorArgumentsFromInitCode(getShareTokenFactoryByteCode(addresses.zoltar), statoblast_factories_ShareTokenFactory_ShareTokenFactory.evm.bytecode.object),
		sharedPoolPriceFeedImplementation: constructorArgumentsFromInitCode(getSharedPoolPriceFeedImplementationByteCode(profile.wethAddress, addresses.openOracle), statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed.evm.bytecode.object),
		...mapSecurityPoolModules(id => constructorArgumentsFromInitCode(getSecurityPoolModuleByteCode(id), SECURITY_POOL_MODULES[id].artifact.evm.bytecode.object)),
		questionForker: constructorArgumentsFromInitCode(getQuestionForkerByteCode(addresses.zoltar), statoblast_QuestionForker_QuestionForker.evm.bytecode.object),
		escalationGameDepositDelegate: '',
		escalationGameFactory: constructorArgumentsFromInitCode(getEscalationGameFactoryByteCode(addresses.escalationGameDepositDelegate), statoblast_factories_EscalationGameFactory_EscalationGameFactory.evm.bytecode.object),
		securityPoolFactory: constructorArgumentsFromInitCode(getSecurityPoolFactoryByteCode(addresses), statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.evm.bytecode.object),
	}
}

type BootstrapDescendantAddresses = {
	[id: string]: Address
	securityPoolSettlementWriter: Address
	questionLedgerImplementation: Address
	sharedPoolReportCallback: Address
}

export function getBootstrapDescendantAddresses(profile: NetworkProfile = getRuntimeNetworkProfile()): BootstrapDescendantAddresses {
	const infrastructure = getInfraContractAddresses(profile)
	return {
		escalationGameCreationCodePartOne: getCreateAddress({ from: infrastructure.escalationGameFactory, nonce: 1n }),
		escalationGameCreationCodePartTwo: getCreateAddress({ from: infrastructure.escalationGameFactory, nonce: 2n }),
		// The security pool factory constructor creates only the question ledger implementation.
		questionLedgerImplementation: getCreateAddress({ from: infrastructure.securityPoolFactory, nonce: 1n }),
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
