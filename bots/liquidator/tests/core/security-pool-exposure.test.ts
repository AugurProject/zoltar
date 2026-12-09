import { expect, test } from 'bun:test'
import { totalManagedPrincipalAttoRep } from '../../src/core/security-pool-exposure.ts'
import { securityPoolObservation, unit } from '../support/security-pool-observation.ts'

test('managed totals include pending auction exposure without adding direct principal twice', () => {
	const direct = securityPoolObservation()
	direct.snapshot.ownerPrincipalAttoRep = 10n * unit
	const managed = securityPoolObservation()
	managed.snapshot.ownerPrincipalAttoRep = 20n * unit
	managed.managedPrincipalAttoRep = 70n * unit
	expect(totalManagedPrincipalAttoRep([direct, managed])).toBe(80n * unit)
	managed.managedPrincipalAttoRep = 0n
	expect(totalManagedPrincipalAttoRep([direct, managed])).toBe(10n * unit)
	expect(totalManagedPrincipalAttoRep([])).toBe(0n)
})

test('a sponsor’s shared OpenOracle credit counts once across pools with pending reports', () => {
	const pool = (stakeRep: bigint, wethCreditRep: bigint, collateral: string) => ({
		snapshot: { ownerPrincipalAttoRep: 0n },
		managedPrincipalAttoRep: stakeRep + 30n * unit + wethCreditRep,
		pendingOperationReport: {
			exposureKnown: true,
			sharedCredits: [
				{ key: `oracle:owner:${collateral}`, reservedRep: wethCreditRep },
				{ key: 'oracle:owner:rep', reservedRep: 30n * unit },
			],
		},
	})
	// Both pools count the same 30 REP credit; collateral credit is shared only between pools with the same collateral token.
	expect(totalManagedPrincipalAttoRep([pool(5n * unit, 8n * unit, 'weth'), pool(7n * unit, 6n * unit, 'weth')])).toBe(12n * unit + 30n * unit + 8n * unit)
	expect(totalManagedPrincipalAttoRep([pool(5n * unit, 8n * unit, 'weth'), pool(7n * unit, 6n * unit, 'usdc')])).toBe(12n * unit + 30n * unit + 14n * unit)
})
