import type { Address, Hex } from '@zoltar/core-shared/evm/ethereum'
import { getProxyDeployerCreate2Address } from '@zoltar/core-shared/deployment/deploymentAddresses'

/** Shared security pool module implementations, in the security pool constructor's `Modules` order. */
export const SECURITY_POOL_MODULE_IDS = [
	'securityPoolCapitalLedgerImplementation',
	'securityPoolCapitalLifecycleDelegate',
	'securityPoolCapitalRepairAuctionDelegate',
	'securityPoolCommitmentIndexImplementation',
	'securityPoolCapitalFeeStreamsImplementation',
	'securityPoolSettlementBookImplementation',
	'securityPoolSettlementImplementation',
	'securityPoolReporterLedgerImplementation',
	'securityPoolForkCoordinatorImplementation',
	'securityPoolServicesImplementation',
	'securityPoolRepairAuctionImplementation',
] as const
export type SecurityPoolModuleId = (typeof SECURITY_POOL_MODULE_IDS)[number]
type SecurityPoolModuleAddresses = Record<SecurityPoolModuleId, Address>

/** The values of `record` in the security pool constructor's `Modules` order. */
export function securityPoolModuleList<T>(record: Readonly<Record<SecurityPoolModuleId, T>>) {
	return [
		record.securityPoolCapitalLedgerImplementation,
		record.securityPoolCapitalLifecycleDelegate,
		record.securityPoolCapitalRepairAuctionDelegate,
		record.securityPoolCommitmentIndexImplementation,
		record.securityPoolCapitalFeeStreamsImplementation,
		record.securityPoolSettlementBookImplementation,
		record.securityPoolSettlementImplementation,
		record.securityPoolReporterLedgerImplementation,
		record.securityPoolForkCoordinatorImplementation,
		record.securityPoolServicesImplementation,
		record.securityPoolRepairAuctionImplementation,
	] as const
}

/** Builds a record with one value per security pool module. */
export function mapSecurityPoolModules<T>(value: (id: SecurityPoolModuleId) => T): Record<SecurityPoolModuleId, T> {
	return {
		securityPoolCapitalLedgerImplementation: value('securityPoolCapitalLedgerImplementation'),
		securityPoolCapitalLifecycleDelegate: value('securityPoolCapitalLifecycleDelegate'),
		securityPoolCapitalRepairAuctionDelegate: value('securityPoolCapitalRepairAuctionDelegate'),
		securityPoolCommitmentIndexImplementation: value('securityPoolCommitmentIndexImplementation'),
		securityPoolCapitalFeeStreamsImplementation: value('securityPoolCapitalFeeStreamsImplementation'),
		securityPoolSettlementBookImplementation: value('securityPoolSettlementBookImplementation'),
		securityPoolSettlementImplementation: value('securityPoolSettlementImplementation'),
		securityPoolReporterLedgerImplementation: value('securityPoolReporterLedgerImplementation'),
		securityPoolForkCoordinatorImplementation: value('securityPoolForkCoordinatorImplementation'),
		securityPoolServicesImplementation: value('securityPoolServicesImplementation'),
		securityPoolRepairAuctionImplementation: value('securityPoolRepairAuctionImplementation'),
	}
}

type SecurityPoolFactoryAddressInputs = SecurityPoolModuleAddresses & {
	escalationGameFactory: Address
	openOracle: Address
	sharedPoolPriceFeedImplementation: Address
	questionForker: Address
	shareTokenFactory: Address
	zoltar: Address
	zoltarQuestionData: Address
}

type InfraContractAddressConfig = {
	escalationGameDepositDelegateBytecode: Hex
	getEscalationGameFactoryByteCode: (depositDelegate: Address) => Hex
	getSecurityPoolFactoryByteCode: (inputs: SecurityPoolFactoryAddressInputs) => Hex
	getQuestionForkerByteCode: (zoltarAddress: Address) => Hex
	getShareTokenFactoryByteCode: (zoltarAddress: Address) => Hex
	multicall3Bytecode: Hex
	openOracleBytecode: Hex
	getSharedPoolPriceFeedImplementationByteCode: (openOracle: Address) => Hex
	proxyDeployerAddress: Address
	securityPoolModuleBytecodes: Readonly<Record<SecurityPoolModuleId, Hex>>
	zeroSalt: Hex
	getZoltarAddress: () => Address
	getZoltarQuestionDataAddress: () => Address
}

type InfraContractAddresses = SecurityPoolModuleAddresses & {
	escalationGameFactory: Address
	escalationGameDepositDelegate: Address
	multicall3: Address
	openOracle: Address
	sharedPoolPriceFeedImplementation: Address
	securityPoolFactory: Address
	questionForker: Address
	shareTokenFactory: Address
	zoltar: Address
	zoltarQuestionData: Address
}

export function createInfraContractAddressHelper(config: InfraContractAddressConfig) {
	const getInfraContractAddresses = (): InfraContractAddresses => {
		const modules = mapSecurityPoolModules(id => getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.securityPoolModuleBytecodes[id]))
		const addresses = {
			...modules,
			multicall3: getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.multicall3Bytecode),
			openOracle: getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.openOracleBytecode),
			zoltarQuestionData: config.getZoltarQuestionDataAddress(),
			zoltar: config.getZoltarAddress(),
			shareTokenFactory: getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.getShareTokenFactoryByteCode(config.getZoltarAddress())),
			questionForker: getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.getQuestionForkerByteCode(config.getZoltarAddress())),
			escalationGameDepositDelegate: getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.escalationGameDepositDelegateBytecode),
		}
		const sharedPoolPriceFeedImplementation = getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.getSharedPoolPriceFeedImplementationByteCode(addresses.openOracle))
		const escalationGameFactory = getProxyDeployerCreate2Address(config.proxyDeployerAddress, config.zeroSalt, config.getEscalationGameFactoryByteCode(addresses.escalationGameDepositDelegate))
		return {
			...addresses,
			escalationGameFactory,
			sharedPoolPriceFeedImplementation,
			securityPoolFactory: getProxyDeployerCreate2Address(
				config.proxyDeployerAddress,
				config.zeroSalt,
				config.getSecurityPoolFactoryByteCode({
					escalationGameFactory,
					openOracle: addresses.openOracle,
					sharedPoolPriceFeedImplementation,
					questionForker: addresses.questionForker,
					...modules,
					shareTokenFactory: addresses.shareTokenFactory,
					zoltar: addresses.zoltar,
					zoltarQuestionData: addresses.zoltarQuestionData,
				}),
			),
		}
	}

	return {
		getInfraContractAddresses,
	}
}
