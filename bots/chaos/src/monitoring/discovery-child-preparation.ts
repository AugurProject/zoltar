import { securityPoolAbi, securityPoolFactoryAbi, securityPoolForkCoordinatorAbi, securityPoolReporterLedgerAbi, questionLedgerAbi, escalationGameAbi, zoltarAbi } from '@zoltar/bot-shared/contracts/abi'
import { type Address, zeroAddress } from '@zoltar/bot-shared/ethereum'
import type { PoolSnapshot } from '../operations/types.ts'
import type { ChaosReadClient } from './discovery-client.ts'

export async function discoverChildPoolPreparations(client: ChaosReadClient, factory: Address, zoltar: Address, parent: Address, parentUniverseId: bigint, securityPool: Address, questionId: bigint, outcomes: readonly string[], blockNumber: bigint): Promise<PoolSnapshot['childPoolPreparations']> {
	if (outcomes.length === 0) return {}
	const bound = securityPool !== zeroAddress
	const [forkController, reporters] = bound ? await Promise.all([client.readContract({ abi: securityPoolAbi, address: securityPool, blockNumber, functionName: 'forkController' }), client.readContract({ abi: securityPoolAbi, address: securityPool, blockNumber, functionName: 'reporters' })]) : [zeroAddress, zeroAddress]
	return Object.fromEntries(
		await Promise.all(
			outcomes.map(async outcome => {
				const childUniverseId = await client.readContract({ abi: zoltarAbi, address: zoltar, blockNumber, functionName: 'getChildUniverseId', args: [parentUniverseId, BigInt(outcome)] })
				const childPool = await client.readContract({ abi: securityPoolFactoryAbi, address: factory, blockNumber, functionName: 'getQuestionLedger', args: [securityPool, questionId, childUniverseId] })
				const game = childPool === zeroAddress ? zeroAddress : await client.readContract({ abi: questionLedgerAbi, address: childPool, blockNumber, functionName: 'escalationGame' })
				const continuation = game !== zeroAddress && (await client.readContract({ abi: escalationGameAbi, address: game, blockNumber, functionName: 'forkContinuation' }))
				const childOperational = childPool !== zeroAddress && (!bound || (await client.readContract({ abi: questionLedgerAbi, address: childPool, blockNumber, functionName: 'systemState' })) === 0n)
				// One materialization deploys the continuation, installs its carry and activates the child.
				const historyReady = childOperational && (!continuation || (await client.readContract({ abi: escalationGameAbi, address: game, blockNumber, functionName: 'forkCarryInitialized' })))
				const branchReady =
					!bound ||
					((await client.readContract({ abi: securityPoolForkCoordinatorAbi, address: forkController, blockNumber, functionName: 'clocks', args: [childUniverseId] }))[3] && (await client.readContract({ abi: zoltarAbi, address: zoltar, blockNumber, functionName: 'getForkTime', args: [childUniverseId] })) === 0n)
				const sourceGame = !bound || !branchReady ? zeroAddress : (await client.readContract({ abi: securityPoolReporterLedgerAbi, address: reporters, blockNumber, functionName: 'question', args: [childUniverseId, questionId] }))[0].sourceGame
				const sourcePool = sourceGame === zeroAddress ? parent : await client.readContract({ abi: escalationGameAbi, address: sourceGame, blockNumber, functionName: 'questionLedger' })
				return [outcome, { securityPool, branchReady, sourcePool, sourceGame, game, historyReady, childUniverseId: childUniverseId.toString(), childPool }]
			}),
		),
	)
}
