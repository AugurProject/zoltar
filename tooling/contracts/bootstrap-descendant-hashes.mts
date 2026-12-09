import type { Hash } from '@zoltar/core-shared/evm/ethereum'

/**
 * Runtime code hashes of the contracts that protocol factories create on first use.
 * `sepolia` covers Sepolia and any chain with Uniswap's published Sepolia WETH;
 * `deterministic` covers testnets whose WETH is the deterministic WETH9 deployment.
 * tooling/contracts/deployment-runtime-hashes.test.ts verifies every table on Anvil.
 */
export type BootstrapDescendantHashProfile = 'deterministic' | 'mainnet' | 'sepolia'

// Every descendant except the question ledger implementation hashes identically on all profiles.
const PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<string, Hash>> = {
	escalationGameCreationCodePartOne: '0xdfa9643f2e64e79a688e350349f24fe0b548b085d68a3cb228768d95ef5149e8',
	escalationGameCreationCodePartTwo: '0x7c1fe6b599af169ce92f1cf5d55672ea0e781884508133395d348491c379f157',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xcc1cc395d427926e2818eee6595f8872cbc2a4504e720a0da7999de0700e418b',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x36bdbc12e379476c3fb964207e6747dc2f80c6e7002ebe3a27eacd835aa4522d',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3c0831e4289427c90b48d76247ac1b9a46a8558e57e8ce9c9be6bae0e2766da4',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xe014b2caf9af8e6f9590cfa4c02397e591ef56c4ce19e124db333b0d3267ebef',
	},
	deterministic: {
		questionLedgerImplementation: '0x3f5aaa9b40f5c222f8222a6a6cbb9d324657c6a58aca3709569e80cd67470f0d',
	},
	mainnet: {
		questionLedgerImplementation: '0x457a94f2dc3cd785d95a74de292fa231cde8494629b0cf2e21fb40d7e0c4385f',
	},
}
