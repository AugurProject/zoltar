import { poolErrors, contractCodeUnverified, contractSettingsMismatch } from '../copy/protocolErrors.js'
import { encodeDeployData, parseAbi, type Address } from '@zoltar/core-shared/evm/ethereum'
import type { ReadClient } from '@zoltar/ui-core-shared/wallet/clients.js'
import { statoblast_securityPool_admission_SecurityPoolHorizonAdmissionPolicy_SecurityPoolHorizonAdmissionPolicy as horizonArtifact, statoblast_securityPool_admission_SecurityPoolFixedAdmissionPolicy_SecurityPoolFixedAdmissionPolicy as fixedArtifact } from '../contractArtifact.js'
import { ZoltarQuestionData_ZoltarQuestionData, Zoltar_Zoltar } from '@zoltar/ui-core-shared/contractArtifact.js'
import { verifyRuntimeCode, type SecurityPoolTransaction } from './securityPool.js'
import { getZoltarContractAddresses } from '@zoltar/ui-zoltar-shared/protocol/zoltarDeploymentHelpers.js'
import { requireBigintValue } from './decoders.js'
import { nonDecisionThresholdAttoRep } from '@zoltar/statoblast-shared/escalationGame/escalationMath'
import { createUserFacingError } from '@zoltar/ui-core-shared/lib/errors.js'
import * as copy from '../copy/securityPool.js'

const admissionAbi = parseAbi([
	'function questionData() view returns (address)',
	'function maximumQuestionHorizonSeconds() view returns (uint256)',
	'function universeId() view returns (uint248)',
	'function isQuestionAllowed(address securityPool,uint248 universeId,uint256 questionId) view returns (bool)',
	'function questionCount() view returns (uint256)',
	'function getQuestions(uint256 start,uint256 count) view returns (uint256[])',
])
export type SecurityPoolAdmission = { address: Address; mode: 'horizon' | 'custom' } | { address: Address; mode: 'fixed'; questions: readonly bigint[]; questionCount: bigint; questionStart: bigint }

// Leave headroom under the per-transaction gas cap even when all IDs use 32 bytes.
const maxFixedAdmissionQuestions = 700

export function requireFixedAdmissionQuestionLimit(count: number) {
	if (count > maxFixedAdmissionQuestions) throw new Error(copy.fixedQuestionLimit(maxFixedAdmissionQuestions))
}

/** Classify known horizon and fixed-list policies from runtime code. */
export function identifySecurityPoolAdmission(code: Awaited<ReturnType<ReadClient['getCode']>>) {
	try {
		verifyRuntimeCode(code, `0x${horizonArtifact.evm.deployedBytecode.object}`, horizonArtifact.evm.deployedBytecode.immutableReferences, 'horizon question rules')
		return 'horizon'
	} catch (failure) {
		if (!(failure instanceof Error) || (failure.message !== contractCodeUnverified('horizon question rules') && failure.message !== contractSettingsMismatch('horizon question rules'))) throw failure
	}
	try {
		verifyRuntimeCode(code, `0x${fixedArtifact.evm.deployedBytecode.object}`, fixedArtifact.evm.deployedBytecode.immutableReferences, 'fixed question rules')
		return 'fixed'
	} catch (failure) {
		if (!(failure instanceof Error) || (failure.message !== contractCodeUnverified('fixed question rules') && failure.message !== contractSettingsMismatch('fixed question rules'))) throw failure
		return 'custom'
	}
}

/** Curation is based on deployed bytecode, never an untrusted policy's self-description. */
export async function loadSecurityPoolAdmission(client: Pick<ReadClient, 'getCode' | 'readContract'>, address: Address, universeId: bigint, blockNumber?: bigint, questionStart = 0n): Promise<SecurityPoolAdmission> {
	const mode = identifySecurityPoolAdmission(await client.getCode({ address, blockNumber }))
	if (mode === 'horizon') {
		const registry = await client.readContract({ address, abi: admissionAbi, functionName: 'questionData', blockNumber })
		if (typeof registry !== 'string' || registry.toLowerCase() !== getZoltarContractAddresses().zoltarQuestionData.toLowerCase()) return { address, mode: 'custom' }
	}
	if (mode !== 'fixed') return { address, mode }
	const policyUniverse = await client.readContract({ address, abi: admissionAbi, functionName: 'universeId', blockNumber })
	if (policyUniverse !== universeId) return { address, mode: 'custom' }
	const questionCount = await client.readContract({ address, abi: admissionAbi, functionName: 'questionCount', blockNumber })
	if (typeof questionCount !== 'bigint' || questionCount < 0n) throw new Error(poolErrors.approvedQuestionCount)
	const start = questionStart > questionCount ? 0n : questionStart
	const remaining = questionCount - start
	const questions = await client.readContract({ address, abi: admissionAbi, functionName: 'getQuestions', args: [start, remaining < 64n ? remaining : 64n], blockNumber })
	if (!Array.isArray(questions) || questions.some(id => typeof id !== 'bigint')) throw new Error(poolErrors.approvedQuestionPage)
	const approved = questions.map(id => {
		if (typeof id !== 'bigint') throw new Error(poolErrors.approvedQuestionId)
		return id
	})
	return { address, mode: 'fixed', questions: approved, questionCount, questionStart: start }
}

export function securityPoolAdmissionCreationRequest(owner: Address, mode: 'horizon' | 'fixed', universeId: bigint, questionIds: readonly bigint[], horizon: bigint): SecurityPoolTransaction {
	if (mode === 'horizon') {
		if (horizon <= 0n || horizon > (1n << 48n) - 1n) throw new Error(copy.horizonInvalid)
		return { account: owner, value: 0n, data: encodeDeployData({ abi: horizonArtifact.abi, bytecode: `0x${horizonArtifact.evm.bytecode.object}`, args: [getZoltarContractAddresses().zoltarQuestionData, horizon] }), reviewDescription: copy.horizonQuestionRulesReview(horizon) }
	}
	requireFixedAdmissionQuestionLimit(questionIds.length)
	if (questionIds.length === 0) throw new Error(poolErrors.selectApprovedQuestion)
	if (questionIds.some((id, index) => id < 0n || id >= 1n << 256n || (index > 0 && id <= (questionIds[index - 1] ?? id)))) throw new Error(poolErrors.approvedQuestionOrder)
	return {
		account: owner,
		value: 0n,
		data: encodeDeployData({ abi: fixedArtifact.abi, bytecode: `0x${fixedArtifact.evm.bytecode.object}`, args: [universeId, questionIds] }),
		reviewDescription: copy.fixedQuestionRulesReview(universeId, questionIds),
	}
}

/** New registrations require an existing question that has not closed. */
export async function requireSecurityPoolQuestionOpen(client: Pick<ReadClient, 'readContract'>, questionId: bigint, blockNumber: bigint | undefined, inclusionTimestamp: bigint) {
	const endValue = await client.readContract({ address: getZoltarContractAddresses().zoltarQuestionData, abi: ZoltarQuestionData_ZoltarQuestionData.abi, functionName: 'getQuestionEndDate', args: [questionId], blockNumber })
	const end = requireBigintValue(endValue, 'question end time')
	if (end === 0n) throw createUserFacingError(copy.questionMissingForRegistration)
	if (end <= inclusionTimestamp) throw createUserFacingError(copy.questionEndedForRegistration)
}

export async function requireSecurityPoolQuestionAdmission(client: Pick<ReadClient, 'readContract'>, policy: Address, securityPool: Address, universeId: bigint, questionId: bigint, blockNumber?: bigint) {
	if ((await client.readContract({ address: policy, abi: admissionAbi, functionName: 'isQuestionAllowed', args: [securityPool, universeId, questionId], blockNumber })) !== true) throw createUserFacingError(copy.questionRulesDisallowRegistration)
}

/** Checks the factory's binary question shape and minimum escalation headroom at one block. */
export async function requireSecurityPoolQuestionEligibility(client: Pick<ReadClient, 'readContract'>, universeId: bigint, questionId: bigint, blockNumber?: bigint) {
	const addresses = getZoltarContractAddresses()
	const [labels, thresholdValue, supplyValue] = await Promise.all([
		client.readContract({ address: addresses.zoltarQuestionData, abi: ZoltarQuestionData_ZoltarQuestionData.abi, functionName: 'getOutcomeLabels', args: [questionId, 0n, 3n], blockNumber }),
		client.readContract({ address: addresses.zoltar, abi: Zoltar_Zoltar.abi, functionName: 'getForkThresholdAttoRep', args: [universeId], blockNumber }),
		client.readContract({ address: addresses.zoltar, abi: Zoltar_Zoltar.abi, functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [universeId], blockNumber }),
	])
	if (!Array.isArray(labels) || labels.length !== 2 || labels[0] !== 'Yes' || labels[1] !== 'No') throw createUserFacingError(copy.questionOutcomeRegistrationRequired)
	const threshold = nonDecisionThresholdAttoRep(requireBigintValue(thresholdValue, 'fork threshold'))
	const supply = requireBigintValue(supplyValue, 'universe theoretical REP supply')
	const supplyBasedDeposit = supply / 10_000_000n
	const initialDeposit = supplyBasedDeposit < 10n ** 18n ? 10n ** 18n : supplyBasedDeposit
	if (threshold <= initialDeposit) throw createUserFacingError(copy.registrationForkThresholdTooLow)
}
