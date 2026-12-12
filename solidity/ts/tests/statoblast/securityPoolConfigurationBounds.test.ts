import { describe, expect, test } from 'bun:test'
import { concatHex, toHex, encodeAbiParameters, parseAbiParameters } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_securityPool_SecurityPool_SecurityPool as poolArtifact, statoblast_factories_SecurityPoolFactory_SecurityPoolFactory as factoryArtifact, statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact } from '../../types/contractArtifact'
import { getInfraContractAddresses } from '../../testSupport/simulator/utils/contracts/deployStatoblast'
import { useSecurityPoolFixture, securityPoolEconomics } from './securityPoolFixture'

const inputs = parseAbiParameters('address,uint256,uint248,uint256,uint256,address,uint256,uint256,uint256,uint256,uint48,uint48')
const max128 = (1n << 128n) - 1n
const maxRep = 11_000_000n * 10n ** 18n

describe('security pool absolute configuration bounds', () => {
	const f = useSecurityPoolFixture()
	const deploy = async (changes: { floor?: bigint; multiplier?: bigint; commitment?: bigint; fee?: bigint }) => {
		const client = f.owner()
		const policy = await client.readContract({ abi: poolArtifact.abi, address: f.securityPool, functionName: 'questionAdmissionPolicy' })
		const collateral = await client.readContract({ abi: poolArtifact.abi, address: f.securityPool, functionName: 'collateralToken' })
		const e = securityPoolEconomics
		const configuration = encodeAbiParameters(inputs, [
			collateral,
			changes.floor ?? 10n ** 16n,
			f.base.genesisUniverse,
			changes.multiplier ?? 20_000n,
			10_000_000_000n,

			policy,
			e.annualFeeBps,
			changes.fee ?? e.minimumPurchaseFeeAttoEth,
			changes.commitment ?? e.minimumCommitmentAttoEth,
			e.minimumOutcomeRate,
			e.purchaseFeePeriod,
			e.resolutionFeePeriod,
		])
		return client.simulateContract({ abi: factoryArtifact.abi, address: getInfraContractAddresses().securityPoolFactory, functionName: 'deploySecurityPool', args: [configuration] })
	}
	test('factory retains exact length checks and rejects noncanonical typed words', async () => {
		const client = f.owner()
		const code = await client.getCode({ address: f.securityPool })
		if (code === undefined) throw new Error('Pool clone runtime missing')
		const bindings = code.slice(2 + 45 * 2)
		const words = Array.from({ length: 12 }, (_, index) => BigInt(`0x${bindings.slice(index * 64, (index + 1) * 64)}`))
		const encodeWords = (values: bigint[]) => concatHex(values.map(value => toHex(value, { size: 32 })))
		const simulate = (values: bigint[]) => client.simulateContract({ abi: factoryArtifact.abi, address: getInfraContractAddresses().securityPoolFactory, functionName: 'deploySecurityPool', args: [encodeWords(values)] })
		await expect(simulate(words)).resolves.toBeDefined()
		for (const values of [words.slice(0, 11), [...words, 0n]]) await expect(simulate(values)).rejects.toThrow('Security pool configuration length invalid')
		for (const [index, bits] of [
			[0, 160],
			[2, 248],
			[5, 160],
			[10, 48],
			[11, 48],
		] as const) {
			const invalid = [...words]
			invalid[index] = 1n << BigInt(bits)
			await expect(simulate(invalid)).rejects.toThrow()
		}
	})

	test('#1725 rejects an immutable fee exceeding an empty stream capacity', async () => {
		await expect(deploy({ fee: max128 + 1n })).rejects.toThrow('Minimum purchase fee exceeds fee stream capacity')
		await expect(deploy({ fee: max128 })).resolves.toBeDefined()
	})
	test('#1625 enforces the configured report halt range at deployment', async () => {
		await expect(deploy({ floor: max128 / 10n + 1n })).rejects.toThrow('Invalid report collateral floor')
		await expect(deploy({ floor: max128 / 10n })).resolves.toBeDefined()
	})
	test('#1647 rejects impossible commitments and REP grids', async () => {
		for (const multiplier of [maxRep * 10_000n + 1n, maxRep + 1n]) await expect(deploy({ multiplier })).rejects.toThrow('REP supply')
		await expect(deploy({ multiplier: maxRep * 10_000n })).resolves.toBeDefined()
		const maximum = 100n * (max128 - 10n ** 16n)
		await expect(deploy({ commitment: maximum + 1n })).rejects.toThrow('Minimum commitment exceeds report exposure')
		await expect(deploy({ commitment: maximum })).resolves.toBeDefined()
	})
	// The pool constructor rejects any module, including the lifecycle delegate, without code (securityPool.test.ts);
	// every capital ledger clone then binds exactly the pinned lifecycle delegate.
	test('#1626 capital ledgers bind the pinned lifecycle delegate', async () => {
		const infrastructure = getInfraContractAddresses()
		const expected = { lifecycleDelegate: infrastructure.securityPoolCapitalLifecycleDelegate }
		for (const name of ['lifecycleDelegate'] as const) {
			const delegate = await f.owner().readContract({ abi: capitalArtifact.abi, address: f.capitalLedger, functionName: name })
			expect(delegate).toBe(expected[name])
			expect((await f.owner().getCode({ address: delegate })) ?? '0x').not.toBe('0x')
		}
	})
})
