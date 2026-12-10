import type { Hash } from '@zoltar/core-shared/evm/ethereum'

/**
 * Runtime code hashes of the contracts that protocol factories create on first use.
 * `sepolia` covers Sepolia and any chain with Uniswap's published Sepolia WETH;
 * `deterministic` covers testnets whose WETH is the deterministic WETH9 deployment.
 * tooling/contracts/deployment-runtime-hashes.test.ts verifies every table on Anvil.
 */
export type BootstrapDescendantHashProfile = 'deterministic' | 'mainnet' | 'sepolia'

// Every descendant except the question ledger and security pool implementations hashes identically on all profiles.
const PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<string, Hash>> = {
	escalationGameImplementation: '0xdcff442203d9052f21137a69abff73da9b7ed628999620db2eb60e5cdbaac52d',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xf32f056f172dcad729c5d64a3e6838dd0603e4e57958e60041dd30024bb801c4',
		securityPoolImplementation: '0xe79d1b8d19cc4e63ed168a2ef560ba00c95a491243029263346da7f1598486b7',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x40cf39e010ddb845f939108e3967396d2cc6c4fd5f6c7f6bba8ab4a439cdcbfc',
		securityPoolImplementation: '0x3aba49907b29dbe5bc81c5a25336f6f9d6759b288410c2411f7ce7299dc4024d',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x131a7a3c9fa61ade61f4d59d6e32d45fe95299298382f8799dd29cfd2eacd438',
		securityPoolImplementation: '0x1b8ded9f7129862d56d24ecd2e392479e39c782cce1f4f4a8e046d55e5ca4009',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x4d681e0d813e23e6b84de18626e2b699173d51312018be158d192027a4fb6bf2',
		securityPoolImplementation: '0x7e146ddf722547ccc13dcf3fc6a33cecda5699a9d8affec9c5bc2c1a2194c584',
	},
	deterministic: {
		questionLedgerImplementation: '0x00b45f627b002fcdbbb2bb4361e3e60e71a8c629efc5397ca2542ea89bb78a17',
		securityPoolImplementation: '0x66f2563f908f1bd7e11398fa76e7f14f9e22fbbef08dbe4190f77280cce63496',
	},
	mainnet: {
		questionLedgerImplementation: '0x1fbad6c5c9d540ca814b65bcbebcb5a9f2ecc297ef1738c7a2c337f3059a320b',
		securityPoolImplementation: '0xb7e6c96021916b0f63d52dae24dfeb039c7354b86a3e3ab35c5d776b9437535b',
	},
}
