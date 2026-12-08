import { encodeDeployData, encodeAbiParameters, getCreate2Address, keccak256, type Address, type Hex, toHex } from '@zoltar/core-shared/evm/ethereum'
import { createQuestionLedgerAddressHelper } from '../../../evm/questionLedgerAddressDerivation'
import { createDeploymentStatusOracleAddressHelper } from '@zoltar/core-shared/deployment/deploymentAddresses'
import { createStatoblastInitCodes } from '@zoltar/statoblast-shared/deployment/initCodes'
import { mapSecurityPoolModules, SECURITY_POOL_MODULE_IDS } from '@zoltar/statoblast-shared/deployment/deploymentAddresses'
import { createZoltarAddressHelpers } from '@zoltar/zoltar-shared/deployment/deploymentAddresses'
import { DEFAULT_PROTOCOL_CONFIG } from '@zoltar/core-shared/deployment/protocolConfig'
import type { WriteClient } from '../clients'
import { GENESIS_REPUTATION_TOKEN, PROXY_DEPLOYER_ADDRESS } from '../constants'
import { addressString } from '../bigint'
import { contractExists } from '../utilities'
import {
	DeploymentStatusOracle_DeploymentStatusOracle,
	statoblast_EscalationGame_EscalationGame,
	statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate,
	statoblast_Multicall3_Multicall3,
	statoblast_SharedPoolPriceFeed_SharedPoolPriceFeed,
	statoblast_factories_EscalationGameFactory_EscalationGameFactory,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory,
	statoblast_factories_ShareTokenFactory_ShareTokenFactory,
	statoblast_openOracle_OpenOracle_OpenOracle,
	statoblast_SecurityPool_SecurityPool,
	statoblast_QuestionForker_QuestionForker,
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
	statoblast_tokens_ShareToken_ShareToken,
	Zoltar_Zoltar,
	ZoltarQuestionData_ZoltarQuestionData,
} from '../../../../types/contractArtifact'
import { objectEntries } from '../typescript'
import { getRepTokenAddress } from './zoltar'
import { boundCloneInitCode, priceFeedCloneBindings } from '../../../boundClones'

const ZERO_SALT: Hex = toHex(0, { size: 32 })
const MULTICALL3_BYTECODE = `0x${statoblast_Multicall3_Multicall3.evm.bytecode.object}` satisfies Hex
const MAINNET_WETH_ADDRESS = '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2' satisfies Address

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
		securityPoolModules: {
			securityPoolCapitalLedgerImplementation: statoblast_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger,
			securityPoolCapitalLifecycleDelegate: statoblast_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate,
			securityPoolCapitalRepairAuctionDelegate: statoblast_SecurityPoolCapitalRepairAuctionDelegate_SecurityPoolCapitalRepairAuctionDelegate,
			securityPoolCommitmentIndexImplementation: statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex,
			securityPoolCapitalFeeStreamsImplementation: statoblast_SecurityPoolCapitalFeeStreams_SecurityPoolCapitalFeeStreams,
			securityPoolSettlementBookImplementation: statoblast_SecurityPoolSettlementBook_SecurityPoolSettlementBook,
			securityPoolSettlementImplementation: statoblast_SecurityPoolSettlement_SecurityPoolSettlement,
			securityPoolReporterLedgerImplementation: statoblast_SecurityPoolReporterLedger_SecurityPoolReporterLedger,
			securityPoolForkCoordinatorImplementation: statoblast_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator,
			securityPoolServicesImplementation: statoblast_SecurityPoolServices_SecurityPoolServices,
			securityPoolRepairAuctionImplementation: statoblast_SecurityPoolRepairAuction_SecurityPoolRepairAuction,
		},
		shareTokenFactory: statoblast_factories_ShareTokenFactory_ShareTokenFactory,
	},
	{ proxyDeployerAddress: addressString(PROXY_DEPLOYER_ADDRESS), zeroSalt: ZERO_SALT },
)

const { getEscalationGameFactoryByteCode, getSharedPoolPriceFeedImplementationByteCode, getSecurityPoolFactoryByteCode, getQuestionForkerByteCode, getSecurityPoolModuleByteCode, getShareTokenFactoryByteCode } = statoblastInitCodes

export { getSecurityPoolModuleByteCode, getSharedPoolPriceFeedImplementationByteCode }

export function getDeploymentStepAddresses() {
	return getDeploymentStatusOracleSteps().map(step => step.address)
}

function getDeploymentStatusOracleByteCode() {
	return encodeDeployData({
		abi: DeploymentStatusOracle_DeploymentStatusOracle.abi,
		bytecode: `0x${DeploymentStatusOracle_DeploymentStatusOracle.evm.bytecode.object}`,
		args: [getDeploymentStepAddresses()],
	})
}

const getZoltarInitCode = (zoltarQuestionDataAddress: Address): Hex =>
	(() => {
		return encodeDeployData({
			abi: Zoltar_Zoltar.abi,
			bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
			args: [zoltarQuestionDataAddress, addressString(GENESIS_REPUTATION_TOKEN), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
		})
	})()

const getZoltarQuestionDataByteCode = (): Hex =>
	encodeDeployData({
		abi: ZoltarQuestionData_ZoltarQuestionData.abi,
		bytecode: `0x${ZoltarQuestionData_ZoltarQuestionData.evm.bytecode.object}`,
	})

const { getZoltarAddress, getZoltarQuestionDataAddress } = createZoltarAddressHelpers({
	getZoltarInitCode,
	proxyDeployerAddress: addressString(PROXY_DEPLOYER_ADDRESS),
	zeroSalt: ZERO_SALT,
	zoltarQuestionDataBytecode: getZoltarQuestionDataByteCode,
})

export const getInfraContractAddresses = statoblastInitCodes.createInfraContractAddresses(MAINNET_WETH_ADDRESS, { getZoltarAddress, getZoltarQuestionDataAddress })

const { getDeploymentStatusOracleAddress } = createDeploymentStatusOracleAddressHelper({
	deploymentStatusOracleBytecode: getDeploymentStatusOracleByteCode,
	proxyDeployerAddress: addressString(PROXY_DEPLOYER_ADDRESS),
	zeroSalt: ZERO_SALT,
})

export const { getQuestionLedgerAddresses } = createQuestionLedgerAddressHelper({
	getEscalationGameInitCode: (questionLedger, repToken) =>
		encodeDeployData({
			abi: statoblast_EscalationGame_EscalationGame.abi,
			bytecode: `0x${statoblast_EscalationGame_EscalationGame.evm.bytecode.object}`,
			args: [questionLedger, repToken, getInfraContractAddresses().escalationGameDepositDelegate],
		}),
	getInfraContracts: () => getInfraContractAddresses(),
	getPriceFeedAddress: (securityPool, universeId) => {
		const infra = getInfraContractAddresses()
		const bindings = priceFeedCloneBindings({ securityPoolFactory: infra.securityPoolFactory, securityPool, universeId, repToken: getRepTokenAddress(universeId) })
		const salt = keccak256(encodeAbiParameters([{ type: 'address' }, { type: 'uint248' }], [securityPool, universeId]))
		return getCreate2Address({ from: infra.securityPoolFactory, bytecode: boundCloneInitCode(infra.sharedPoolPriceFeedImplementation, bindings), salt })
	},
	getRepTokenAddress,
	getBoundCloneInitCode: boundCloneInitCode,
	getShareTokenInitCode: (securityPoolFactory, zoltarAddress, questionId) =>
		encodeDeployData({
			abi: statoblast_tokens_ShareToken_ShareToken.abi,
			bytecode: `0x${statoblast_tokens_ShareToken_ShareToken.evm.bytecode.object}`,
			args: [securityPoolFactory, zoltarAddress, questionId],
		}),
})

export async function loadDeploymentStatusOracleMask(client: Pick<WriteClient, 'readContract'>): Promise<bigint> {
	return BigInt(
		await client.readContract({
			abi: DeploymentStatusOracle_DeploymentStatusOracle.abi,
			functionName: 'getDeploymentMask',
			address: getDeploymentStatusOracleAddress(),
			args: [],
		}),
	)
}

export async function ensureDeploymentStatusOracleDeployed(client: WriteClient): Promise<void> {
	const deploymentStatusOracleAddress = getDeploymentStatusOracleAddress()
	if (await contractExists(client, deploymentStatusOracleAddress)) return
	const hash = await client.sendTransaction({ to: addressString(PROXY_DEPLOYER_ADDRESS), data: getDeploymentStatusOracleByteCode() })
	await client.waitForTransactionReceipt({ hash })
}

function getDeploymentStatusOracleSteps() {
	const infraContracts = getInfraContractAddresses()
	return [
		{ id: 'proxyDeployer', address: addressString(PROXY_DEPLOYER_ADDRESS) },
		{ id: 'multicall3', address: infraContracts.multicall3 },
		{ id: 'zoltarQuestionData', address: infraContracts.zoltarQuestionData },
		{ id: 'zoltar', address: infraContracts.zoltar },
		{ id: 'openOracle', address: infraContracts.openOracle },
		{ id: 'shareTokenFactory', address: infraContracts.shareTokenFactory },
		{ id: 'sharedPoolPriceFeedImplementation', address: infraContracts.sharedPoolPriceFeedImplementation },
		{ id: 'questionForker', address: infraContracts.questionForker },
		{ id: 'escalationGameDepositDelegate', address: infraContracts.escalationGameDepositDelegate },
		{ id: 'escalationGameFactory', address: infraContracts.escalationGameFactory },
		{ id: 'securityPoolFactory', address: infraContracts.securityPoolFactory },
		...SECURITY_POOL_MODULE_IDS.map(id => ({ id, address: infraContracts[id] })),
	] as const
}

type DeploymentStatusOracleStepId = ReturnType<typeof getDeploymentStatusOracleSteps>[number]['id']

function isDeploymentStatusOracleStepDeployed(deploymentMask: bigint, stepId: DeploymentStatusOracleStepId) {
	const bitIndex = getDeploymentStatusOracleSteps().findIndex(step => step.id === stepId)
	if (bitIndex === -1) throw new Error(`Unknown deployment status oracle step: ${stepId}`)
	return (deploymentMask & (1n << BigInt(bitIndex))) !== 0n
}

async function getInfraDeployedInformation(client: WriteClient): Promise<{ [key in keyof ReturnType<typeof getInfraContractAddresses>]: boolean }> {
	const deploymentMask = await loadDeploymentStatusOracleMask(client)
	return {
		multicall3: isDeploymentStatusOracleStepDeployed(deploymentMask, 'multicall3'),
		openOracle: isDeploymentStatusOracleStepDeployed(deploymentMask, 'openOracle'),
		zoltar: isDeploymentStatusOracleStepDeployed(deploymentMask, 'zoltar'),
		shareTokenFactory: isDeploymentStatusOracleStepDeployed(deploymentMask, 'shareTokenFactory'),
		sharedPoolPriceFeedImplementation: isDeploymentStatusOracleStepDeployed(deploymentMask, 'sharedPoolPriceFeedImplementation'),
		questionForker: isDeploymentStatusOracleStepDeployed(deploymentMask, 'questionForker'),
		escalationGameFactory: isDeploymentStatusOracleStepDeployed(deploymentMask, 'escalationGameFactory'),
		escalationGameDepositDelegate: isDeploymentStatusOracleStepDeployed(deploymentMask, 'escalationGameDepositDelegate'),
		zoltarQuestionData: isDeploymentStatusOracleStepDeployed(deploymentMask, 'zoltarQuestionData'),
		securityPoolFactory: isDeploymentStatusOracleStepDeployed(deploymentMask, 'securityPoolFactory'),
		...mapSecurityPoolModules(id => isDeploymentStatusOracleStepDeployed(deploymentMask, id)),
	}
}
export async function ensureInfraDeployed(client: WriteClient): Promise<void> {
	const contractAddresses = getInfraContractAddresses()

	const deployBytecode = async (label: string, bytecode: Hex) => {
		const hash = await client.sendTransaction({ to: addressString(PROXY_DEPLOYER_ADDRESS), data: bytecode })
		const receipt = await client.waitForTransactionReceipt({ hash })
		if (receipt.status === 'reverted') throw new Error(`infra deploy reverted while creating ${label}: ${hash}`)
	}

	await ensureDeploymentStatusOracleDeployed(client)
	const existence = await getInfraDeployedInformation(client)

	if (!existence['multicall3']) await deployBytecode('multicall3', MULTICALL3_BYTECODE)
	if (!existence['openOracle']) await deployBytecode('openOracle', `0x${statoblast_openOracle_OpenOracle_OpenOracle.evm.bytecode.object}`)
	if (!existence['zoltarQuestionData']) await deployBytecode('zoltarQuestionData', getZoltarQuestionDataByteCode())
	if (!existence['zoltar']) {
		const initCode = encodeDeployData({
			abi: Zoltar_Zoltar.abi,
			bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
			args: [contractAddresses.zoltarQuestionData, addressString(GENESIS_REPUTATION_TOKEN), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
		})
		await deployBytecode('zoltar', initCode)
	}
	if (!existence['shareTokenFactory']) await deployBytecode('shareTokenFactory', getShareTokenFactoryByteCode(getZoltarAddress()))
	if (!existence['sharedPoolPriceFeedImplementation']) await deployBytecode('sharedPoolPriceFeedImplementation', getSharedPoolPriceFeedImplementationByteCode(MAINNET_WETH_ADDRESS, contractAddresses.openOracle))
	if (!existence['questionForker']) await deployBytecode('questionForker', getQuestionForkerByteCode(contractAddresses.zoltar))
	if (!existence['escalationGameDepositDelegate']) await deployBytecode('escalationGameDepositDelegate', `0x${statoblast_EscalationGameDepositDelegate_EscalationGameDepositDelegate.evm.bytecode.object}`)
	if (!existence['escalationGameFactory']) await deployBytecode('escalationGameFactory', getEscalationGameFactoryByteCode(contractAddresses.escalationGameDepositDelegate))
	if (!existence['securityPoolFactory']) await deployBytecode('securityPoolFactory', getSecurityPoolFactoryByteCode(contractAddresses))
	for (const id of SECURITY_POOL_MODULE_IDS) if (!existence[id]) await deployBytecode(id, getSecurityPoolModuleByteCode(id))

	for (const [name, contractAddress] of objectEntries(contractAddresses)) {
		if (!(await contractExists(client, contractAddress))) throw new Error(`${name} does not exist even though we deployed it`)
	}
	if (!(await contractExists(client, getDeploymentStatusOracleAddress()))) throw new Error('deploymentStatusOracle does not exist even though we deployed it')
}
