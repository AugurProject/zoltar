import type { SecurityPoolObservation } from '#monitoring/security-pool-monitor'

type ManagedExposure = Pick<SecurityPoolObservation, 'managedPrincipalAttoRep'> & {
	readonly snapshot: Pick<SecurityPoolObservation['snapshot'], 'ownerPrincipalAttoRep'>
	readonly pendingOperationReport?: Pick<NonNullable<SecurityPoolObservation['pendingOperationReport']>, 'exposureKnown' | 'sharedCredits'> | undefined
}

/** Managed exposure includes direct principal, winning auction lots and reserves for bids that may still win. */
export function totalManagedPrincipalAttoRep(observations: readonly ManagedExposure[]) {
	if (observations.some(observation => observation.pendingOperationReport?.exposureKnown === false)) return undefined
	const total = observations.reduce((sum, observation) => sum + (observation.managedPrincipalAttoRep ?? observation.snapshot.ownerPrincipalAttoRep), 0n)
	return total - duplicatedSharedCreditAttoRep(observations)
}

/** Each pool counts its sponsor's shared OpenOracle balance; the aggregate keeps only the largest count of each balance. */
function duplicatedSharedCreditAttoRep(observations: readonly ManagedExposure[]) {
	const counted = new Map<string, bigint[]>()
	for (const credit of observations.flatMap(observation => observation.pendingOperationReport?.sharedCredits ?? [])) counted.set(credit.key, [...(counted.get(credit.key) ?? []), credit.reservedRep])
	let duplicated = 0n
	for (const amounts of counted.values()) {
		const sum = amounts.reduce((total, amount) => total + amount, 0n)
		const largest = amounts.reduce((max, amount) => (amount > max ? amount : max), 0n)
		duplicated += sum - largest
	}
	return duplicated
}
