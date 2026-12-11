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
	escalationGameImplementation: '0xa2b33c368933d8a82989347cb94b24213726400d4825cb412e561c6c3ed7ad5e',
	securityPoolSettlementWriter: '0x4974a8ba072c20db4c9e39185b0d65f0faea392a2b870c647cea2c438b94d621',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6c40546e59b65e0b7ac78147475398efc4ab9b2f5a8dd99c29ae472972cdb5d4',
		securityPoolImplementation: '0x2b668ab35c35718dcdd9dbfc367b5f23eb0cd9d24966b3c994c949e39b9350d6',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x864a72117eb279c125b7cf0194e166c6d754de647f83819bd7f914735df7ad42',
		securityPoolImplementation: '0xf09da1f72971bf0e9f3578874e9e2484710a70a92d658b7ab49bbad25009bcfb',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x915205ae2af1218c8f64d405e552c8f03a4cb749346c99102474fbf2305d2597',
		securityPoolImplementation: '0x66dfa2e0a39f0bc0f162b4364b7743a35a2b80756112f5a671cdc2d0c5ac7c6e',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x0d6134675fcb5229267a0d4eac7dc61be48d18d65aaa77138b046c70a86049b3',
		securityPoolImplementation: '0x24ad10c1c05fbbc85f1a86a3a4dccf001b2dc924129652ae65f0a460a41d0a38',
	},
	deterministic: {
		questionLedgerImplementation: '0xa8deb0372fb81427a6d2cd7a8c06c5379ebe6b473237f3a7421f1242a16ad9dc',
		securityPoolImplementation: '0x6472cd6ff0256e37d029290fdf21f0bef3fcf75e06ed0307d6cebdfb292bea25',
	},
	mainnet: {
		questionLedgerImplementation: '0x61b0692d5eda85b7c12d6eeb1e8b8050a675639b91af5c26163c69d332996413',
		securityPoolImplementation: '0x8d9cc5bcbb62fa38e598593318f51af27380ba475feaecacb5bd13ad7a3a8fa9',
	},
}
