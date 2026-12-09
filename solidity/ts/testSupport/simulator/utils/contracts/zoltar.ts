import { ReputationToken_ReputationToken, Zoltar_Zoltar, ZoltarQuestionData_ZoltarQuestionData } from '../../../../types/contractArtifact'
import { createZoltarAddressHelpers } from '@zoltar/zoltar-shared/deployment/deploymentAddresses'
import { DEFAULT_PROTOCOL_CONFIG } from '@zoltar/core-shared/deployment/protocolConfig'
import { type ReadClient, type WriteClient, writeContractAndWait } from '../clients'
import { GENESIS_REPUTATION_TOKEN, PROXY_DEPLOYER_ADDRESS } from '../constants'
import { encodeDeployData, getAddress, getCreate2Address, keccak256, type Address, type Hex, toHex } from '@zoltar/core-shared/evm/ethereum'
import { addressString } from '../bigint'
import { nonDecisionThresholdAttoRep } from '@zoltar/statoblast-shared/escalationGame/escalationMath'
import { ensureProxyDeployerDeployed, requireAddress, requireArray, requireBigInt } from '../utilities'

const ZERO_SALT: Hex = toHex(0, { size: 32 })

type UniverseData = {
	forkTime: bigint
	forkQuestionId: bigint
	forkingOutcomeIndex: bigint
	reputationToken: Address
	parentUniverseId: bigint
}

function getZoltarInitCode(zoltarQuestionDataAddress: Address): Hex {
	return encodeDeployData({
		abi: Zoltar_Zoltar.abi,
		bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
		args: [zoltarQuestionDataAddress, addressString(GENESIS_REPUTATION_TOKEN), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
	})
}

export const { getZoltarAddress } = createZoltarAddressHelpers({
	getZoltarInitCode,
	proxyDeployerAddress: addressString(PROXY_DEPLOYER_ADDRESS),
	zeroSalt: ZERO_SALT,
	zoltarQuestionDataBytecode: () => `0x${ZoltarQuestionData_ZoltarQuestionData.evm.bytecode.object}`,
})

const { getZoltarQuestionDataAddress } = createZoltarAddressHelpers({
	getZoltarInitCode,
	proxyDeployerAddress: addressString(PROXY_DEPLOYER_ADDRESS),
	zeroSalt: ZERO_SALT,
	zoltarQuestionDataBytecode: () => `0x${ZoltarQuestionData_ZoltarQuestionData.evm.bytecode.object}`,
})

function deriveRepTokenAddress(universeId: bigint, genesisRepTokenAddress: Address, zoltarAddress: Address, reputationTokenInitCode: Hex): Address {
	if (universeId === 0n) return getAddress(genesisRepTokenAddress)

	return getCreate2Address({
		from: zoltarAddress,
		salt: toHex(universeId, { size: 32 }),
		bytecodeHash: keccak256(reputationTokenInitCode),
	})
}

export const getRepTokenAddress = (universeId: bigint) => {
	const zoltarAddress = getZoltarAddress()
	const reputationTokenInitCode = encodeDeployData({
		abi: ReputationToken_ReputationToken.abi,
		bytecode: `0x${ReputationToken_ReputationToken.evm.bytecode.object}`,
		args: [zoltarAddress],
	})
	return deriveRepTokenAddress(universeId, getAddress(addressString(GENESIS_REPUTATION_TOKEN)), zoltarAddress, reputationTokenInitCode)
}

const isZoltarQuestionDataDeployed = async (client: ReadClient) => {
	const expectedDeployedBytecode: Hex = `0x${ZoltarQuestionData_ZoltarQuestionData.evm.deployedBytecode.object}`
	const address = getZoltarQuestionDataAddress()
	const deployedBytecode = await client.getCode({ address })
	return deployedBytecode === expectedDeployedBytecode
}

const deployZoltarQuestionDataTransaction = (): { data: Hex; to: Address } => ({
	data: `0x${ZoltarQuestionData_ZoltarQuestionData.evm.bytecode.object}`,
	to: addressString(PROXY_DEPLOYER_ADDRESS),
})

const ensureZoltarQuestionDataDeployed = async (client: WriteClient) => {
	await ensureProxyDeployerDeployed(client)
	if (await isZoltarQuestionDataDeployed(client)) return
	const hash = await client.sendTransaction(deployZoltarQuestionDataTransaction())
	await client.waitForTransactionReceipt({ hash })
}

export const isZoltarDeployed = async (client: ReadClient) => {
	const address = getZoltarAddress()
	const deployedBytecode = await client.getCode({ address })
	return deployedBytecode !== undefined && deployedBytecode !== '0x'
}

export const ensureZoltarDeployed = async (client: WriteClient) => {
	await ensureProxyDeployerDeployed(client)
	// Ensure ZoltarQuestionData is deployed first
	await ensureZoltarQuestionDataDeployed(client)
	if (await isZoltarDeployed(client)) return
	const zoltarQuestionDataAddress = getZoltarQuestionDataAddress()
	const initCode = getZoltarInitCode(zoltarQuestionDataAddress)
	const hash = await client.sendTransaction({ to: addressString(PROXY_DEPLOYER_ADDRESS), data: initCode })
	await client.waitForTransactionReceipt({ hash })
}

export const getUniverseData = async (client: ReadClient, universeId: bigint): Promise<UniverseData> => {
	const universeData = requireArray(
		await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'universes',
			address: getZoltarAddress(),
			args: [universeId],
		}),
		'Universe data',
	)
	return {
		forkTime: requireBigInt(universeData[0], 'Universe fork time'),
		forkQuestionId: requireBigInt(universeData[1], 'Universe fork question id'),
		forkingOutcomeIndex: requireBigInt(universeData[2], 'Universe fork outcome index'),
		reputationToken: requireAddress(universeData[3], 'Universe reputation token'),
		parentUniverseId: requireBigInt(universeData[4], 'Universe parent universe id'),
	}
}

export const forkUniverse = async (client: WriteClient, universeId: bigint, questionId: bigint) =>
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'forkUniverse',
			address: getZoltarAddress(),
			args: [universeId, questionId, (1n << 256n) - 1n],
		}),
	)

export const addRepToMigrationBalance = async (client: WriteClient, universeId: bigint, amount: bigint) =>
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'addRepToMigrationBalance',
			address: getZoltarAddress(),
			args: [universeId, amount],
		}),
	)

export const splitMigrationRep = async (client: WriteClient, universeId: bigint, amount: bigint, outcomeIndexes: (number | bigint)[], preparationAttoRep = 0n) => {
	const bigintIndices = outcomeIndexes.map(x => BigInt(x))
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'splitMigrationRep',
			address: getZoltarAddress(),
			args: [universeId, amount, bigintIndices, preparationAttoRep],
		}),
	)
}

export async function getTotalTheoreticalSupply(client: ReadClient, repToken: Address) {
	return requireBigInt(
		await client.readContract({
			abi: ReputationToken_ReputationToken.abi,
			functionName: 'getTotalTheoreticalSupply',
			address: repToken,
			args: [],
		}),
		'Total theoretical supply',
	)
}

export const getUniverseTheoreticalSupplyAttoRep = async (client: ReadClient, universeId: bigint): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'getUniverseTheoreticalSupplyAttoRep',
			address: getZoltarAddress(),
			args: [universeId],
		}),
		'Universe theoretical supply',
	)

export const getZoltarForkThreshold = async (client: ReadClient, universeId: bigint): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'getForkThresholdAttoRep',
			address: getZoltarAddress(),
			args: [universeId],
		}),
		'Zoltar fork threshold',
	)

export const getZoltarNonDecisionThreshold = async (client: ReadClient, universeId: bigint): Promise<bigint> => nonDecisionThresholdAttoRep(await getZoltarForkThreshold(client, universeId))

export const getZoltarForkThresholdDivisor = async (client: ReadClient): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'forkThresholdDivisor',
			address: getZoltarAddress(),
			args: [],
		}),
		'Zoltar fork threshold divisor',
	)

export const getZoltarForkBurnDivisor = async (client: ReadClient): Promise<bigint> =>
	requireBigInt(
		await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'forkBurnDivisor',
			address: getZoltarAddress(),
			args: [],
		}),
		'Zoltar fork burn divisor',
	)

export const ensureChild = async (client: WriteClient, universeId: bigint, outcomeIndex: bigint) =>
	await writeContractAndWait(client, () =>
		client.writeContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'ensureChild',
			address: getZoltarAddress(),
			args: [universeId, outcomeIndex],
		}),
	)

export const getMigrationRepBalanceAttoRep = async (client: ReadClient, universeId: bigint, address: Address) => {
	const repBalanceAttoRep = await client.readContract({
		abi: Zoltar_Zoltar.abi,
		functionName: 'getMigrationRepBalanceAttoRep',
		address: getZoltarAddress(),
		args: [address, universeId],
	})
	return requireBigInt(repBalanceAttoRep, 'Migration REP balance')
}
