import type { Address } from '@zoltar/core-shared/evm/ethereum'
import {
	statoblast_securityPool_SecurityPool_SecurityPool as securityPoolArtifact,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator as forkArtifact,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger as reporterArtifact,
	statoblast_securityPool_SecurityPoolServices_SecurityPoolServices as servicesArtifact,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement as settlementArtifact,
} from '../types/contractArtifact'
import type { ReadClient } from './simulator/utils/clients'

/** The security pool's fork coordinator: universe clocks, branch readiness and inherited outcomes. */
export async function forkCoordinatorOf(client: ReadClient, securityPool: Address) {
	return { abi: forkArtifact.abi, address: await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'forkController' }) } as const
}

/** The security pool's settlement custody, which also holds the question ledger registry and redemption quotes. */
export async function settlementOf(client: ReadClient, securityPool: Address) {
	return { abi: settlementArtifact.abi, address: await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'settlement' }) } as const
}

/** The security pool's reporter ledger, shared by every universe. */
async function reporterLedgerOf(client: ReadClient, securityPool: Address) {
	return { abi: reporterArtifact.abi, address: await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'reporters' }) } as const
}

/** The security pool's services: purchase fee and capacity quotes, and the settlement callbacks of question ledgers. */
export async function servicesOf(client: ReadClient, securityPool: Address) {
	return { abi: servicesArtifact.abi, address: await client.readContract({ abi: securityPoolArtifact.abi, address: securityPool, functionName: 'services' }) } as const
}

/** The last materialized source game the reporter ledger records for a question in a universe. */
export async function sourceGameOf(client: ReadClient, securityPool: Address, universeId: bigint, questionId: bigint) {
	const [question] = await client.readContract({ ...(await reporterLedgerOf(client, securityPool)), functionName: 'question', args: [universeId, questionId] })
	return question.sourceGame
}
