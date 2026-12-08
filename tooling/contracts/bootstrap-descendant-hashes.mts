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
	securityPoolSettlementWriter: '0x580e840b69026fcb2839eaa96d3b8aa4cfe222cd9f91241767eb8233ba76b197',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x7c39dc31012ae44999e8825df66dafe5c27bee3bc9d1a02b67cc62fef6b2f3f0',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9619ba558bc244bb9abf421f06100597032612baf03e758c0b5266607a3dc003',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4b2349c6f3e2cbc639accf15c6f608f4828afef8ced9671e6f3de2a8f6ab6b68',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x892d82c73318820723be44e30ae8ba37698da5731070a288031385588074f657',
	},
	deterministic: {
		questionLedgerImplementation: '0x9949d94a8c0d7999753c52c42bebfd40caf445b8cf28ef037d2b1eea596bdcad',
	},
	mainnet: {
		questionLedgerImplementation: '0x13239402f82e8e5ead3d933cb7d30e65d04a6ab4fce1dea1a98c1d5a303723e4',
	},
}
