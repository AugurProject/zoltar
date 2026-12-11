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
	securityPoolSettlementWriter: '0xcb3b28989e3a1c3c7e77aa4221375d9225e3fdc8669dc026d5e8b11abed83897',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x5a3115b90e4297ac508a17967d733326ad28e694950765b14c7bbf22174ba97f',
		securityPoolImplementation: '0xb2bb9934e2d9dd2533735345e10b774b68f2e09e87f4178eaa10b8a4076714ab',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xf0a80adcd432113ea2f8a786ca353516a08ca1bfaec37c29f81be83f9371bad6',
		securityPoolImplementation: '0x47a83fb0bca40a349fd3d0c45dd7f1e970c8e75c6f213c9df50abd839ca1dd14',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xfc41f4d703baf7c9f8c7295a0a79c43c7c7184ae0eeb5489237bbb2f700c7820',
		securityPoolImplementation: '0x69b64cfa9d96fc5002632766768b54fbf6a7f7c80482a9c4cf6c3307311a3777',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x1bccbc972aa9880106b1abfad0590374cfbba1505a415e87413c5d135beddff4',
		securityPoolImplementation: '0xec6de983e7df5701aa98c27f2887e8af4f87a06d2232aee06a8c0ce33281ebe1',
	},
	deterministic: {
		questionLedgerImplementation: '0xcb480af417b57e0ce7029c78bc2ed4bc93ae21af8392b83dceafde3cdd8b8d8e',
		securityPoolImplementation: '0xfdc57206adcafc1e7f25b871760540f4d3c9d51676868f06ce806b92d524036c',
	},
	mainnet: {
		questionLedgerImplementation: '0x8ba9cdbf2a4860b32ab3e6a2eeeee922781fa1d9eadec98fe090cb2e3cab6f89',
		securityPoolImplementation: '0x7c11e336a15db58ff247b0d6e72d5eadc93fda355b86efcc6df02c50e90da9a6',
	},
}
