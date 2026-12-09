import { expect, test } from 'bun:test'
import { zeroAddress, zeroHash } from '@zoltar/core-shared/evm/ethereum'
import { loadSecurityPoolSourceRecovery } from '@zoltar/ui-statoblast-shared/protocol/securityPoolSharedFork.js'
import { createMockReadClient } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { capitalClient } from '../features/security-pools/capitalClient.js'
import { owner, securityPool, token, capital } from '../features/security-pools/capitalFixture.js'

test.each([
	{ rights: [100n, 50n, 120n], availableShares: 50n },
	{ rights: [0n, 50n, 120n], availableShares: 0n },
	{ rights: [100n, 80n, 30n], availableShares: 30n },
])('independent recovery balances $rights remain readable before source preparation without reading source tokens or subtracting claim history', async ({ rights: [...rights], availableShares }) => {
	const source = capitalClient()
	const reads: { name: string; block: bigint | undefined }[] = []
	const client = source.client.extend(() =>
		createMockReadClient(async request => {
			reads.push({ name: request.functionName, block: request.blockNumber })
			switch (request.functionName) {
				case 'factory':
					return capital
				case 'originUniverseId':
					return 0n
				case 'reporters':
					return capital
				case 'question':
					return [{ balanceAttoRep: 0n, sourceGame: zeroAddress, finalAfter: 0, winnerHaircutPaidByFork: false }, false]
				case 'getQuestionLedger':
					// The factory registry holds the origin ledger, but no ledger yet in the forked universe.
					expect(request.args?.slice(0, 2)).toEqual([securityPool, 7n])
					return request.args?.[2] === 0n ? token : zeroAddress
				case 'shareToken':
					return capital
				case 'balanceOfSecurityPoolRecoveryRights':
					return rights
				case 'isSecurityPoolRecoveryEligible':
					return true
				default:
					throw new Error(`Unexpected read ${request.functionName}`)
			}
		}),
	)
	const snapshot = { securityPool, owner, universeId: 42n, blockNumber: 10n, blockHash: zeroHash }
	expect(await loadSecurityPoolSourceRecovery(client, snapshot, 7n)).toEqual({ pool: zeroAddress, source: token, shareToken: capital, eligible: true, rights: [...rights], availableShares })
	expect(new Set(reads.map(read => read.block))).toEqual(new Set([10n]))
	expect(reads.length).toBeLessThan(12)
})
