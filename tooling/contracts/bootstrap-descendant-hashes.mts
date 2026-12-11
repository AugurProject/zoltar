import { deploymentRuntimeCodeHashes, type RuntimeHashProfile } from '@zoltar/statoblast-shared/deployment/runtimeCodeHashes'

export type BootstrapDescendantHashProfile = RuntimeHashProfile

/** Committed runtime pins; generation and freshness verification run on isolated local deployments. */
export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES = {
	sepolia: deploymentRuntimeCodeHashes.sepolia.yes.descendants,
	deterministic: deploymentRuntimeCodeHashes.deterministic.yes.descendants,
	mainnet: deploymentRuntimeCodeHashes.mainnet.yes.descendants,
}

export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES = {
	sepolia: deploymentRuntimeCodeHashes.sepolia.no.descendants,
	deterministic: deploymentRuntimeCodeHashes.deterministic.no.descendants,
	mainnet: deploymentRuntimeCodeHashes.mainnet.no.descendants,
}
