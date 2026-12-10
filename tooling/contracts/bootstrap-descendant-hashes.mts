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
	escalationGameImplementation: '0x3569fd976c474f57c590cd53be615fa74aa9079c79cb2e702a0813341ef1e559',
	securityPoolSettlementWriter: '0x75ba2e2d4e6cacf7cf67c3f424cb81cc1674bcd4995e95d4c05c5d33dc453825',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa7548fe342269acac00d84dc37df4bf6499de48e4675b222dbb1ff84cda18edc',
		securityPoolImplementation: '0x58cd114663870f9a779cb14df8d93f31e2f545a22499a696f735ad056e9852ad',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xfcdb47f97ae4f6d71bdec18def5ab7de9ee2d3e987a0bfc2c9e3aa5feca2f1a1',
		securityPoolImplementation: '0xacfe0fce299633aa8935ef352e6f2ec4d265ba007a855c99e22e8532ede1df2e',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9db9a61db87bae4bde59a6a27cd945d43e2d2049dba94d5a7938e7e8d4f3664c',
		securityPoolImplementation: '0xe84d0c643aed8458fd1ae278b5263861c485bd6f0ad1b9e27effcc39786795e7',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x58b2068955b8a176def133c3aee4e3c1ed253acb0f002cd9d0429c5bc85e4677',
		securityPoolImplementation: '0x9d175e92b08933bc1c55799e08eced1fb0dc3277ac91d8f238ef94584218ca25',
	},
	deterministic: {
		questionLedgerImplementation: '0x7c70f1cf91e2afa94e42f9d9f24d711c87a77065dff103ef2538830d4b89e96b',
		securityPoolImplementation: '0x20c815e001947d33142ce1877dbdced48b92683cadf86cf0e8875cd054ecbe4c',
	},
	mainnet: {
		questionLedgerImplementation: '0x42d3ed962aa2c3b1c1d1eb76544b31f80f36a56df4f51d2b9f1a11573016140a',
		securityPoolImplementation: '0x6f8391ab968dc13687a79c7274a45fe21a95d8ee61b6ae6dd8e0aba6a55664e1',
	},
}
