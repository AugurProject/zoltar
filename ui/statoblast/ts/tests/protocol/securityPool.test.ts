import { expect, test } from 'bun:test'
import { addressCloneBindings, boundCloneRuntimeCode } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { loadSecurityPoolAccount, verifyRuntimeCode } from '@zoltar/ui-statoblast-shared/protocol/securityPool.js'
import { capitalClient, fixtureInfrastructure, modules } from '../features/security-pools/capitalClient.js'
import { capitalSnapshot, owner, securityPool, capital, index } from '../features/security-pools/capitalFixture.js'
test('custody authentication and bounded accounting pin every read to one mined block', async () => {
	const fixture = capitalClient(capitalSnapshot({ questionCount: 10_000n }))
	const snapshot = await loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)
	expect(snapshot.positions).toHaveLength(1)
	// Module clones bind their links in code, so authentication reads no link getters from them.
	expect(fixture.reads.filter(read => read.name === 'capitalLedger' && read.args === undefined)).toHaveLength(0)
	expect(snapshot.questions).toHaveLength(64)
	expect(new Set(fixture.reads.map(read => read.blockNumber))).toEqual(new Set([10n]))
	expect(fixture.reads.length).toBeLessThan(87)
})
test('a spoofed module fails closed before approvals can be offered', async () => {
	const fixture = capitalClient()
	fixture.codes.set(modules.engine, '0x6000')
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('Could not verify the code or linked addresses for the payout contract.')
})
test('a capital ledger that names another lifecycle or auction delegate fails closed before approvals', async () => {
	for (const getter of ['lifecycleDelegate', 'repairAuctionDelegate']) {
		const fixture = capitalClient()
		fixture.setRead(getter, modules.engine)
		await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('The capital contract is linked to unexpected helper contracts.')
	}
})
test('each module must be the canonical clone of its shared implementation with this pool’s bindings', async () => {
	const infrastructure = fixtureInfrastructure()
	for (const [address, label, code] of [
		[capital, 'capital contract', boundCloneRuntimeCode(infrastructure.securityPoolCapitalLedgerImplementation, '0x')],
		[modules.engine, 'payout contract', boundCloneRuntimeCode(infrastructure.securityPoolReporterLedgerImplementation, '0x')],
		[modules.book, 'payout records', boundCloneRuntimeCode(infrastructure.securityPoolSettlementBookImplementation, '0x')],
		[modules.reporters, 'reporting contract', '0x6000'],
		[modules.fork, 'fork contract', '0x6000'],
	] as const) {
		const fixture = capitalClient()
		fixture.codes.set(address, code)
		await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow(`Could not verify the code or linked addresses for the ${label}.`)
	}
})
test('account authentication rejects an unrecognized repair auction implementation', async () => {
	const fixture = capitalClient()
	fixture.setRead('repairAuctionImplementation', modules.engine)
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('Could not verify the repair auction contract for this security pool.')
})
test('genuine runtime code the canonical factory did not deploy fails account authentication', async () => {
	// Runtime code and getters match a real security pool; only the factory record separates it from one built with other module deployers.
	const fixture = capitalClient()
	fixture.setRead('isSecurityPool', false)
	const codeTargets: string[] = []
	const client = fixture.client.extend(() => ({
		getCode: async (request: Parameters<typeof fixture.client.getCode>[0]) => {
			codeTargets.push(request.address)
			return await fixture.client.getCode(request)
		},
	}))
	await expect(loadSecurityPoolAccount(client, securityPool, owner, 0n)).rejects.toThrow('Could not verify how this security pool was created.')
	expect(codeTargets).toEqual([])
	expect(fixture.reads.map(read => read.name)).toEqual(['isSecurityPool'])
	expect(fixture.reads.filter(read => read.name === 'isSecurityPool').map(read => [read.args, read.blockNumber])).toEqual([[[securityPool], 10n]])
})

test.each([
	['0x', 'No contract exists at this address.'],
	['0x6000', 'This isn’t a Statoblast security pool.'],
] as const)('a direct pool link explains an unverified address with runtime code %s', async (code, message) => {
	const fixture = capitalClient()
	fixture.setRead('isSecurityPool', false)
	const client = fixture.client.extend(() => ({ getCode: async () => code }))
	await expect(loadSecurityPoolAccount(client, securityPool, owner, 0n, 0n, 0n, false, true)).rejects.toThrow(message)
})
test('a genuine capital ledger cannot nominate an unrelated fork authority', async () => {
	const fixture = capitalClient()
	fixture.setRead('forkAuthority', modules.engine)
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('The capital contract is linked to a different fork contract')
})
test('capital accounting must use the pool operations contract', async () => {
	const fixture = capitalClient()
	fixture.setRead('settlement', modules.book, capital)
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('The capital contract is linked to a different pool operations contract')
})

test('unrecognized pool operations contract code blocks security pool approval', async () => {
	const fixture = capitalClient()
	fixture.codes.set(modules.engine, '0x6000')
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('Could not verify the code or linked addresses for the payout contract.')
})
test('a fee stream that is not a fee stream bound to this capital ledger blocks security pool approval', async () => {
	const fixture = capitalClient()
	const infrastructure = fixtureInfrastructure()
	fixture.codes.set(modules.fees, boundCloneRuntimeCode(infrastructure.securityPoolCapitalFeeStreamsImplementation, addressCloneBindings(index)))
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('Could not verify the code or linked addresses for the pool fees contract.')
	fixture.codes.set(modules.fees, boundCloneRuntimeCode(infrastructure.securityPoolCommitmentIndexImplementation, addressCloneBindings(capital)))
	await expect(loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)).rejects.toThrow('Could not verify the code or linked addresses for the pool fees contract.')
})
test('runtime masking requires repeated immutable instances to agree', () => {
	const refs = {
		'1': [
			{ start: 1, length: 1 },
			{ start: 3, length: 1 },
		],
	}
	expect(() => verifyRuntimeCode('0x60aa60aa', '0x60006000', refs, 'module')).not.toThrow()
	expect(() => verifyRuntimeCode('0x60aa60bb', '0x60006000', refs, 'module')).toThrow('The module has unexpected settings.')
	expect(() => verifyRuntimeCode('0x61aa60aa', '0x60006000', refs, 'module')).toThrow('Could not verify the module code.')
})

test('claimable earnings include what the next checkpoint credits, read at the snapshot block', async () => {
	const fixture = capitalClient(capitalSnapshot())
	const credited = await loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)
	const position = credited.positions[0]
	if (position === undefined) throw new Error('Missing position')
	fixture.setRead('checkpoint', undefined)
	fixture.setRead('ownerAccount', { ...credited.ownerAccount, feesAttoEth: credited.ownerAccount.feesAttoEth + 5n })
	fixture.setRead('accountOf', { owner, batch: position.batch, rep: position.rep, commitment: position.commitment, maxHealthyPrice: position.maxHealthyPrice, releasedRep: position.releasedRep, ethFees: position.feesAttoEth + 2n, remainingCommitment: position.remainingCommitment })
	fixture.setRead('ownerAccount', credited.ownerAccount, capital)
	fixture.setRead('accountOf', { owner, batch: position.batch, rep: position.rep, commitment: position.commitment, maxHealthyPrice: position.maxHealthyPrice, releasedRep: position.releasedRep, ethFees: position.feesAttoEth, remainingCommitment: position.remainingCommitment }, index)
	const snapshot = await loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)
	expect(snapshot.ownerAccount).toEqual(credited.ownerAccount)
	expect(snapshot.accruedFeesAttoEth).toBe(credited.accruedFeesAttoEth)
	expect(snapshot.claimableEarnings).toEqual({ attoEth: credited.accruedFeesAttoEth + 7n })
	expect(new Set(fixture.multicallBlocks)).toEqual(new Set([snapshot.blockNumber]))
})

test('a failed earnings preview falls back to the credited amounts instead of hiding the account', async () => {
	const fixture = capitalClient(capitalSnapshot())
	const snapshot = await loadSecurityPoolAccount(fixture.client, securityPool, owner, 0n)
	expect(snapshot.claimableEarnings).toBeUndefined()
	expect(snapshot.positions).toHaveLength(1)
})
