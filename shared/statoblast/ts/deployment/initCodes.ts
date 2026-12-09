import { concatHex, encodeAbiParameters, encodeDeployData, keccak256, type Abi, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import {
	ORACLE_DISPUTE_DELAY,
	ORACLE_ESCALATION_HALT_MULTIPLIER_BPS,
	ORACLE_FEE_PERCENTAGE,
	ORACLE_MAX_SETTLEMENT_BASE_FEE_MULTIPLIER_BPS,
	ORACLE_MULTIPLIER,
	ORACLE_PROTOCOL_FEE,
	ORACLE_PROTOCOL_FEE_RECIPIENT,
	ORACLE_SETTLEMENT_TIME,
	ORACLE_TARGET_PRICE_ERROR_FOR_DISPUTE,
} from '../initialReport/oracleInitialReport.js'
import { createInfraContractAddressHelper, mapSecurityPoolModules, securityPoolModuleList, type SecurityPoolModuleId } from './deploymentAddresses.js'

// Oracle settlement parameters of the shared price feed implementation's constructor, after its WETH and OpenOracle.
const ORACLE_SETTLEMENT_PARAMETER_TYPES = [{ type: 'uint256' }, { type: 'uint48' }, { type: 'uint24' }, { type: 'uint24' }, { type: 'uint24' }, { type: 'uint16' }, { type: 'address' }, { type: 'uint256' }, { type: 'uint256' }] as const
const ORACLE_SETTLEMENT_PARAMETERS = [ORACLE_TARGET_PRICE_ERROR_FOR_DISPUTE, ORACLE_SETTLEMENT_TIME, ORACLE_DISPUTE_DELAY, ORACLE_PROTOCOL_FEE, ORACLE_FEE_PERCENTAGE, ORACLE_MULTIPLIER, ORACLE_PROTOCOL_FEE_RECIPIENT, ORACLE_ESCALATION_HALT_MULTIPLIER_BPS, ORACLE_MAX_SETTLEMENT_BASE_FEE_MULTIPLIER_BPS] as const

/** ABI-encoded SharedPoolPriceFeed implementation constructor arguments. */
function encodeSharedPoolPriceFeedArguments(weth: Address, openOracle: Address): Hex {
	return encodeAbiParameters([{ type: 'address' }, { type: 'address' }, ...ORACLE_SETTLEMENT_PARAMETER_TYPES], [weth, openOracle, ...ORACLE_SETTLEMENT_PARAMETERS])
}

/** Fee-stream ends in every security pool settlement book round down to whole days. */
const SETTLEMENT_FEE_END_GRANULARITY_SECONDS = 86_400

type BytecodeArtifact = Readonly<{ evm: Readonly<{ bytecode: Readonly<{ object: string }> }> }>
type ContractArtifact = BytecodeArtifact & Readonly<{ abi: Abi }>

/** Compiled artifacts for the proxy-deployed statoblast infrastructure; callers supply them from their own artifact module. */
type StatoblastInfrastructureArtifacts = {
	escalationGameDepositDelegate: BytecodeArtifact
	escalationGameFactory: ContractArtifact
	multicall3: BytecodeArtifact
	openOracle: BytecodeArtifact
	sharedPoolPriceFeed: BytecodeArtifact
	securityPoolFactory: ContractArtifact
	securityPool: BytecodeArtifact
	questionForker: ContractArtifact
	securityPoolModules: Readonly<Record<SecurityPoolModuleId, BytecodeArtifact>>
	shareTokenFactory: ContractArtifact
}

type SecurityPoolFactoryInputs = Record<SecurityPoolModuleId, Address> & {
	escalationGameFactory: Address
	openOracle: Address
	sharedPoolPriceFeedImplementation: Address
	questionForker: Address
	shareTokenFactory: Address
	zoltar: Address
	zoltarQuestionData: Address
}

type ZoltarAddressSources = {
	getZoltarAddress: () => Address
	getZoltarQuestionDataAddress: () => Address
}

const bytecodeOf = (artifact: BytecodeArtifact): Hex => `0x${artifact.evm.bytecode.object}`

/** Init-code builders for the statoblast infrastructure, deployed through the CREATE2 proxy deployer. */
export function createStatoblastInitCodes(artifacts: StatoblastInfrastructureArtifacts, { proxyDeployerAddress, zeroSalt }: { proxyDeployerAddress: Address; zeroSalt: Hex }) {
	const getShareTokenFactoryByteCode = (zoltar: Address) => encodeDeployData({ abi: artifacts.shareTokenFactory.abi, bytecode: bytecodeOf(artifacts.shareTokenFactory), args: [zoltar] })
	const getEscalationGameFactoryByteCode = (depositDelegate: Address) => encodeDeployData({ abi: artifacts.escalationGameFactory.abi, bytecode: bytecodeOf(artifacts.escalationGameFactory), args: [depositDelegate] })
	/** Init code of the one shared price feed implementation every security pool feed clones. */
	const getSharedPoolPriceFeedImplementationByteCode = (weth: Address, openOracle: Address) => concatHex([bytecodeOf(artifacts.sharedPoolPriceFeed), encodeSharedPoolPriceFeedArguments(weth, openOracle)])
	const getQuestionForkerByteCode = (zoltar: Address) => encodeDeployData({ abi: artifacts.questionForker.abi, bytecode: bytecodeOf(artifacts.questionForker), args: [zoltar] })
	/** Init code of a shared module implementation. Only the settlement book implementation takes an argument. */
	const getSecurityPoolModuleByteCode = (id: SecurityPoolModuleId): Hex => (id === 'securityPoolSettlementBookImplementation' ? concatHex([bytecodeOf(artifacts.securityPoolModules[id]), encodeAbiParameters([{ type: 'uint48' }], [SETTLEMENT_FEE_END_GRANULARITY_SECONDS])]) : bytecodeOf(artifacts.securityPoolModules[id]))
	/** The only security pool creation code the factory deploys; its hash is a factory constructor argument. */
	const getSecurityPoolCreationCode = (): Hex => `0x${artifacts.securityPool.evm.bytecode.object}`
	const getSecurityPoolFactoryByteCode = (inputs: SecurityPoolFactoryInputs) =>
		encodeDeployData({
			abi: artifacts.securityPoolFactory.abi,
			bytecode: `0x${artifacts.securityPoolFactory.evm.bytecode.object}`,
			args: [
				inputs.questionForker,
				inputs.zoltarQuestionData,
				inputs.escalationGameFactory,
				inputs.openOracle,
				inputs.zoltar,
				inputs.shareTokenFactory,
				inputs.sharedPoolPriceFeedImplementation,
				keccak256(getSecurityPoolCreationCode()),
				// The order is the security pool constructor's `Modules` order.
				securityPoolModuleList(inputs),
			],
		})

	/** CREATE2 addresses of every infrastructure contract for one WETH deployment and Zoltar core. */
	const createInfraContractAddresses = (weth: Address, zoltar: ZoltarAddressSources) =>
		createInfraContractAddressHelper({
			escalationGameDepositDelegateBytecode: bytecodeOf(artifacts.escalationGameDepositDelegate),
			getEscalationGameFactoryByteCode,
			getSecurityPoolFactoryByteCode,
			getQuestionForkerByteCode,
			getShareTokenFactoryByteCode,
			getZoltarAddress: zoltar.getZoltarAddress,
			getZoltarQuestionDataAddress: zoltar.getZoltarQuestionDataAddress,
			multicall3Bytecode: bytecodeOf(artifacts.multicall3),
			openOracleBytecode: bytecodeOf(artifacts.openOracle),
			getSharedPoolPriceFeedImplementationByteCode: openOracle => getSharedPoolPriceFeedImplementationByteCode(weth, openOracle),
			proxyDeployerAddress,
			securityPoolModuleBytecodes: mapSecurityPoolModules(getSecurityPoolModuleByteCode),
			zeroSalt,
		}).getInfraContractAddresses

	return {
		createInfraContractAddresses,
		getEscalationGameFactoryByteCode,
		getSharedPoolPriceFeedImplementationByteCode,
		getSecurityPoolFactoryByteCode,
		getSecurityPoolCreationCode,
		getQuestionForkerByteCode,
		getSecurityPoolModuleByteCode,
		getShareTokenFactoryByteCode,
	}
}
