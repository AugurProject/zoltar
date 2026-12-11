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
	escalationGameImplementation: '0xfc2e139ed23772dadd96990f139e0139e8691d45c51862bb6fdfd0baed3d129f',
	securityPoolSettlementWriter: '0x269447737af0f89fca01709bec327bc449a6796a2278238cdcd571ea451cad90',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x2ec3d9a2ca3a179220d3218a781db976dc7abae51f86c60a643f89197d8ec5a5',
		securityPoolImplementation: '0x255d2aefac1cd399b445ee9b6d06bb6ae36aa45532bc213463ae770ddc2baef7',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xdc78a18ba74df80b1d4f9072050bbc2df448e9af8ebe098b9e8aaf40ace5cdf7',
		securityPoolImplementation: '0x5a6dee7650ab32545d188d66eb5fb7086107ec66599eb7f0ec9540c626f84ee6',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xc45191b4ef9ad1623c5f412b2d7c96894db533388dbc17f59fdb9f56d1ac002c',
		securityPoolImplementation: '0xafdb7f7eccf76586de7026210dabe90893a7efa7c33d4c73fa4d76f1c9d21eac',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xe079f376842240565eb454477b3174833920869f5e7673ad2d7e19f12e8247f5',
		securityPoolImplementation: '0x2e5a8dc3cc3642e6abb7292c38eaeae60745efb648104c7df2aaba615a4f181d',
	},
	deterministic: {
		questionLedgerImplementation: '0xdca3bc2495487ff5a83ca60888dec5591180baa2d03e97a181aa51aafa1ee236',
		securityPoolImplementation: '0x468cd6b4ecb8acf58dd3b93497e6e07b182313c34329ed1dbef97c8ae8e9c738',
	},
	mainnet: {
		questionLedgerImplementation: '0xd92ecf1bf2d8945499aae7fc44df2dba793ebac8b9f5319c55debb2908ea78dc',
		securityPoolImplementation: '0x797ed685f5b0c51d89072640c600227c7bcb4405fd4c87a317987bced6e18652',
	},
}
