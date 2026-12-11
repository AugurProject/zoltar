import { concatHex, encodeAbiParameters, getAddress, parseAbiParameters, toHex, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'

export function boundCloneRuntimeCode(implementation: Address, bindings: Hex): Hex {
	return `0x363d3d373d3d3d363d73${implementation.slice(2)}5af43d82803e903d91602b57fd5bf3${bindings.slice(2)}`
}

/** Init code of an EIP-1167 clone of `implementation` with `bindings` appended, as `SecurityPoolBoundClones.initCode` builds it. */
export function boundCloneInitCode(implementation: Address, bindings: Hex): Hex {
	const runtime = boundCloneRuntimeCode(implementation, bindings)
	return concatHex(['0x3d61', toHex((runtime.length - 2) / 2, { size: 2 }), '0x80600b3d3981f3', runtime])
}

/** Verify the complete EIP-1167 runtime and immutable bindings. The caller authenticates the implementation. */
export function verifyBoundCloneCode(code: Hex | undefined, expected: Hex, label: string) {
	if (code?.toLowerCase() !== expected.toLowerCase()) throw new Error(`Could not verify the code or linked addresses for the ${label}.`)
}

/** Verify a clone of `implementation` that binds `bindingWords` ABI words, whatever their values. */
export function verifyBoundCloneOf(code: Hex | undefined, implementation: Address, bindingWords: number, label: string) {
	if (code === undefined || code.length !== 92 + bindingWords * 64) throw new Error(`Could not verify the code or linked addresses for the ${label}.`)
	verifyBoundCloneCode(code, boundCloneRuntimeCode(implementation, `0x${code.slice(92)}`), label)
}

/** Extract the implementation from a verified forwarder. Authenticate its runtime separately. */
export function boundCloneImplementation(code: Hex | undefined, bindings: Hex, label: string): Address {
	if (code === undefined || code.length < 92) throw new Error(`Could not verify the code or linked addresses for the ${label}.`)
	const implementation = getAddress(`0x${code.slice(22, 62)}`)
	verifyBoundCloneCode(code, boundCloneRuntimeCode(implementation, bindings), label)
	return implementation
}

/** Bindings of a module clone bound to one address, such as a capital ledger's commitment index and fee streams. */
export function addressCloneBindings(binding: Address): Hex {
	return encodeAbiParameters(parseAbiParameters('address'), [binding])
}

/** Bindings of a security pool capital ledger clone, as `SecurityPool` appends them. */
export function capitalCloneBindings(capital: { universeId: bigint; repToken: Address; securityPool: Address; zoltar: Address; securityMultiplierBps: bigint; minimumCommitmentAttoEth: bigint; lifecycleDelegate: Address; repairAuctionDelegate: Address; settlementAuthority: Address; forkAuthority: Address }): Hex {
	return encodeAbiParameters(parseAbiParameters('uint248, address, address, address, uint256, uint256, address, address, address, address'), [
		capital.universeId,
		capital.repToken,
		capital.securityPool,
		capital.zoltar,
		capital.securityMultiplierBps,
		capital.minimumCommitmentAttoEth,
		capital.lifecycleDelegate,
		capital.repairAuctionDelegate,
		capital.settlementAuthority,
		capital.forkAuthority,
	])
}

/** Bindings of a capital ledger's fee streams clone: the ledger and the security pool's purchase- and resolution-fee periods. */
export function feeStreamsCloneBindings(streams: { capitalLedger: Address; purchaseFeePeriod: number | bigint; resolutionFeePeriod: number | bigint }): Hex {
	return encodeAbiParameters(parseAbiParameters('address, uint48, uint48'), [streams.capitalLedger, streams.purchaseFeePeriod, streams.resolutionFeePeriod])
}

/** The repair auction's REP price grid for a security multiplier: `multiplier / gcd(multiplier, 10_000)`. */
function repairRepGrid(securityMultiplierBps: bigint): bigint {
	let a = securityMultiplierBps
	let b = 10_000n
	while (b !== 0n) [a, b] = [b, a % b]
	return securityMultiplierBps / a
}

/** Bindings of a branch repair auction clone, as the fork coordinator appends them; the REP grid follows from the multiplier. */
export function repairAuctionCloneBindings(auction: { forkAuthority: Address; securityPool: Address; universeId: bigint; closesAt: bigint; inventoryAttoRep: bigint; shortfallAttoEth: bigint; capitalLedger: Address; collateralToken: Address; minimumCommitmentAttoEth: bigint; securityMultiplierBps: bigint }): Hex {
	return encodeAbiParameters(parseAbiParameters('address, address, uint248, uint256, uint256, uint256, address, address, uint256, uint256, uint256'), [
		auction.forkAuthority,
		auction.securityPool,
		auction.universeId,
		auction.closesAt,
		auction.inventoryAttoRep,
		auction.shortfallAttoEth,
		auction.capitalLedger,
		auction.collateralToken,
		auction.minimumCommitmentAttoEth,
		auction.securityMultiplierBps,
		repairRepGrid(auction.securityMultiplierBps),
	])
}
