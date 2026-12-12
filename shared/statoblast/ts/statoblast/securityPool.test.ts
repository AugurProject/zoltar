import { describe, expect, test } from 'bun:test'
import { decodeFunctionData, encodeAbiParameters, parseAbi, parseAbiItem, parseAbiParameters, toEventSelector, zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import { boundCloneRuntimeCode, buildSecurityPoolDeploymentRequest, exportSecurityPoolTransaction, SECURITY_POOL_BINDING_WORDS, securityPoolAddressFromDeploymentLogs, securityPoolCloneConfiguration, validateSecurityPoolEconomics, type SecurityPoolEconomicsConfig, type SecurityPoolOriginConfig } from './securityPool.js'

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
// The creator-chosen configuration every security pool clone binds.
const configurationInputs = parseAbiParameters(
	'(address collateralToken,uint256 minimumReportCollateral,uint248 universeId,uint256 securityMultiplierBps,uint256 reportPriorityFeeAttoEthPerGas) origin,address admission,(uint256 annualFeeBps,uint256 minimumPurchaseFeeAttoEth,uint256 minimumCommitmentAttoEth,uint256 minimumOutcomeRate,uint48 purchaseFeePeriod,uint48 resolutionFeePeriod) economics',
)
const factoryAbi = parseAbi(['function deploySecurityPool(bytes configuration) returns (address securityPool)'])
const topic = (value: Address) => encodeAbiParameters(parseAbiParameters('address'), [value])
const base = { owner, factory, origin, questionAdmissionPolicy, economics }

describe('shared capital security pool deployment', () => {
	test('asks the canonical factory to clone its pinned implementation with only the creator configuration', () => {
		const request = buildSecurityPoolDeploymentRequest(base)
		expect(request).toMatchObject({ account: owner, to: factory, value: 0n })
		const configuration = encodeAbiParameters(configurationInputs, [origin, questionAdmissionPolicy, economics])
		// The factory accepts exactly twelve words: no deployer or factory address is the creator's to choose.
		expect(configuration.length).toBe(2 + 12 * 64)
		expect(SECURITY_POOL_BINDING_WORDS).toBe(12)
		// A pool clone binds exactly that configuration; verifiers read it back with the same layout.
		const runtime = boundCloneRuntimeCode(factory, configuration)
		expect(securityPoolCloneConfiguration(runtime)).toBe(configuration)
		expect(() => securityPoolCloneConfiguration(boundCloneRuntimeCode(factory, `${configuration}${'00'.repeat(32)}`))).toThrow('Could not verify the code or linked addresses for the security pool.')
		expect(decodeFunctionData({ abi: factoryAbi, data: request.data })).toEqual({ functionName: 'deploySecurityPool', args: [configuration] })
	})

	for (const universeId of [0n, (1n << 248n) - 1n]) {
		test(`named configuration groups retain the flat wire encoding at universe ${universeId}`, () => {
			const request = buildSecurityPoolDeploymentRequest({ ...base, origin: { ...origin, universeId } })
			const flat = encodeAbiParameters(parseAbiParameters('address,uint256,uint248,uint256,uint256,address,uint256,uint256,uint256,uint256,uint48,uint48'), [
				origin.collateralToken,
				origin.minimumReportCollateral,
				universeId,
				origin.securityMultiplierBps,
				origin.reportPriorityFeeAttoEthPerGas,
				questionAdmissionPolicy,
				economics.annualFeeBps,
				economics.minimumPurchaseFeeAttoEth,
				economics.minimumCommitmentAttoEth,
				economics.minimumOutcomeRate,
				economics.purchaseFeePeriod,
				economics.resolutionFeePeriod,
			])
			expect(decodeFunctionData({ abi: factoryAbi, data: request.data })).toEqual({ functionName: 'deploySecurityPool', args: [flat] })
		})
	}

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
