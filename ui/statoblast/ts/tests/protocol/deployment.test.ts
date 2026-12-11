import { describe, expect, spyOn, test } from 'bun:test'
import { encodeAbiParameters, keccak256, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { DeploymentStatusOracle_DeploymentStatusOracle, ZoltarQuestionData_ZoltarQuestionData } from '@zoltar/ui-core-shared/contractArtifact.js'
import { asWriteClient, createMockWriteClient } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { PROXY_DEPLOYER_RUNTIME_CODE } from '@zoltar/core-shared/deployment/deploymentAddresses'
import { SECURITY_POOL_MODULE_IDS } from '@zoltar/statoblast-shared/deployment/deploymentAddresses'
import type { WriteClient } from '@zoltar/ui-core-shared/types/contracts.js'
import { getGenesisNetworkProfile, MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE, createSimulationProfile } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { assertStaticStatoblastDeploymentArtifactRuntimeCodeHashes, getDeploymentSteps, getStatoblastUiDeploymentSteps, getDeploymentStepConstructorArguments, loadDeploymentStatusOracleSnapshot } from '@zoltar/ui-statoblast-shared/protocol/deployment.js'
import { statoblast_factories_EscalationGameFactory_EscalationGameFactory } from '@zoltar/ui-statoblast-shared/contractArtifact.js'
import { installActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { createFakeBackend } from '@zoltar/ui-core-shared/tests/testUtils/fakeBackend.js'
import { assertDeploymentStepRuntimeCode } from '@zoltar/ui-zoltar-shared/protocol/deployment.js'
import * as zoltarDeploymentHelpers from '@zoltar/ui-zoltar-shared/protocol/zoltarDeploymentHelpers.js'
import { getInfraContractAddresses } from '@zoltar/ui-statoblast-shared/protocol/deploymentHelpers.js'

const simulationProfile = createSimulationProfile({ genesisOutcome: 'yes', genesisRepTokenAddress: '0x1000000000000000000000000000000000000001', wethAddress: '0x2000000000000000000000000000000000000002' })
const ORACLE_CREATION_CODE = `0x${DeploymentStatusOracle_DeploymentStatusOracle.evm.bytecode.object}` as const

// Captures the init code the oracle step submits to the proxy deployer instead of sending a transaction.
async function captureDeploymentInitCode(deploy: (client: WriteClient) => Promise<Hex>): Promise<Hex> {
	let initCode: Hex | undefined
	await deploy(
		asWriteClient(
			createMockWriteClient(request => {
				initCode = request.data
			}),
		),
	)
	if (initCode === undefined) throw new Error('The deployment step did not submit init code')
	return initCode
}

describe('statoblast deployment steps', () => {
	test('reuses address derivation without sharing mutable results or crossing deployment inputs', () => {
		const profile = createSimulationProfile({ genesisOutcome: 'yes', genesisRepTokenAddress: '0x1000000000000000000000000000000000000011', wethAddress: '0x2000000000000000000000000000000000000012' })
		const derivations = spyOn(zoltarDeploymentHelpers, 'getZoltarContractAddresses')
		try {
			const first = getInfraContractAddresses(profile)
			const expected = { ...first }
			first.securityPoolFactory = profile.wethAddress
			expect(getInfraContractAddresses({ ...profile })).toEqual(expected)
			expect(derivations).toHaveBeenCalledTimes(1)
			const otherWeth = getInfraContractAddresses({ ...profile, wethAddress: '0x2000000000000000000000000000000000000013' })
			expect(otherWeth.zoltar).toBe(expected.zoltar)
			expect(otherWeth.sharedPoolPriceFeedImplementation).not.toBe(expected.sharedPoolPriceFeedImplementation)
			expect(otherWeth.securityPoolFactory).not.toBe(expected.securityPoolFactory)
			const otherGenesis = getInfraContractAddresses({ ...profile, genesisRepTokenAddress: '0x1000000000000000000000000000000000000014' })
			expect(otherGenesis.zoltar).not.toBe(expected.zoltar)
			expect(otherGenesis.securityPoolFactory).not.toBe(expected.securityPoolFactory)
			expect(getInfraContractAddresses(profile)).toEqual(expected)
			expect(derivations).toHaveBeenCalledTimes(3)
		} finally {
			derivations.mockRestore()
		}
	})

	test('pins every directly deployed Statoblast artifact to its expected runtime code hash', () => {
		expect(assertStaticStatoblastDeploymentArtifactRuntimeCodeHashes()).toEqual(['openOracle'])
	})

	test('uses plain labels for the universe deployment steps', () => {
		const steps = getDeploymentSteps(simulationProfile)
		expect(steps.find(step => step.id === 'zoltar')?.label).toBe('Universe contract')
		expect(steps.find(step => step.id === 'zoltarQuestionData')?.label).toBe('Question data contract')
	})

	test('deployment labels use product wording even for individual contracts', () => {
		const internalLabels = /(?:zoltar|ledger|proof|cohort|callback|admission|factory|deployer|module|index|book|coordinator|services)/i
		expect(
			getDeploymentSteps(simulationProfile)
				.filter(step => internalLabels.test(step.label))
				.map(step => step.label),
		).toEqual([])
	})

	test('a deployment code mismatch uses the display label of the universe contract', async () => {
		const resetEnvironment = installActiveEnvironmentForTesting(createFakeBackend({ profile: MAINNET_NETWORK_PROFILE }))
		try {
			const universeStep = getDeploymentSteps(MAINNET_NETWORK_PROFILE).find(step => step.id === 'zoltar')
			if (universeStep?.expectedRuntimeCodeHash === undefined) throw new Error('Expected the universe deployment step and contract hash')
			const invalidCode = '0x6000'
			await expect(
				loadDeploymentStatusOracleSnapshot({
					getCode: async ({ address }) => (address === universeStep.address ? invalidCode : '0x'),
					readContract: async ({ functionName }) => {
						throw new Error(`Unexpected read without a status oracle: ${functionName}`)
					},
				}),
			).rejects.toThrow(`Unexpected contract code for Universe contract at ${universeStep.address}: expected ${universeStep.expectedRuntimeCodeHash}, received ${keccak256(invalidCode)}`)
		} finally {
			resetEnvironment()
		}
	})

	test('the missing expected hash message keeps the underlying ID private in Statoblast', () => {
		const universeStep = getStatoblastUiDeploymentSteps(MAINNET_NETWORK_PROFILE).find(step => step.id === 'zoltar')
		if (universeStep === undefined) throw new Error('Expected the universe deployment step')
		const stepWithoutHash = { id: universeStep.id, address: universeStep.address }
		const stepWithDisplayLabel = { ...stepWithoutHash, verificationLabel: universeStep.verificationLabel }
		expect(() => assertDeploymentStepRuntimeCode(stepWithDisplayLabel, '0x6000')).toThrow('Could not verify the contract code for deployment step Universe contract on the active network')
		expect(() => assertDeploymentStepRuntimeCode(stepWithoutHash, '0x6000')).toThrow('Could not verify the contract code for deployment step zoltar on the active network')
	})

	test('deploys every shared security pool module implementation with a pinned runtime code hash', async () => {
		const publicProfiles = [MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE].flatMap(profile => (['yes', 'no'] as const).map(outcome => getGenesisNetworkProfile(profile, outcome)))
		for (const profile of [...publicProfiles, simulationProfile]) {
			const steps = getDeploymentSteps(profile)
			const constructorArguments = getDeploymentStepConstructorArguments(profile)
			for (const id of SECURITY_POOL_MODULE_IDS) {
				const module = steps.find(step => step.id === id)
				if (module === undefined) throw new Error(`Missing security pool module deployment step ${id}`)
				expect(module.dependencies).toEqual(['proxyDeployer'])
				expect(await captureDeploymentInitCode(module.deploy)).toMatch(/^0x[0-9a-f]+$/)
				expect(module.expectedRuntimeCodeHash).toMatch(/^0x[0-9a-f]{64}$/)
				// Only the settlement book implementation takes a constructor argument: its one-day fee-end granularity.
				expect(constructorArguments[id]).toBe(id === 'securityPoolSettlementBookImplementation' ? encodeAbiParameters([{ type: 'uint48' }], [86_400]).slice(2) : '')
			}
		}
	})

	test('deploys the escalation game factory from its bare creation code', async () => {
		const factory = getDeploymentSteps(simulationProfile).find(step => step.id === 'escalationGameFactory')
		if (factory === undefined) throw new Error('Missing escalation deployment step')
		expect(factory.dependencies).toEqual(['proxyDeployer'])
		const initCode = await captureDeploymentInitCode(factory.deploy)
		expect(initCode.endsWith(statoblast_factories_EscalationGameFactory_EscalationGameFactory.evm.bytecode.object)).toBe(true)
	})

	test('the deployment status oracle step deploys the statoblast oracle, not the zoltar-only oracle', async () => {
		for (const profile of [MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE, simulationProfile]) {
			const steps = getDeploymentSteps(profile)
			const oracleStep = steps.find(step => step.id === 'deploymentStatusOracle')
			if (oracleStep === undefined) throw new Error(`Missing deployment status oracle step for ${profile.id}`)
			const statoblastStepIds = ['questionForker', 'escalationGameFactory', 'securityPoolFactory', ...SECURITY_POOL_MODULE_IDS]
			for (const stepId of statoblastStepIds) {
				if (steps.every(step => step.id !== stepId)) throw new Error(`Missing statoblast deployment step ${stepId} for ${profile.id}`)
			}
			// The oracle address is derived from its init bytecode, which embeds the
			// monitored contract list. The statoblast list includes extra
			// statoblast contracts, so the address must differ from the zoltar-only one.
			const zoltarOracle = (await import('@zoltar/ui-zoltar-shared/protocol/deployment.js')).getDeploymentSteps(profile).find(step => step.id === 'deploymentStatusOracle')
			if (zoltarOracle === undefined) throw new Error('Missing zoltar oracle step')
			expect(oracleStep.address === zoltarOracle.address).toBe(false)
		}
	})

	test('the oracle constructor monitors every non-oracle deployment step in exact plan order', async () => {
		for (const profile of [MAINNET_NETWORK_PROFILE, SEPOLIA_NETWORK_PROFILE, simulationProfile]) {
			const steps = getDeploymentSteps(profile)
			const oracleStep = steps.find(step => step.id === 'deploymentStatusOracle')
			if (oracleStep === undefined) throw new Error(`Missing deployment status oracle step for ${profile.id}`)
			const expectedMonitoredAddresses = steps.filter(step => step.id !== 'deploymentStatusOracle').map(step => step.address)

			const initCode = await captureDeploymentInitCode(oracleStep.deploy)
			expect(initCode.startsWith(ORACLE_CREATION_CODE)).toBe(true)
			expect(`0x${initCode.slice(ORACLE_CREATION_CODE.length)}`).toBe(encodeAbiParameters([{ type: 'address[]' }], [expectedMonitoredAddresses]))
		}
	})

	test('reports shared steps already installed by the other genesis root before this root has a status oracle', async () => {
		const resetEnvironment = installActiveEnvironmentForTesting(createFakeBackend({ profile: MAINNET_NETWORK_PROFILE }))
		try {
			const steps = getDeploymentSteps(MAINNET_NETWORK_PROFILE)
			const proxyStep = steps.find(step => step.id === 'proxyDeployer')
			const questionDataStep = steps.find(step => step.id === 'zoltarQuestionData')
			if (proxyStep === undefined || questionDataStep === undefined) throw new Error('Expected proxy and question data deployment steps')
			const questionDataRuntimeCode: Hex = `0x${ZoltarQuestionData_ZoltarQuestionData.evm.deployedBytecode.object}`
			const snapshot = await loadDeploymentStatusOracleSnapshot({
				getCode: async ({ address }) => {
					if (address === proxyStep.address) return PROXY_DEPLOYER_RUNTIME_CODE
					if (address === questionDataStep.address) return questionDataRuntimeCode
					return '0x'
				},
				readContract: async ({ functionName }) => {
					throw new Error(`Unexpected read without a status oracle: ${functionName}`)
				},
			})
			expect(snapshot.deploymentStatuses.filter(step => step.deployed).map(step => step.id)).toEqual(['proxyDeployer', 'zoltarQuestionData'])
			expect(snapshot.applicationDeploymentComplete).toBe(false)
		} finally {
			resetEnvironment()
		}
	})

	test('marks a step undeployed when the status oracle flags it but the chain has no code at its address', async () => {
		const resetEnvironment = installActiveEnvironmentForTesting(createFakeBackend({ profile: MAINNET_NETWORK_PROFILE }))
		try {
			const steps = getDeploymentSteps(MAINNET_NETWORK_PROFILE)
			const oracleStep = steps.find(step => step.id === 'deploymentStatusOracle')
			if (oracleStep === undefined) throw new Error('Expected the deployment status oracle step')
			const oracleRuntimeCode: Hex = `0x${DeploymentStatusOracle_DeploymentStatusOracle.evm.deployedBytecode.object}`
			const allStepsMask = (1n << BigInt(steps.length - 1)) - 1n
			const snapshot = await loadDeploymentStatusOracleSnapshot({
				getCode: async ({ address }) => (address === oracleStep.address ? oracleRuntimeCode : '0x'),
				readContract: async ({ functionName }) => {
					if (functionName === 'getDeploymentMask') return allStepsMask as never
					throw new Error(`Unexpected read: ${functionName}`)
				},
			})
			expect(snapshot.deploymentStatuses.find(step => step.id === 'deploymentStatusOracle')?.deployed).toBe(true)
			expect(snapshot.deploymentStatuses.filter(step => step.id !== 'deploymentStatusOracle' && step.deployed).map(step => step.id)).toEqual([])
			expect(snapshot.applicationDeploymentComplete).toBe(false)
		} finally {
			resetEnvironment()
		}
	})
})
