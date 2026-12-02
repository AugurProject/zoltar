import { beforeAll, describe, expect, test } from 'bun:test'
import type { Address } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex as artifact, test_statoblast_CommitmentIndexHarness_CommitmentIndexHarness as harnessArtifact, test_statoblast_CommitmentIndexHarness_InspectableCommitmentIndex as inspectableArtifact } from '../../types/contractArtifact'
import { useIsolatedAnvilNode } from '../../testSupport/simulator/useIsolatedAnvilNode'
import { createWriteClient, writeContractAndWait, type WriteClient } from '../../testSupport/simulator/utils/clients'
import { TEST_ADDRESSES } from '../../testSupport/simulator/utils/constants'
import { addressString } from '../../testSupport/simulator/utils/bigint'
import { setupTestAccounts } from '../../testSupport/simulator/utils/utilities'
import { deployCommitmentIndexHarness } from './securityPoolCommitmentIndexHarness'

const owner = (id: number) => addressString(BigInt(id) + 0x1000n)

describe('Statoblast: exact shared commitment and retirement index', () => {
	const { getAnvilWindowEthereum, setBaselineSnapshot } = useIsolatedAnvilNode()
	let client: WriteClient
	let address: Address
	let harness: Address
	const account = (id: bigint) => client.readContract({ abi: artifact.abi, address, functionName: 'accountOf', args: [id] })
	const eligible = (price: bigint) => client.readContract({ abi: artifact.abi, address, functionName: 'eligibleCommitment', args: [price] })
	const totals = async () => [...(await client.readContract({ abi: artifact.abi, address, functionName: 'totals' }))]
	const validate = () => client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'validateAll' })
	const create = async (rep: bigint, commitment: bigint, price: bigint, holder = owner(1)) => {
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'create', args: [holder, rep, commitment, price] }))
		return client.readContract({ abi: artifact.abi, address, functionName: 'lastPositionId' })
	}
	const replace = (id: bigint, rep: bigint, commitment: bigint, price: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'replace', args: [id, rep, commitment, price] }))
	const request = (id: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'request', args: [id] }))
	const requestPartial = (id: bigint, remainingCommitment: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'requestPartial', args: [id, remainingCommitment] }))
	const observe = (price: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'observeHealthy', args: [price] }))
	const healthEpoch = (id: bigint) => client.readContract({ abi: artifact.abi, address, functionName: 'healthEpoch', args: [id] })
	const liquidationStarted = async (id: bigint) => BigInt(await client.readContract({ abi: artifact.abi, address, functionName: 'liquidationStarted', args: [id] }))
	const credit = (price: bigint, eth: bigint, rep: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'credit', args: [price, eth, rep] }))
	// Simulate each owner's independent claim in this accounting-only harness.
	// The custody-ledger tests separately enforce real owner authorization.
	const retire = async (price: bigint, demand: bigint) => {
		const count = await client.readContract({ abi: artifact.abi, address, functionName: 'lastPositionId' })
		const pending = []
		for (let id = 1n; id <= count; id++) {
			const position = await account(id)
			if (position.batch !== 0n && position.commitment !== 0n) pending.push({ id, order: await client.readContract({ abi: artifact.abi, address, functionName: 'retirementOrder', args: [id] }) })
		}
		pending.sort((a, b) => {
			if (a.order < b.order) return -1
			return a.order > b.order ? 1 : 0
		})
		let hash
		for (const entry of pending) {
			const preview = await client.readContract({ abi: artifact.abi, address, functionName: 'previewRetirement', args: [entry.id, price, demand] })
			if (preview.status === 5n) hash = await retirePosition(entry.id, price, demand)
		}
		if (hash !== undefined) return hash
		const first = pending[0]
		return first === undefined ? writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'retire', args: [price, demand] })) : retirePosition(first.id, price, demand)
	}
	const retirePosition = (id: bigint, price: bigint, demand: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'retirePosition', args: [id, price, demand] }))
	const claim = (id: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'claim', args: [id] }))
	const split = async (id: bigint, rep: bigint, commitment: bigint, oldPrice: bigint, newPrice: bigint) => {
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'split', args: [id, owner(2), rep, commitment, oldPrice, newPrice] }))
		return client.readContract({ abi: artifact.abi, address, functionName: 'lastPositionId' })
	}
	beforeAll(async () => {
		const ethereum = getAnvilWindowEthereum()
		await setupTestAccounts(ethereum)
		client = createWriteClient(ethereum, TEST_ADDRESSES[0])
		const deployment = await deployCommitmentIndexHarness(client)
		harness = deployment.harness
		address = deployment.index
		await setBaselineSnapshot()
	})

	test('exact boundary prices, identical thresholds and full-width keys select only healthy commitments', async () => {
		const maximum = 2n ** 256n - 1n
		await create(5n, 5n, 0n)
		await create(11n, 11n, 10n)
		await create(17n, 17n, 10n)
		await create(23n, 23n, maximum)
		expect(await totals()).toEqual([56n, 56n])
		expect(await eligible(0n)).toBe(56n)
		expect(await eligible(1n)).toBe(51n)
		expect(await eligible(10n)).toBe(51n)
		expect(await eligible(11n)).toBe(23n)
		expect(await eligible(maximum)).toBe(23n)
		await replace(2n, 11n, 11n, maximum)
		await replace(3n, 0n, 0n, 0n)
		expect(await eligible(10n)).toBe(34n)
		expect(await eligible(maximum)).toBe(34n)
		expect(await totals()).toEqual([39n, 39n])
	})

	test('historical dual-token fees never enter new positions or move to takeover receivers', async () => {
		await create(100n, 10n, 20n)
		await create(200n, 20n, 10n)
		await credit(15n, 70n, 110n)
		await create(400n, 40n, 20n)
		await credit(15n, 150n, 250n)
		expect(await account(1n)).toMatchObject({ ethFees: 100n, repFees: 160n })
		expect(await account(2n)).toMatchObject({ ethFees: 0n, repFees: 0n })
		expect(await account(3n)).toMatchObject({ ethFees: 120n, repFees: 200n })
		const receiver = await split(1n, 50n, 5n, 20n, 20n)
		expect(await account(1n)).toMatchObject({ rep: 50n, commitment: 5n, ethFees: 100n, repFees: 160n })
		expect(await account(receiver)).toMatchObject({ rep: 50n, commitment: 5n, ethFees: 0n, repFees: 0n })
		await credit(15n, 100n, 50n)
		expect(await account(1n)).toMatchObject({ ethFees: 110n, repFees: 165n })
		expect(await account(receiver)).toMatchObject({ ethFees: 10n, repFees: 5n })
		await claim(1n)
		expect(await account(1n)).toMatchObject({ rep: 50n, commitment: 5n, ethFees: 0n, repFees: 0n })
		await claim(1n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidEthFees', args: [1n] })).toBe(110n)
	})

	test('owner claims retain deferred fees and release only fully reserved healthy reductions, retains deferred fees and releases only healthy spare capacity', async () => {
		await create(100n, 10n, 30n)
		await create(200n, 20n, 20n)
		await create(300n, 30n, 5n)
		for (const id of [1n, 2n, 3n]) await request(id)
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [10n] })).toBe(0n)
		expect(await eligible(10n)).toBe(30n)
		await credit(0n, 120n, 180n)
		await retire(10n, 25n)
		expect(await totals()).toEqual([600n, 60n])
		expect(await eligible(10n)).toBe(30n)
		expect(await account(1n)).toMatchObject({ rep: 100n, commitment: 10n, releasedRep: 0n, ethFees: 20n, repFees: 30n })
		await validate()
		await retire(10n, 26n)
		expect(await totals()).toEqual([600n, 60n])
		await retire(10n, 0n)
		expect(await totals()).toEqual([0n, 0n])
		let rep = 0n
		let eth = 0n
		let repFees = 0n
		for (const id of [3n, 1n, 2n]) {
			const before = await account(id)
			expect(before.commitment).toBe(0n)
			rep += before.releasedRep
			eth += before.ethFees
			repFees += before.repFees
			await claim(id)
			expect(await account(id)).toMatchObject({ releasedRep: 0n, ethFees: 0n, repFees: 0n })
		}
		expect([rep, eth, repFees]).toEqual([600n, 120n, 180n])
	})

	test('partial owner retirement retains all collateral until its remaining commitment is closed', async () => {
		const id = await create(99n, 9n, 11n)
		await requestPartial(id, 5n)
		await credit(11n, 9n, 18n)
		await retire(11n, 5n)
		expect(await account(id)).toMatchObject({ rep: 99n, commitment: 5n, releasedRep: 0n, ethFees: 9n, repFees: 18n })
		expect(await totals()).toEqual([99n, 5n])
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'releasedRep' })).toBe(0n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'boundaryPositionId' })).toBe(id)
		// The ledger rekeys just this boundary owner after its commitment falls.
		await replace(id, 99n, 5n, 19n)
		expect(await eligible(19n)).toBe(5n)
		expect(await eligible(20n)).toBe(0n)
		await credit(19n, 10n, 15n)
		await claim(id)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidRep', args: [id] })).toBe(0n)
		await request(id)
		await retire(19n, 0n)
		expect(await account(id)).toMatchObject({ rep: 0n, commitment: 0n, releasedRep: 99n })
		await claim(id)
		await claim(id)
		expect(await totals()).toEqual([0n, 0n])
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidRep', args: [id] })).toBe(99n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidEthFees', args: [id] })).toBe(19n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidRepFees', args: [id] })).toBe(33n)
		await validate()
	})

	test('targeted retirement stops at the requested commitment and restores its retained backing to active capacity', async () => {
		const id = await create(100n, 10n, 20n)
		await credit(20n, 10n, 20n)
		await requestPartial(id, 6n)
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [20n] })).toBe(6n)
		await retire(20n, 8n)
		expect(await account(id)).toMatchObject({ rep: 100n, commitment: 10n, ethFees: 10n, repFees: 20n })
		expect((await account(id)).batch).not.toBe(0n)
		await retire(20n, 0n)
		expect(await account(id)).toMatchObject({ rep: 100n, commitment: 6n, batch: 0n, releasedRep: 0n })
		await retire(20n, 0n)
		expect(await totals()).toEqual([100n, 6n])
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [20n] })).toBe(6n)
		await credit(20n, 6n, 12n)
		expect(await account(id)).toMatchObject({ ethFees: 16n, repFees: 32n })
		await validate()
	})

	test('individual claims preserve fees and residual commitments across older and newer cohorts', async () => {
		await create(100n, 10n, 100n)
		await create(200n, 20n, 80n)
		await create(300n, 30n, 60n)
		await create(400n, 40n, 5n)
		await request(1n)
		await requestPartial(2n, 12n)
		await requestPartial(3n, 10n)
		await request(4n)
		await credit(0n, 100n, 200n)
		await retirePosition(1n, 10n, 0n)
		await retirePosition(2n, 10n, 0n)
		expect(await account(1n)).toMatchObject({ commitment: 0n, releasedRep: 100n, ethFees: 10n, repFees: 20n })
		expect(await account(2n)).toMatchObject({ batch: 0n, commitment: 12n, rep: 200n, ethFees: 20n, repFees: 40n })
		expect(await account(3n)).toMatchObject({ commitment: 30n, rep: 300n })
		expect(await account(4n)).toMatchObject({ commitment: 40n, rep: 400n })
		await validate()
		await create(100n, 10n, 1_000n)
		await request(5n)
		const newerBatch = (await account(5n)).batch
		expect(newerBatch).not.toBe((await account(3n)).batch)
		await retirePosition(3n, 10n, 0n)
		expect(await account(3n)).toMatchObject({ batch: 0n, commitment: 10n, rep: 300n, ethFees: 30n, repFees: 60n })
		expect(await account(5n)).toMatchObject({ batch: newerBatch, commitment: 10n })
		await validate()
		await retirePosition(4n, 10n, 0n)
		await retirePosition(5n, 10n, 0n)
		expect(await account(4n)).toMatchObject({ commitment: 0n, releasedRep: 400n, ethFees: 40n, repFees: 80n })
		expect(await account(5n)).toMatchObject({ commitment: 0n, releasedRep: 100n })
		expect(await totals()).toEqual([500n, 22n])
		await credit(10n, 22n, 44n)
		expect(await account(2n)).toMatchObject({ ethFees: 32n, repFees: 64n })
		expect(await account(3n)).toMatchObject({ ethFees: 40n, repFees: 80n })
		await validate()
	})

	test('an unhealthy partial frontier can retire without consuming any healthy backing', async () => {
		await create(100n, 10n, 20n)
		await create(100n, 10n, 5n)
		await requestPartial(2n, 4n)
		await retire(10n, 10n)
		expect(await account(2n)).toMatchObject({ batch: 0n, commitment: 4n, rep: 100n, releasedRep: 0n })
		expect(await eligible(10n)).toBe(10n)
		expect(await totals()).toEqual([200n, 14n])
		await validate()
	})

	test('partial request validation never leaves a retirement frontier on active backing', async () => {
		const id = await create(100n, 10n, 20n)
		await expect(requestPartial(id, 10n)).rejects.toThrow('Retirement must reduce commitment')
		await expect(requestPartial(id, 11n)).rejects.toThrow('Retirement must reduce commitment')
		await requestPartial(id, 6n)
		expect(await account(id)).toMatchObject({ remainingCommitment: 6n })
		await expect(requestPartial(id, 4n)).rejects.toThrow('Position is not active')
		await retire(20n, 0n)
		expect(await account(id)).toMatchObject({ batch: 0n, commitment: 6n, remainingCommitment: 0n })
		expect(await totals()).toEqual([100n, 6n])
		await requestPartial(id, 4n)
		await retire(20n, 0n)
		expect(await account(id)).toMatchObject({ batch: 0n, commitment: 4n, remainingCommitment: 0n })
		await validate()
	})

	test('partial requests enforce the configured minimum on both reduction and residual while allowing complete dust exits', async () => {
		const first = await create(100n, 10n, 20n)
		const requestWithMinimum = (id: bigint, remaining: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'requestWithMinimum', args: [id, remaining, 2n] }))
		await expect(requestWithMinimum(first, 9n)).rejects.toThrow('Retirement below economic minimum')
		await expect(requestWithMinimum(first, 1n)).rejects.toThrow('Retirement below economic minimum')
		await requestWithMinimum(first, 2n)
		await retire(20n, 0n)
		expect(await account(first)).toMatchObject({ batch: 0n, commitment: 2n, remainingCommitment: 0n })
		const dust = await create(10n, 1n, 20n)
		await requestWithMinimum(dust, 0n)
		await retire(20n, 0n)
		expect(await account(dust)).toMatchObject({ commitment: 0n, releasedRep: 10n })
		await validate()
	})

	test('forced commitment reductions reactivate a partial position only after its residual goal is reached', async () => {
		const id = await create(100n, 10n, 20n)
		await requestPartial(id, 6n)
		await retire(20n, 10n)
		const batch = (await account(id)).batch
		await replace(id, 100n, 8n, 25n)
		expect(await account(id)).toMatchObject({ batch, commitment: 8n, remainingCommitment: 6n })
		await replace(id, 100n, 5n, 40n)
		expect(await account(id)).toMatchObject({ batch: 0n, commitment: 5n, remainingCommitment: 0n })
		await retire(20n, 0n)
		expect(await totals()).toEqual([100n, 5n])
		await validate()
	})

	test('takeover merges transfer queued exits first and conserve both residual goals and old fees', async () => {
		await create(100n, 10n, 20n)
		await create(100n, 10n, 20n, owner(2))
		await credit(20n, 200n, 400n)
		await requestPartial(1n, 6n)
		await requestPartial(2n, 7n)
		await retire(20n, 20n)
		const batch = (await account(1n)).batch
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'transferTo', args: [1n, 2n, 50n, 5n, 20n, 20n] }))
		expect(await account(1n)).toMatchObject({ batch: 0n, rep: 50n, commitment: 5n, remainingCommitment: 0n, ethFees: 100n, repFees: 200n })
		expect(await account(2n)).toMatchObject({ batch, rep: 150n, commitment: 15n, remainingCommitment: 8n, ethFees: 100n, repFees: 200n })
		expect(await totals()).toEqual([200n, 20n])
		await retire(20n, 0n)
		expect(await account(2n)).toMatchObject({ batch: 0n, rep: 150n, commitment: 8n, remainingCommitment: 0n })
		expect(await totals()).toEqual([200n, 13n])
		await credit(20n, 13n, 26n)
		expect(await account(1n)).toMatchObject({ ethFees: 105n, repFees: 210n })
		expect(await account(2n)).toMatchObject({ ethFees: 108n, repFees: 216n })
		await validate()
	})

	test('takeover splits preserve inherited residual dust and the source cohort without enlarging its exit request', async () => {
		const source = await create(100n, 10n, 20n)
		await credit(20n, 100n, 200n)
		await requestPartial(source, 6n)
		await retire(20n, 10n)
		const batch = (await account(source)).batch
		const fullExit = await split(source, 20n, 2n, 20n, 20n)
		expect(await account(source)).toMatchObject({ batch, commitment: 8n, remainingCommitment: 6n })
		expect(await account(fullExit)).toMatchObject({ batch, commitment: 2n, remainingCommitment: 0n })
		const partialExit = await split(source, 30n, 3n, 20n, 20n)
		expect(await account(source)).toMatchObject({ batch: 0n, commitment: 5n, remainingCommitment: 0n, ethFees: 100n, repFees: 200n })
		expect(await account(partialExit)).toMatchObject({ batch, commitment: 3n, remainingCommitment: 1n, ethFees: 0n, repFees: 0n })
		await retirePosition(partialExit, 20n, 0n)
		expect(await account(partialExit)).toMatchObject({ batch: 0n, commitment: 1n, remainingCommitment: 0n })
		expect(await account(fullExit)).toMatchObject({ batch, commitment: 2n })
		await retirePosition(fullExit, 20n, 0n)
		expect(await account(fullExit)).toMatchObject({ commitment: 0n, releasedRep: 20n })
		expect(await totals()).toEqual([80n, 6n])
		await validate()
	})

	test.each([64n, 512n])('servicing %s partial requests changes one boundary with bounded gas', async count => {
		for (let i = 0n; i < count; i += 8n) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'createPartial', args: [8n, 100n, 20n, 10n, 10n] }))
		await credit(10n, count * 20n, count * 40n)
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [10n] })).toBe(count * 10n)
		const hash = await retirePosition(count, 10n, 0n)
		const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
		expect(gas).toBeLessThan(1_500_000n)
		expect(await totals()).toEqual([count * 100n, count * 20n - 10n])
		expect(await account(count)).toMatchObject({ batch: 0n, commitment: 10n, rep: 100n, remainingCommitment: 0n, ethFees: 20n, repFees: 40n })
		expect(await account(count - 1n)).toMatchObject({ commitment: 20n, remainingCommitment: 10n, ethFees: 20n, repFees: 40n })
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [10n] })).toBe(count * 10n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'releasedRep' })).toBe(0n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'boundaryPositionId' })).toBe(count)
		await validate()
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ partialOwners: count, partialServiceGas: gas })
	})

	test.each([64n, 512n])('a targeted exit completes without processing %s earlier partial requests when their reductions remain reserved', async count => {
		for (let i = 0n; i < count; i += 8n) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'createPartial', args: [8n, 100n, 20n, 10n, 10n] }))
		await retire(10n, count * 20n)
		const target = await create(100n, 20n, 20n)
		await request(target)
		await credit(0n, (count + 1n) * 20n, (count + 1n) * 40n)
		const hash = await retirePosition(target, 10n, count * 10n)
		expect(await account(target)).toMatchObject({ commitment: 0n, releasedRep: 100n, ethFees: 20n, repFees: 40n })
		expect(await account(count)).toMatchObject({ commitment: 20n, remainingCommitment: 10n })
		expect(await totals()).toEqual([count * 100n, count * 20n])
		const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
		expect(gas).toBeLessThan(750_000n)
		await claim(target)
		await claim(target)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidRep', args: [target] })).toBe(100n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidEthFees', args: [target] })).toBe(20n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidRepFees', args: [target] })).toBe(40n)
		await validate()
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ targetedPartialPredecessors: count, targetedServiceGas: gas })
	})

	test('targeted service reserves earlier same-cohort exits and completes a residual goal only in full', async () => {
		await create(50n, 5n, 30n)
		await create(100n, 10n, 20n)
		await create(50n, 5n, 10n)
		await request(1n)
		await requestPartial(2n, 6n)
		await request(3n)
		await credit(0n, 20n, 40n)
		await retirePosition(2n, 5n, 12n)
		expect(await account(2n)).toMatchObject({ commitment: 10n, remainingCommitment: 6n })
		await retirePosition(2n, 5n, 11n)
		expect(await account(2n)).toMatchObject({ batch: 0n, commitment: 6n, rep: 100n, remainingCommitment: 0n, ethFees: 10n, repFees: 20n })
		expect(await account(1n)).toMatchObject({ commitment: 5n, rep: 50n })
		expect(await account(3n)).toMatchObject({ commitment: 5n, rep: 50n })
		expect(await totals()).toEqual([200n, 16n])
		await retire(5n, 11n)
		expect(await account(1n)).toMatchObject({ commitment: 0n, releasedRep: 50n })
		expect(await account(3n)).toMatchObject({ commitment: 5n })
		await validate()
	})

	test('repeated targeted calls cannot gain priority by partially reducing and rekeying a later request', async () => {
		await create(20n, 10n, 2_000n)
		await create(19n, 10n, 1_900n)
		await requestPartial(1n, 2n)
		await request(2n)
		for (let attempt = 0; attempt < 3; attempt++) {
			await retirePosition(2n, 1_000n, 8n)
			expect(await account(1n)).toMatchObject({ commitment: 10n, remainingCommitment: 2n })
			expect(await account(2n)).toMatchObject({ commitment: 10n, maxHealthyPrice: 1_900n })
		}
		await retire(1_000n, 8n)
		expect(await account(1n)).toMatchObject({ batch: 0n, commitment: 2n, remainingCommitment: 0n })
		await retirePosition(2n, 1_000n, 8n)
		expect(await account(2n)).toMatchObject({ commitment: 10n })
		await retire(1_000n, 8n)
		expect(await account(2n)).toMatchObject({ commitment: 10n })
		await retirePosition(2n, 1_000n, 2n)
		expect(await account(2n)).toMatchObject({ commitment: 0n, releasedRep: 19n })
		expect(await totals()).toEqual([20n, 2n])
		await validate()
	})

	test('an unhealthy targeted residual finishes only when earlier healthy reductions remain fully reserved', async () => {
		await create(50n, 5n, 30n)
		await create(100n, 10n, 20n)
		await create(100n, 10n, 5n)
		await request(2n)
		await requestPartial(3n, 4n)
		await retirePosition(3n, 10n, 7n)
		expect(await account(3n)).toMatchObject({ commitment: 10n, remainingCommitment: 4n })
		await retirePosition(3n, 10n, 5n)
		expect(await account(3n)).toMatchObject({ batch: 0n, commitment: 4n, rep: 100n, remainingCommitment: 0n, releasedRep: 0n })
		expect(await account(2n)).toMatchObject({ commitment: 10n })
		expect(await eligible(10n)).toBe(15n)
		await retire(10n, 5n)
		expect(await account(2n)).toMatchObject({ commitment: 0n, releasedRep: 100n })
		expect(await totals()).toEqual([150n, 9n])
		await validate()
	})

	test('targeted service leaves active positions and underfunded demand untouched', async () => {
		const id = await create(100n, 10n, 20n)
		await retirePosition(id, 20n, 0n)
		expect(await account(id)).toMatchObject({ batch: 0n, commitment: 10n, rep: 100n, remainingCommitment: 0n, releasedRep: 0n })
		await requestPartial(id, 6n)
		await retirePosition(id, 20n, 11n)
		expect(await account(id)).toMatchObject({ commitment: 10n, remainingCommitment: 6n })
		await retirePosition(id, 20n, 6n)
		expect(await account(id)).toMatchObject({ batch: 0n, commitment: 6n, remainingCommitment: 0n })
		await retirePosition(id, 20n, 0n)
		expect(await account(id)).toMatchObject({ batch: 0n, commitment: 6n, remainingCommitment: 0n })
		await validate()
	})

	test('new-demand capacity includes healthy retained commitments from both cohorts without borrowing their queued reductions', async () => {
		await create(50n, 5n, 15n)
		await create(100n, 10n, 10n)
		await create(200n, 20n, 20n)
		await create(300n, 30n, 30n)
		await requestPartial(2n, 3n)
		await requestPartial(3n, 7n)
		await request(4n)
		await retire(0n, 65n)
		await create(400n, 40n, 40n)
		await requestPartial(5n, 11n)
		expect((await account(5n)).batch).not.toBe((await account(2n)).batch)
		for (const [price, expected] of [
			[0n, 26n],
			[11n, 23n],
			[16n, 18n],
			[21n, 11n],
			[41n, 0n],
		]) {
			if (price === undefined || expected === undefined) throw new Error('Missing retained-capacity expectation')
			expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [price] })).toBe(expected)
		}
		expect(await totals()).toEqual([1_050n, 105n])
		expect(await eligible(0n)).toBe(105n)
		await validate()
	})

	test('proportional earnings retain unhealthy commitment in the denominator and never award an unavailable price', async () => {
		const creditProportional = (price: bigint, eth: bigint, rep: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditProportional', args: [price, eth, rep] }))
		await creditProportional(10n, 2n, 3n)
		await create(100n, 2n, 20n)
		await create(100n, 1n, 5n)
		await creditProportional(10n, 11n, 17n)
		expect(await account(1n)).toMatchObject({ ethFees: 7n, repFees: 11n })
		expect(await account(2n)).toMatchObject({ ethFees: 0n, repFees: 0n })
		await creditProportional(0n, 5n, 7n)
		expect(await account(1n)).toMatchObject({ ethFees: 7n, repFees: 11n })
		expect(await account(2n)).toMatchObject({ ethFees: 0n, repFees: 0n })
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'unassignedEth' })).toBe(11n)
		expect(await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'unassignedRep' })).toBe(16n)
	})

	test('recycled capital cannot refill the closed cohort or jump its residual commitment', async () => {
		await create(100n, 10n, 30n)
		await create(100n, 10n, 20n)
		await request(1n)
		await request(2n)
		await retire(10n, 15n)
		const originalBatch = (await account(1n)).batch
		await expect(replace(1n, 100n, 11n, 30n)).rejects.toThrow('Closed retirement commitment cannot increase')
		await create(500n, 5n, 100n)
		await request(3n)
		expect((await account(3n)).batch).not.toBe(originalBatch)
		await retire(10n, 15n)
		expect(await account(1n)).toMatchObject({ commitment: 0n, releasedRep: 100n })
		expect(await account(2n)).toMatchObject({ commitment: 10n })
		expect(await account(3n)).toMatchObject({ commitment: 5n })
		const receiver = await split(2n, 50n, 5n, 20n, 90n)
		expect((await account(receiver)).batch).toBe(originalBatch)
		await create(500n, 5n, 100n)
		await retire(10n, 15n)
		expect(await account(receiver)).toMatchObject({ commitment: 5n })
		expect(await account(2n)).toMatchObject({ commitment: 0n, releasedRep: 50n })
		expect(await account(3n)).toMatchObject({ commitment: 5n })
	})

	test('old closed claims survive many later cohorts and repeated near-total retirements', async () => {
		const amount = 10n ** 30n
		await create(amount, amount, 100n)
		await request(1n)
		await credit(100n, 101n, 103n)
		await retire(100n, 0n)
		for (let i = 0; i < 12; i++) {
			const id = await create(amount, amount, 100n)
			if (i === 0) await requestPartial(id, 1n)
			else await request(id)
			await retire(100n, 1n)
		}
		expect(await totals()).toEqual([amount, 1n])
		expect(await account(1n)).toMatchObject({ rep: 0n, commitment: 0n, releasedRep: amount, ethFees: 101n, repFees: 103n })
		const hash = await claim(1n)
		expect((await client.waitForTransactionReceipt({ hash })).gasUsed).toBeLessThan(500_000n)
	})

	test('#1326 a top-up reprioritizes full exits within the same cohort', async () => {
		await create(100n, 10n, 10n)
		await create(200n, 10n, 20n, owner(2))
		await create(300n, 10n, 30n, owner(3))
		await request(1n)
		await request(2n)
		expect((await account(1n)).batch).toBe((await account(2n)).batch)
		await replace(1n, 400n, 10n, 40n)
		await retire(1n, 20n)
		expect(await account(1n)).toMatchObject({ commitment: 0n, releasedRep: 400n })
		expect(await account(2n)).toMatchObject({ commitment: 10n, rep: 200n })
		await validate()
	})

	test('#1255 active takeover receivers accept a queued source without inheriting its retirement', async () => {
		await create(100n, 10n, 20n)
		await create(200n, 20n, 20n, owner(2))
		await request(1n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'transferTo', args: [1n, 2n, 50n, 5n, 20n, 20n] }))
		expect(await account(1n)).toMatchObject({ rep: 50n, commitment: 5n })
		expect(await account(2n)).toMatchObject({ rep: 250n, commitment: 25n, batch: 0n, remainingCommitment: 0n })
		expect(await totals()).toEqual([300n, 30n])
	})

	test('existing takeover recipients retain cohort and each original fee entitlement', async () => {
		await create(100n, 10n, 20n)
		await create(200n, 20n, 20n, owner(2))
		await request(1n)
		await request(2n)
		await retire(20n, 30n)
		await credit(20n, 300n, 600n)
		const batch = (await account(1n)).batch
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'transferTo', args: [1n, 2n, 50n, 5n, 20n, 20n] }))
		expect(await totals()).toEqual([300n, 30n])
		expect(await account(1n)).toMatchObject({ rep: 50n, commitment: 5n, ethFees: 100n, repFees: 200n, batch })
		expect(await account(2n)).toMatchObject({ rep: 250n, commitment: 25n, ethFees: 200n, repFees: 400n, batch })
		await create(100n, 10n, 20n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'transferTo', args: [1n, 3n, 50n, 5n, 20n, 20n] }))
		expect(await account(3n)).toMatchObject({ rep: 150n, commitment: 15n, batch: 0n, remainingCommitment: 0n, ethFees: 0n, repFees: 0n })
		// Active commitment may never gain priority by entering a closed receiver cohort.
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'transferTo', args: [3n, 2n, 50n, 5n, 20n, 20n] }))).rejects.toThrow('Commitment cohorts differ')
	})

	test('fee budget conservation survives point changes, rekeys and retirement with one-base-unit rounding', async () => {
		for (let i = 1; i <= 12; i++) await create(BigInt(i * 10), BigInt(i), BigInt(i))
		let fundedEth = 0n
		let fundedRep = 0n
		for (let step = 0; step < 25; step++) {
			const eth = BigInt((step % 5) + 1)
			const rep = BigInt((step % 7) + 1)
			await credit(BigInt((step % 12) + 1), eth, rep)
			fundedEth += eth
			fundedRep += rep
			if (step % 3 === 0) await claim(BigInt((step % 12) + 1))
			if (step === 10) await replace(1n, 10n, 1n, 20n)
			if (step === 15) await request(5n)
			if (step === 19) await retire(1n, 70n)
		}
		let accountedEth = 0n
		let accountedRep = 0n
		for (let i = 1; i <= 12; i++) {
			const id = BigInt(i)
			const state = await account(id)
			accountedEth += state.ethFees + (await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidEthFees', args: [id] }))
			accountedRep += state.repFees + (await client.readContract({ abi: harnessArtifact.abi, address: harness, functionName: 'paidRepFees', args: [id] }))
		}
		expect([accountedEth, accountedRep]).toEqual([fundedEth, fundedRep])
	})

	test('equal-health positions retain exact claims with bounded individual retirement gas', async () => {
		for (let i = 0; i < 8; i++) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'createIdentical', args: [8n, 3n, 2n, 10n, true] }))
		expect(await eligible(10n)).toBe(128n)
		await credit(10n, 127n, 129n)
		const hash = await retire(10n, 0n)
		expect((await client.waitForTransactionReceipt({ hash })).gasUsed).toBeLessThan(1_500_000n)
		let rep = 0n
		let eth = 0n
		let repFees = 0n
		for (let id = 1n; id <= 64n; id++) {
			const state = await account(id)
			rep += state.releasedRep
			eth += state.ethFees
			repFees += state.repFees
		}
		expect([rep, eth, repFees]).toEqual([192n, 127n, 129n])
	})

	test('mixed full-width rekeys and exact fee funding agree with a naive live ledger', async () => {
		type Entry = { id: bigint; rep: bigint; commitment: bigint; price: bigint; healthEpoch: bigint }
		const entries: Entry[] = []
		let seed = 19n
		let fundedEth = 0n
		let fundedRep = 0n
		let epoch = 0n
		for (let step = 0; step < 80; step++) {
			seed = (seed * 6364136223846793005n + 1442695040888963407n) % (1n << 64n)
			const price = (seed % 101n) << BigInt(step % 192)
			const commitment = (seed % 97n) + 1n
			const rep = commitment * 7n
			if (step < 20 || step % 5 === 0) {
				const id = await create(rep, commitment, price)
				entries.push({ id, rep, commitment, price, healthEpoch: 0n })
			} else {
				const entry = entries[Number(seed % BigInt(entries.length))]
				if (entry === undefined) throw new Error('Missing commitment model entry')
				await replace(entry.id, rep, commitment, price)
				Object.assign(entry, { rep, commitment, price })
			}
			const cutoff = step % 2 === 0 ? price : 0n
			expect(await eligible(cutoff)).toBe(entries.reduce((sum, entry) => sum + (entry.price >= cutoff ? entry.commitment : 0n), 0n))
			expect(await totals()).toEqual([entries.reduce((sum, entry) => sum + entry.rep, 0n), entries.reduce((sum, entry) => sum + entry.commitment, 0n)])
			await validate()
			// Observe after checking inherited stamps: a new member cannot receive
			// the old subtree observation merely by joining or rotating into it.
			for (const entry of entries) expect(await healthEpoch(entry.id)).toBe(entry.healthEpoch)
			if (step % 3 === 0) {
				await observe(cutoff)
				epoch++
				for (const entry of entries) if (entry.price >= cutoff) entry.healthEpoch = epoch
			}
			if (step % 7 === 0) {
				const eth = (seed % 101n) + 1n
				const repFee = (seed % 83n) + 1n
				await credit(cutoff, eth, repFee)
				fundedEth += eth
				fundedRep += repFee
			}
		}
		let actualEth = 0n
		let actualRep = 0n
		for (const entry of entries) {
			const state = await account(entry.id)
			expect(await healthEpoch(entry.id)).toBe(entry.healthEpoch)
			expect(state).toMatchObject({ rep: entry.rep, commitment: entry.commitment, maxHealthyPrice: entry.price })
			actualEth += state.ethFees
			actualRep += state.repFees
		}
		expect([actualEth, actualRep]).toEqual([fundedEth, fundedRep])
	})

	test('adversarial full-width health prefixes have bounded point and fee gas', async () => {
		for (let i = 0; i < 256; i += 16) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'createSparse', args: [BigInt(i), 16n, false] }))
		const creditHash = await credit(1n, 256n, 512n)
		const creditGas = (await client.waitForTransactionReceipt({ hash: creditHash })).gasUsed
		expect(creditGas).toBeLessThan(750_000n)
		const cutoffHash = await credit(2n, 255n, 510n)
		const cutoffGas = (await client.waitForTransactionReceipt({ hash: cutoffHash })).gasUsed
		expect(cutoffGas).toBeLessThan(750_000n)
		const claimHash = await claim(1n)
		const claimGas = (await client.waitForTransactionReceipt({ hash: claimHash })).gasUsed
		expect(claimGas).toBeLessThan(750_000n)
		const replaceHash = await replace(1n, 10n, 1n, 0n)
		expect((await client.waitForTransactionReceipt({ hash: replaceHash })).gasUsed).toBeLessThan(1_000_000n)
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ creditGas, cutoffGas, claimGas })
	})

	test('768 adversarial full-width keys fit a composed three-registry checkpoint and owner settlement', async () => {
		for (let group = 0; group < 3; group++) {
			for (let i = 0; i < 256; i += 8) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'createSparse', args: [BigInt(i), 8n, group < 2] }))
			if (group === 0) await retire(0n, 256n)
		}
		expect(await eligible(2n)).toBe(765n)
		await credit(1n, 768n, 1536n)
		await observe(1n)
		const hash = await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'creditAndClaim', args: [2n, 765n, 1530n, [1n, 257n, 513n]] }))
		const gas = (await client.waitForTransactionReceipt({ hash })).gasUsed
		expect(gas).toBeLessThan(2_000_000n)
		if (process.env['COMMITMENT_REPORT_GAS'] === '1') console.log({ composedThreeRegistryGas: gas })
	})

	test('successive FIFO owner claims preserve balanced health trees and all detached entitlements', async () => {
		for (let i = 0; i < 128; i += 8) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'createSparse', args: [BigInt(i), 8n, true] }))
		await credit(0n, 129n, 131n)
		await observe(0n)
		const epochs = new Map(Array.from({ length: 128 }, (_, i) => [BigInt(i + 1), 1n]))
		let epoch = 1n
		let remaining = 128n
		for (const amount of [1n, 2n, 31n, 17n, 48n, 28n]) {
			remaining -= amount
			await retire(0n, remaining)
			await validate()
			expect(await totals()).toEqual([remaining * 10n, remaining])
			await observe(0n)
			epoch++
			for (let id = 129n - remaining; id <= 128n; id++) epochs.set(id, epoch)
		}
		let feesEth = 0n
		let feesRep = 0n
		let releasedRep = 0n
		for (let id = 1n; id <= 128n; id++) {
			const state = await account(id)
			const expectedEpoch = epochs.get(id)
			if (expectedEpoch === undefined) throw new Error('Missing retired position epoch')
			expect(await healthEpoch(id)).toBe(expectedEpoch)
			await claim(id)
			expect(await healthEpoch(id)).toBe(expectedEpoch)
			feesEth += state.ethFees
			feesRep += state.repFees
			releasedRep += state.releasedRep
			expect(state.commitment).toBe(id === 128n ? 1n : 0n)
		}
		expect([feesEth, feesRep, releasedRep]).toEqual([129n, 131n, 1270n])
	})

	test('health observations survive cohort moves, splitting, merging and detached retirement claims', async () => {
		await create(100n, 10n, 20n)
		await create(100n, 10n, 10n)
		await create(100n, 10n, 30n)
		await observe(0n)
		await observe(20n)
		expect(await Promise.all([1n, 2n, 3n].map(healthEpoch))).toEqual([2n, 1n, 2n])
		await request(1n)
		await request(2n)
		await retire(0n, 30n)
		await request(3n)
		await observe(25n)
		const receiver = await split(2n, 50n, 5n, 10n, 10n)
		expect(await healthEpoch(receiver)).toBe(0n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'transferTo', args: [1n, receiver, 50n, 5n, 20n, 10n] }))
		expect(await Promise.all([1n, 2n, 3n, receiver].map(healthEpoch))).toEqual([2n, 1n, 3n, 0n])
		await credit(0n, 90n, 120n)
		await retire(0n, 0n)
		await create(100n, 10n, 30n)
		await observe(0n)
		for (const [id, expected] of [
			[1n, 2n],
			[2n, 1n],
			[3n, 3n],
			[receiver, 0n],
		]) {
			if (id === undefined || expected === undefined) throw new Error('Missing epoch expectation')
			expect(await healthEpoch(id)).toBe(expected)
			await claim(id)
			expect(await healthEpoch(id)).toBe(expected)
		}
		expect(await healthEpoch(5n)).toBe(4n)
		await validate()
	})

	test('same-block healthy observations use epochs and never replace a newer child stamp with an older parent', async () => {
		await create(10n, 1n, 10n)
		await create(10n, 1n, 20n)
		await create(10n, 1n, 30n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'observeHealthyTwice', args: [0n, 20n] }))
		expect(await Promise.all([1n, 2n, 3n].map(healthEpoch))).toEqual([1n, 2n, 2n])
		await replace(1n, 10n, 1n, 40n)
		await create(10n, 1n, 25n)
		expect(await Promise.all([1n, 2n, 3n, 4n].map(healthEpoch))).toEqual([1n, 2n, 2n, 0n])
		await validate()
	})

	test('an adverse oracle observation starts liquidation without a keeper transaction', async () => {
		const id = await create(100n, 10n, 10n)
		await observe(10n)
		await getAnvilWindowEthereum().advanceTime(100n)
		await observe(11n)
		const adverseTime = (await client.getBlock()).timestamp
		expect(await liquidationStarted(id)).toBe(adverseTime)
		await getAnvilWindowEthereum().advanceTime(100n)
		await observe(12n)
		expect(await liquidationStarted(id)).toBe(adverseTime)
		await observe(10n)
		expect(await liquidationStarted(id)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(100n)
		await observe(11n)
		expect(await liquidationStarted(id)).toBe((await client.getBlock()).timestamp)
	})

	test('same-block recovery and relapse start a new interval without a starter', async () => {
		const id = await create(100n, 10n, 10n)
		await observe(11n)
		const previous = await liquidationStarted(id)
		await getAnvilWindowEthereum().advanceTime(100n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'observeHealthyTwice', args: [10n, 11n] }))
		expect(await liquidationStarted(id)).toBe((await client.getBlock()).timestamp)
		expect(await liquidationStarted(id)).toBeGreaterThan(previous)
	})

	test('new positions do not inherit old distress and healthy mutations reset only their own clock', async () => {
		const first = await create(100n, 10n, 10n)
		await observe(11n)
		const oldStart = await liquidationStarted(first)
		const second = await create(120n, 10n, 12n)
		expect(await liquidationStarted(second)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(100n)
		await observe(13n)
		const later = (await client.getBlock()).timestamp
		expect(await liquidationStarted(first)).toBe(oldStart)
		expect(await liquidationStarted(second)).toBe(later)
		// A still-unhealthy partial top-up or a stale deposit does not announce recovery.
		await replace(first, 120n, 10n, 12n)
		expect(await liquidationStarted(first)).toBe(oldStart)
		// The controller does not certify health against an expired price.
		await replace(first, 140n, 10n, 14n)
		expect(await liquidationStarted(first)).toBe(0n)
		await observe(15n)
		expect(await liquidationStarted(first)).toBe(oldStart)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'recover', args: [first, 160n, 10n, 16n] }))
		expect(await liquidationStarted(first)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(100n)
		await observe(17n)
		expect(await liquidationStarted(first)).toBe((await client.getBlock()).timestamp)
		expect(await liquidationStarted(second)).toBe(later)
	})

	test('partial cure preserves distress until enough unused commitment is removed', async () => {
		const unit = 10n ** 18n
		const id = await create(105n * unit, 100n * unit, unit)
		await observe(unit)
		await observe(2n * unit)
		const started = await liquidationStarted(id)
		const cure = (demand: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'cure', args: [id, 2n * unit, 10_500n, 10n * unit, demand, 0n, false] }))
		await cure(75n * unit)
		expect((await account(id)).commitment).toBe(75n * unit)
		expect(await liquidationStarted(id)).toBe(started)
		await cure(50n * unit)
		expect((await account(id)).commitment).toBe(50n * unit)
		expect(await liquidationStarted(id)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(100n)
		await observe(3n * unit)
		expect(await liquidationStarted(id)).toBe((await client.getBlock()).timestamp)
	})

	test('a cure never cuts below its target and finishes, or else lifts to the minimum, a sub-minimum partial rest', async () => {
		const unit = 10n ** 18n
		const cure = (id: bigint, target: bigint, demand = 0n) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'cure', args: [id, 2n * unit, 10_500n, 10n * unit, demand, target, false] }))
		// At this price 105 REP backs 50 ETH, a 50 ETH deficit.
		const bounded = await create(105n * unit, 100n * unit, unit)
		await cure(bounded, 70n * unit)
		expect((await account(bounded)).commitment).toBe(70n * unit)
		// A 5 ETH rest is below the 10 ETH minimum; ample spare finishes the cut at the target.
		const extended = await create(105n * unit, 100n * unit, unit)
		await cure(extended, 45n * unit)
		expect((await account(extended)).commitment).toBe(45n * unit)
		// With only 52 ETH spare the cut cannot reach 55 ETH, so it stops where the rest is the minimum.
		const limited = await create(105n * unit, 100n * unit, unit)
		await cure(limited, 45n * unit, 215n * unit - 52n * unit)
		expect((await account(limited)).commitment).toBe(55n * unit)
		const exit = await create(105n * unit, 100n * unit, unit)
		await cure(exit, 0n)
		expect((await account(exit)).commitment).toBe(50n * unit)
		await expect(cure(exit, 50n * unit)).rejects.toThrow('Position is not live')
	})

	test('a cure removes a position with no REP backing entirely and frees no REP', async () => {
		const unit = 10n ** 18n
		const unbacked = await create(0n, 40n * unit, unit)
		const backed = await create(105n * unit, 100n * unit, unit)
		const args = [unbacked, 2n * unit, 10_500n, 10n * unit, 0n, 0n, false] as const
		const { result } = await client.simulateContract({ abi: artifact.abi, address, functionName: 'cure', args, account: harness })
		expect(result).toMatchObject({ removed: 40n * unit, freedRep: 0n })
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'cure', args }))
		expect(await account(unbacked)).toMatchObject({ rep: 0n, commitment: 0n })
		expect(await account(backed)).toMatchObject({ rep: 105n * unit, commitment: 100n * unit })
		expect(await totals()).toEqual([105n * unit, 100n * unit])
		await validate()
	})

	test('cohort moves and partial takeovers retain source distress while retired positions have no clock', async () => {
		const source = await create(100n, 10n, 10n)
		await observe(11n)
		const started = await liquidationStarted(source)
		const receiver = await split(source, 50n, 5n, 10n, 12n)
		expect(await liquidationStarted(source)).toBe(started)
		expect(await liquidationStarted(receiver)).toBe(0n)
		await request(source)
		expect(await liquidationStarted(source)).toBe(started)
		await retire(0n, 5n)
		expect(await liquidationStarted(source)).toBe(0n)
		await claim(source)
		expect(await liquidationStarted(source)).toBe(0n)
	})

	test('imported positions start distress at their first adverse child oracle observation', async () => {
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'initCohorts', args: [1n, 2n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPosition', args: [owner(1), 100n, 10n, 10n, 1n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPosition', args: [owner(2), 100n, 10n, 10n, 0n] }))
		expect(await liquidationStarted(1n)).toBe(0n)
		expect(await liquidationStarted(2n)).toBe(0n)
		await getAnvilWindowEthereum().advanceTime(100n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'sealImports' }))
		await observe(11n)
		const started = (await client.getBlock()).timestamp
		expect(await liquidationStarted(1n)).toBe(started)
		expect(await liquidationStarted(2n)).toBe(started)
	})

	test('only the owning capital ledger can mutate or collect the index', async () => {
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'capitalLedger' })).toBe(harness)
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'create', args: [owner(1), 10n, 10n, 10n] }))).rejects.toThrow('Only capital ledger')
		await create(10n, 10n, 10n)
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'claim', args: [1n] }))).rejects.toThrow('Only capital ledger')
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'observeHealthy', args: [0n] }))).rejects.toThrow('Only capital ledger')
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'clearLiquidation', args: [1n] }))).rejects.toThrow('Only capital ledger')
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'retire', args: [10n, 0n, 1n] }))).rejects.toThrow('Only capital ledger')
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: artifact.abi, address, functionName: 'creditProportionalFees', args: [10n, 1n, 1n] }))).rejects.toThrow('Only capital ledger')
	})

	test('fork imports preserve cohorts and cannot refill a sealed child retirement group', async () => {
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'initCohorts', args: [1n, 2n] }))
		for (const batch of [0n, 1n, 2n]) await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPosition', args: [owner(1), 100n, 10n, 20n, batch] }))
		expect(await totals()).toEqual([300n, 30n])
		expect((await account(2n)).batch).toBe(1n)
		await expect(create(100n, 10n, 20n)).rejects.toThrow('Commitment imports are open')
		await expect(retire(20n, 20n)).rejects.toThrow('Commitment imports are open')
		await expect(credit(20n, 10n, 10n)).rejects.toThrow('Commitment imports are open')
		await expect(observe(20n)).rejects.toThrow('Commitment imports are open')
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPosition', args: [owner(1), 100n, 10n, 20n, 3n] }))).rejects.toThrow('Unknown imported cohort')
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'sealImports' }))
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPosition', args: [owner(1), 100n, 10n, 20n, 1n] }))).rejects.toThrow('Commitment imports are sealed')
		await expect(writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'initCohorts', args: [1n, 2n] }))).rejects.toThrow('Commitment imports already initialized')
		await expect(replace(2n, 200n, 20n, 20n)).rejects.toThrow('Closed retirement commitment cannot increase')
		await retire(20n, 20n)
		expect(await account(2n)).toMatchObject({ commitment: 0n, releasedRep: 100n })
		expect(await account(3n)).toMatchObject({ commitment: 10n })
		await validate()
	})

	test('fork imports retain partial residual goals and current-before-next service without accepting active retirement intent', async () => {
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'initCohorts', args: [1n, 2n] }))
		const importPartial = (batch: bigint, remaining: bigint) => writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPartial', args: [owner(Number(batch)), 100n, 10n, 20n, batch, remaining] }))
		await expect(importPartial(0n, 6n)).rejects.toThrow('Invalid imported retirement target')
		await expect(importPartial(1n, 10n)).rejects.toThrow('Invalid imported retirement target')
		await importPartial(1n, 6n)
		await importPartial(2n, 4n)
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'sealImports' }))
		expect(await account(1n)).toMatchObject({ batch: 1n, commitment: 10n, remainingCommitment: 6n })
		expect(await account(2n)).toMatchObject({ batch: 2n, commitment: 10n, remainingCommitment: 4n })
		await retirePosition(1n, 20n, 0n)
		expect(await account(1n)).toMatchObject({ batch: 0n, commitment: 6n, remainingCommitment: 0n })
		expect(await account(2n)).toMatchObject({ batch: 2n, commitment: 10n, remainingCommitment: 4n })
		await retirePosition(2n, 20n, 0n)
		expect(await account(2n)).toMatchObject({ batch: 0n, commitment: 4n, remainingCommitment: 0n })
		expect(await totals()).toEqual([200n, 10n])
		await validate()
	})

	test('an imported active position can transfer commitment without transferring old fees', async () => {
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'initCohorts', args: [1n, 2n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'importPosition', args: [owner(1), 100n, 10n, 10n, 0n] }))
		await writeContractAndWait(client, () => client.writeContract({ abi: harnessArtifact.abi, address: harness, functionName: 'sealImports' }))
		await credit(10n, 50n, 70n)
		const receiver = await split(1n, 50n, 5n, 10n, 20n)
		expect(await account(1n)).toMatchObject({ rep: 50n, commitment: 5n, ethFees: 50n, repFees: 70n })
		expect(await account(receiver)).toMatchObject({ batch: 0n, rep: 50n, commitment: 5n, ethFees: 0n, repFees: 0n })
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'eligibleActiveCommitment', args: [20n] })).toBe(5n)
		await request(receiver)
		await retire(10n, 5n)
		expect(await account(receiver)).toMatchObject({ commitment: 0n, releasedRep: 50n })
		expect(await account(1n)).toMatchObject({ commitment: 5n, releasedRep: 0n })
		await request(1n)
		await retire(20n, 0n)
		expect(await account(1n)).toMatchObject({ commitment: 0n, releasedRep: 50n, ethFees: 50n, repFees: 70n })
		await validate()
	})
	test('the last healthy price is the inverse of rounded required backing at each owner target', async () => {
		const maximumPrice = (rep: bigint, commitment: bigint, multiplier: bigint) => client.readContract({ abi: inspectableArtifact.abi, address, functionName: 'maximumHealthyPrice', args: [rep, commitment, multiplier] })
		for (const multiplier of [10000n, 10001n, 13750n, 17500n]) {
			for (const commitment of [1n, 10n ** 18n + 1n]) {
				for (const rep of [7n, 10n ** 18n + 11n]) {
					for (const target of [10000n, 10001n, 21357n]) {
						const last = await maximumPrice((rep * 10000n) / target, commitment, multiplier)
						for (const price of [last, last + 1n]) {
							if (price === 0n) continue
							const needed = await client.readContract({ abi: artifact.abi, address, functionName: 'requiredRep', args: [commitment, price, multiplier, target] })
							expect(needed <= rep).toBe(price <= last)
						}
					}
				}
			}
		}
	})
	test('INV-01 inverse price overflows above the last representable boundary', async () => {
		const maxWord = (1n << 256n) - 1n
		const scale = 10n ** 18n
		const lastQuotient = maxWord / scale
		for (const factor of [1n, 2n]) {
			const multiplier = factor * 10000n
			const backing = factor * (lastQuotient + 1n)
			const maximumPrice = (rep: bigint) => client.readContract({ abi: inspectableArtifact.abi, address, functionName: 'maximumHealthyPrice', args: [rep, 1n, multiplier] })
			expect(await client.readContract({ abi: artifact.abi, address, functionName: 'requiredRep', args: [1n, maxWord, multiplier, 10000n] })).toBe(backing)
			expect(await maximumPrice(backing - 1n)).toBe(lastQuotient * scale)
			await expect(maximumPrice(backing)).rejects.toThrow(/overflow|0x11/i)
		}
	})
	test('an unrepresentable healthy-price boundary reverts while the forward quote succeeds', async () => {
		const wordMax = (1n << 256n) - 1n
		const scale = 10n ** 18n
		const quotient = wordMax / scale
		const maximumPrice = (rep: bigint) => client.readContract({ abi: inspectableArtifact.abi, address, functionName: 'maximumHealthyPrice', args: [rep, 1n, 10000n] })
		const required = (price: bigint) => client.readContract({ abi: artifact.abi, address, functionName: 'requiredRep', args: [1n, price, 10000n, 10000n] })
		expect(await required(wordMax)).toBe(quotient + 1n)
		expect(await maximumPrice(quotient)).toBe(quotient * scale)
		expect(await required(quotient * scale)).toBe(quotient)
		expect(await required(quotient * scale + 1n)).toBe(quotient + 1n)
		await expect(maximumPrice(quotient + 1n)).rejects.toThrow('overflow')
		// An exactly representable maximum has no uint256 successor to quote.
		expect(await client.readContract({ abi: inspectableArtifact.abi, address, functionName: 'maximumHealthyPrice', args: [wordMax, scale, 10000n] })).toBe(wordMax)
		expect(await client.readContract({ abi: artifact.abi, address, functionName: 'requiredRep', args: [scale, wordMax, 10000n, 10000n] })).toBe(wordMax)
	})
	test('rep-grid alignment preserves the healthy price across identical winning lots', async () => {
		for (const [multiplier, grid] of [
			[10001n, 10001n],
			[13750n, 11n],
			[17500n, 7n],
			[25000n, 5n],
		] as const) {
			for (const commitment of [17n, 10n ** 18n + 1n]) {
				const price = (lots: bigint) => client.readContract({ abi: inspectableArtifact.abi, address, functionName: 'maximumHealthyPrice', args: [13n * grid * lots, commitment * lots, multiplier] })
				const single = await price(1n)
				for (const lots of [2n, 7n, 101n]) expect(await price(lots)).toBe(single)
			}
		}
	})
})
