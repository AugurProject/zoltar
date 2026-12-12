import { describe, expect, test } from 'bun:test'
import { encodeAbiParameters, parseAbiParameters, keccak256 } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact,
	statoblast_securityPool_capital_SecurityPoolCapitalLifecycleDelegate_SecurityPoolCapitalLifecycleDelegate as lifecycleArtifact,
} from '../../types/contractArtifact'
import { getRepTokenAddress, getZoltarAddress } from '../../testSupport/simulator/utils/contracts/zoltar'
import { useSecurityPoolFixture } from './securityPoolFixture'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'

describe('Statoblast: production security pool module deployment', () => {
	// The fixture measures the single deployment and setup receipt against Osaka's
	// transaction cap, including every module clone it creates.
	const fixture = useSecurityPoolFixture()
	test('pool configuration preserves the twelve-word wire layout and every getter', async () => {
		const economics = { annualFeeBps: 321n, minimumPurchaseFeeAttoEth: 17n, minimumCommitmentAttoEth: 12345n, minimumOutcomeRate: 1234567890123456n, purchaseFeePeriod: 2n * 86400n, resolutionFeePeriod: 9n * 86400n }
		const origin = { collateralToken: '0xC02aaA39b223FE8D0A0e5C4F27eAD9083C756Cc2' as const, minimumReportCollateral: 123456789n, universeId: fixture.base.genesisUniverse, securityMultiplierBps: 23456n, reportPriorityFeeAttoEthPerGas: 11000000000n }
		const client = fixture.owner()
		const address = await fixture.deploySecurityPool(fixture.questionAdmissionPolicy, economics, origin)
		const pool = { abi: securityPoolArtifact.abi, address }
		const expected = [
			origin.collateralToken,
			origin.minimumReportCollateral,
			origin.universeId,
			origin.securityMultiplierBps,
			origin.reportPriorityFeeAttoEthPerGas,
			fixture.questionAdmissionPolicy,
			economics.annualFeeBps,
			economics.minimumPurchaseFeeAttoEth,
			economics.minimumCommitmentAttoEth,
			economics.minimumOutcomeRate,
			economics.purchaseFeePeriod,
			economics.resolutionFeePeriod,
		] as const
		const code = await client.getCode({ address })
		if (code === undefined) throw new Error('Pool clone runtime missing')
		expect(`0x${code.slice(2 + 45 * 2)}`).toBe(encodeAbiParameters(parseAbiParameters('address,uint256,uint248,uint256,uint256,address,uint256,uint256,uint256,uint256,uint48,uint48'), expected))
		const actual = await Promise.all([
			client.readContract({ ...pool, functionName: 'collateralToken' }),
			client.readContract({ ...pool, functionName: 'minimumReportCollateral' }),
			client.readContract({ ...pool, functionName: 'originUniverseId' }),
			client.readContract({ ...pool, functionName: 'statoblastSecurityMultiplierBps' }),
			client.readContract({ ...pool, functionName: 'initialReportPriorityFeeAttoEthPerGas' }),
			client.readContract({ ...pool, functionName: 'questionAdmissionPolicy' }),
			client.readContract({ ...pool, functionName: 'annualFeeBps' }),
			client.readContract({ ...pool, functionName: 'minimumPurchaseFeeAttoEth' }),
			client.readContract({ ...pool, functionName: 'minimumCommitmentAttoEth' }),
			client.readContract({ ...pool, functionName: 'minimumOutcomeRate' }),
			client.readContract({ ...pool, functionName: 'purchaseFeePeriod' }).then(BigInt),
			client.readContract({ ...pool, functionName: 'resolutionFeePeriod' }).then(BigInt),
		])
		expect(actual).toEqual([...expected])
	})

	test('capital clone bindings retain the exact nine-word wire layout and getters', async () => {
		const client = fixture.owner()
		const infrastructure = getInfraContractAddresses()
		const pool = { abi: securityPoolArtifact.abi, address: fixture.securityPool }
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		const rep = getRepTokenAddress(fixture.base.genesisUniverse)
		const multiplier = await client.readContract({ ...pool, functionName: 'statoblastSecurityMultiplierBps' })
		const minimum = await client.readContract({ ...pool, functionName: 'minimumCommitmentAttoEth' })
		const settlement = await client.readContract({ ...pool, functionName: 'settlement' })
		const forks = await client.readContract({ ...pool, functionName: 'forkController' })
		const expected = [fixture.base.genesisUniverse, rep, fixture.securityPool, getZoltarAddress(), multiplier, minimum, infrastructure.securityPoolCapitalLifecycleDelegate, settlement, forks] as const
		const code = await client.getCode({ address: fixture.capitalLedger })
		if (code === undefined) throw new Error('Capital clone runtime missing')
		expect(`0x${code.slice(2 + 45 * 2)}`).toBe(encodeAbiParameters(parseAbiParameters('uint248,address,address,address,uint256,uint256,address,address,address'), expected))
		const actual = await Promise.all([
			client.readContract({ ...capital, functionName: 'universeId' }),
			client.readContract({ ...capital, functionName: 'repToken' }),
			client.readContract({ ...capital, functionName: 'securityPool' }),
			client.readContract({ ...capital, functionName: 'zoltar' }),
			client.readContract({ ...capital, functionName: 'securityMultiplierBps' }),
			client.readContract({ ...capital, functionName: 'minimumCommitmentAttoEth' }),
			client.readContract({ ...capital, functionName: 'lifecycleDelegate' }),
			client.readContract({ ...capital, functionName: 'settlement' }),
			client.readContract({ ...capital, functionName: 'forkAuthority' }),
		])
		expect(actual).toEqual([...expected])
	})

	test('#1547: independent security pools share stateless delegates with isolated host state', async () => {
		const client = fixture.owner()
		const second = await fixture.deploySecurityPool()
		const firstCapital = fixture.capitalLedger
		const secondCapital = await client.readContract({ abi: securityPoolArtifact.abi, address: second, functionName: 'capitalLedger', args: [fixture.base.genesisUniverse] })
		expect(secondCapital).not.toBe(firstCapital)
		for (const functionName of ['lifecycleDelegate'] as const) {
			const first = await client.readContract({ abi: capitalArtifact.abi, address: firstCapital, functionName })
			expect(await client.readContract({ abi: capitalArtifact.abi, address: secondCapital, functionName })).toBe(first)
		}
		await fixture.deposit()
		expect(await client.readContract({ abi: capitalArtifact.abi, address: secondCapital, functionName: 'totalFreeAttoRep' })).toBe(0n)
		await fixture.deposit(200n, client, second)
		await client.writeContract({ abi: capitalArtifact.abi, address: firstCapital, functionName: 'setHealthTarget', args: [15_000n] }).then(hash => client.waitForTransactionReceipt({ hash }))
		const firstOwner = await client.readContract({ abi: capitalArtifact.abi, address: firstCapital, functionName: 'ownerAccount', args: [client.account.address] })
		const secondOwner = await client.readContract({ abi: capitalArtifact.abi, address: secondCapital, functionName: 'ownerAccount', args: [client.account.address] })
		expect(firstOwner.targetHealthFactorBps).toBe(15_000n)
		expect(secondOwner.targetHealthFactorBps).not.toBe(15_000n)
		expect(secondOwner.freeAttoRep).toBe(200n)
		const lifecycle = await client.readContract({ abi: capitalArtifact.abi, address: firstCapital, functionName: 'lifecycleDelegate' })
		await expect(client.writeContract({ abi: lifecycleArtifact.abi, address: lifecycle, functionName: 'setHealthTarget', args: [client.account.address, 15_000n] })).rejects.toThrow('Only capital delegatecall')
	})

	test('setup clones correctly bound modules of the shared implementations with runtime headroom', async () => {
		const client = fixture.owner()
		const capital = { abi: capitalArtifact.abi, address: fixture.capitalLedger }
		const settlement = await client.readContract({ abi: securityPoolArtifact.abi, address: fixture.securityPool, functionName: 'settlement' })
		const lifecycle = await client.readContract({ ...capital, functionName: 'lifecycleDelegate' })
		expect(await client.readContract({ ...capital, functionName: 'securityPool' })).toBe(fixture.securityPool)
		expect(await client.readContract({ ...capital, functionName: 'settlement' })).toBe(settlement)
		expect(await client.readContract({ abi: lifecycleArtifact.abi, address: lifecycle, functionName: 'implementation' })).toBe(lifecycle)
		const observations = []
		for (const [name, address] of [
			['capital clone', fixture.capitalLedger],
			['capital implementation', getInfraContractAddresses().securityPoolCapitalLedgerImplementation],
			['settlement clone', settlement],
			['settlement implementation', getInfraContractAddresses().securityPoolSettlementImplementation],
			['settlement book implementation', getInfraContractAddresses().securityPoolSettlementBookImplementation],
			['lifecycle', lifecycle],
		] as const) {
			const code = await client.getCode({ address })
			if (code === undefined || code === '0x') throw new Error(`Production ${name} runtime missing`)
			const runtimeBytes = (code.length - 2) / 2
			expect(runtimeBytes).toBeLessThanOrEqual(name === 'capital implementation' ? 24_576 : 24_576 - 1_024)
			observations.push({ name, address, runtimeBytes, runtimeHash: keccak256(code) })
		}
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ productionSecurityPoolModules: observations })
	})
})
