import { describe, expect, test } from 'bun:test'
import { decodeFunctionData, encodeAbiParameters, parseAbi, parseAbiItem, parseAbiParameters, toEventSelector, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { buildSecurityPoolDeploymentRequest, buildSecurityPoolPrepareNextRequest, exportSecurityPoolTransaction, securityPoolAddressFromDeploymentLogs, validateSecurityPoolEconomics, type SecurityPoolEconomicsConfig, type SecurityPoolOriginConfig } from './securityPool.js'

const owner: Address = '0x0000000000000000000000000000000000000001'
const factory: Address = '0x0000000000000000000000000000000000000002'
const origin: SecurityPoolOriginConfig = { collateralToken: '0x0000000000000000000000000000000000000001', minimumReportCollateral: 10n ** 16n, universeId: 0n, securityMultiplierBps: 20_000n, reportPriorityFeeAttoEthPerGas: 10_000_000_000n }
const questionAdmissionPolicy: Address = '0x0000000000000000000000000000000000000004'
const economics: SecurityPoolEconomicsConfig = {
	annualFeeBps: 1_000n,
	minimumPurchaseFeeAttoEth: 10n ** 15n,
	minimumCommitmentAttoEth: 10n ** 15n,
	minimumOutcomeRate: 10n ** 15n,
	purchaseFeePeriod: 7n * 86_400n,
	resolutionFeePeriod: 7n * 86_400n,
}
// The security pool constructor's creator-chosen arguments, after the factory and deployer arguments the factory prepends.
const configurationInputs = parseAbiParameters(
	'(address collateralToken,uint256 minimumReportCollateral,uint248 universeId,uint256 securityMultiplierBps,uint256 reportPriorityFeeAttoEthPerGas) origin,uint256 horizon,address admission,(uint256 annualFeeBps,uint256 minimumPurchaseFeeAttoEth,uint256 minimumCommitmentAttoEth,uint256 minimumOutcomeRate,uint48 purchaseFeePeriod,uint48 resolutionFeePeriod) economics',
)
const factoryAbi = parseAbi(['function deploySecurityPool(bytes creationCode, bytes configuration) returns (address securityPool)'])
const creationCode = '0x1234' as const
const topic = (value: Address) => encodeAbiParameters(parseAbiParameters('address'), [value])
const base = { owner, factory, origin, questionAdmissionPolicy, maximumQuestionHorizonSeconds: 31_536_000n, economics, creationCode }

describe('shared capital security pool deployment', () => {
	test('asks the canonical factory to deploy the pinned creation code with only the creator configuration', () => {
		const request = buildSecurityPoolDeploymentRequest(base)
		expect(request).toMatchObject({ account: owner, to: factory, value: 0n })
		const configuration = encodeAbiParameters(configurationInputs, [origin, base.maximumQuestionHorizonSeconds, questionAdmissionPolicy, economics])
		// The factory accepts exactly thirteen words: no deployer or factory address is the creator's to choose.
		expect(configuration.length).toBe(2 + 13 * 64)
		expect(decodeFunctionData({ abi: factoryAbi, data: request.data })).toEqual({ functionName: 'deploySecurityPool', args: [creationCode, configuration] })
	})

	test('rejects creation code that is not whole hexadecimal bytes', () => {
		for (const invalid of ['0x', '0x123', '0xzz'] as const) expect(() => buildSecurityPoolDeploymentRequest({ ...base, creationCode: invalid })).toThrow('creation code')
	})

	test('reads the deployed security pool only from the canonical factory deployment event', () => {
		const securityPool: Address = '0x00000000000000000000000000000000000000AA'
		const topics = [toEventSelector(parseAbiItem('event SecurityPoolDeployed(address indexed securityPool, address indexed creator)')), topic(securityPool), topic(owner)]
		const log = { address: factory, data: '0x' as const, topics }
		expect(securityPoolAddressFromDeploymentLogs([{ address: owner, data: '0x', topics }, log], factory)).toBe(securityPool)
		expect(() => securityPoolAddressFromDeploymentLogs([{ address: owner, data: '0x', topics }], factory)).toThrow('deployment event is missing')
		expect(() => securityPoolAddressFromDeploymentLogs([{ ...log, topics: [topic(factory), topic(securityPool), topic(owner)] }], factory)).toThrow('deployment event is missing')
	})

	test('validates configurable fees, economic position minimums and fee periods', () => {
		const day = 86_400n
		expect(() => validateSecurityPoolEconomics({ ...economics, minimumPurchaseFeeAttoEth: 0n })).not.toThrow()
		expect(() => validateSecurityPoolEconomics({ ...economics, minimumCommitmentAttoEth: 0n })).toThrow('must be positive')
		for (const purchaseFeePeriod of [0n, day - 1n, 30n * day + 1n]) expect(() => validateSecurityPoolEconomics({ ...economics, purchaseFeePeriod })).toThrow('Purchase fee period must be between 1 and 30 days.')
		for (const purchaseFeePeriod of [day, 30n * day]) expect(() => validateSecurityPoolEconomics({ ...economics, purchaseFeePeriod })).not.toThrow()
		for (const resolutionFeePeriod of [0n, day, 3n * day - 1n, 30n * day + 1n]) expect(() => validateSecurityPoolEconomics({ ...economics, resolutionFeePeriod })).toThrow('Resolution fee period must be between 3 and 30 days.')
		for (const resolutionFeePeriod of [3n * day, 30n * day]) expect(() => validateSecurityPoolEconomics({ ...economics, resolutionFeePeriod })).not.toThrow()
		expect(() => validateSecurityPoolEconomics({ ...economics, annualFeeBps: 10_001n })).toThrow('100%')
		expect(() => validateSecurityPoolEconomics({ ...economics, annualFeeBps: 0n })).not.toThrow()
		for (const minimumOutcomeRate of [0n, 10n ** 15n - 1n, 10n ** 18n + 1n]) expect(() => validateSecurityPoolEconomics({ ...economics, minimumOutcomeRate })).toThrow('Minimum outcome exchange rate must be between 0.001 and 1.')
		for (const minimumOutcomeRate of [10n ** 15n, 10n ** 18n]) expect(() => validateSecurityPoolEconomics({ ...economics, minimumOutcomeRate })).not.toThrow()
		expect(() => validateSecurityPoolEconomics({ ...economics, purchaseFeePeriod: 2n ** 48n })).toThrow('Purchase fee period is out of range.')
		expect(() => validateSecurityPoolEconomics({ ...economics, resolutionFeePeriod: 2n ** 48n })).toThrow('Resolution fee period is out of range.')
		expect(() => buildSecurityPoolDeploymentRequest({ ...base, maximumQuestionHorizonSeconds: 0n })).toThrow('positive')
	})

	test('validates explicit universe, security multiplier and oracle priority fee without a seed pool', () => {
		for (const universeId of [-1n, 1n << 248n]) expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, universeId } })).toThrow('Origin universe')
		for (const securityMultiplierBps of [0n, 10_000n, 10_001n, 10_499n]) expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, securityMultiplierBps } })).toThrow('Security multiplier must be at least 105%.')
		expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, securityMultiplierBps: 10_500n } })).not.toThrow()
		expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, reportPriorityFeeAttoEthPerGas: 0n } })).toThrow('positive')
	})

	test('exports exact unsigned smart-account transactions and rejects malformed values', () => {
		const request = { account: owner, to: factory, data: '0xabcd' as const, value: 12n }
		expect(exportSecurityPoolTransaction({ chainId: 1, request })).toEqual({ chainId: 1, from: owner, to: factory, data: '0xabcd', value: '12' })
		expect(() => exportSecurityPoolTransaction({ chainId: 0, request })).toThrow('Choose a valid chain ID.')
		expect(() => exportSecurityPoolTransaction({ chainId: 1, request: { ...request, data: '0xabc' } })).toThrow('whole hexadecimal bytes')
	})

	test('setup resumes one fixed stage without granting callers configuration or asset authority', () => {
		const request = buildSecurityPoolPrepareNextRequest({ caller: owner, securityPool: factory })
		expect(request).toMatchObject({ account: owner, to: factory, value: 0n })
		expect(decodeFunctionData({ abi: parseAbi(['function prepareNext()']), data: request.data })).toEqual({ functionName: 'prepareNext', args: [] })
		expect(() => buildSecurityPoolPrepareNextRequest({ caller: owner, securityPool: zeroAddress })).toThrow('Security pool')
	})
})

test('deployment rejects missing collateral and a zero or oversized report stake floor', () => {
	expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, collateralToken: zeroAddress } })).toThrow('Collateral token')
	for (const minimumReportCollateral of [0n, 1n << 128n]) expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, minimumReportCollateral } })).toThrow()
})

test('#1725 minimum purchase fee must fit an empty fee stream', () => {
	expect(() => validateSecurityPoolEconomics({ ...economics, minimumPurchaseFeeAttoEth: (1n << 128n) - 1n })).not.toThrow()
	expect(() => validateSecurityPoolEconomics({ ...economics, minimumPurchaseFeeAttoEth: 1n << 128n })).toThrow('fee stream')
})

test('#1647 deployment rejects underwriting and repair grids beyond the absolute REP supply', () => {
	const supply = 11_000_000n * 10n ** 18n
	for (const securityMultiplierBps of [supply * 10_000n + 1n, supply + 1n]) {
		expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, securityMultiplierBps } })).toThrow('REP supply')
	}
	expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, securityMultiplierBps: supply * 10_000n } })).not.toThrow()
	const maximum = 100n * ((1n << 128n) - 1n - origin.minimumReportCollateral)
	expect(() => buildSecurityPoolDeploymentRequest({ ...base, economics: { ...economics, minimumCommitmentAttoEth: maximum } })).not.toThrow()
	expect(() => buildSecurityPoolDeploymentRequest({ ...base, economics: { ...economics, minimumCommitmentAttoEth: maximum + 1n } })).toThrow('report exposure')
})

test('#1625 report floor must fit the halt multiplier at its inclusive endpoint', () => {
	const maximum = ((1n << 128n) - 1n) / 10n
	expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, minimumReportCollateral: maximum } })).not.toThrow()
	expect(() => buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, minimumReportCollateral: maximum + 1n } })).toThrow('halt limit')
})
