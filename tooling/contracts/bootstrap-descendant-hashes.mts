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
	escalationGameImplementation: '0x35ef088d3b9c0bcf99abc0e8fe90836edc39c7e8111df4054328bb89fbb66813',
	securityPoolSettlementWriter: '0x1b0c3b1c5893de531ecb625a161c772feb0cb100be8d297c8f947736f6f1c89f',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4ec960c75c0b942a3f4809dfa6fb11b2a297c7a63c885c00293f7069c2876aab',
		securityPoolImplementation: '0x957da14275a27404c93150184a4d1649f933f005d7a4d09f3f824ffe8fd919d2',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xfb5213955666c16dccf4909f8658777b824e687bc4f8c3ce31c0afd135b4fe62',
		securityPoolImplementation: '0x897cd76f8c6c901df3b7d5393c908cb93331e64434f6b8c7bc398785153fc77f',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xda5f8676180f1490135b1a5bc64b8862d677627c2e7c68c1134a2e5967880172',
		securityPoolImplementation: '0xe22af9862952bb4e5c344ceaf3cb451d72ec72eaad6b290ce8efd1d2a6454a22',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xcbcc4719423b011fc8c814d6fc9dcb7374f5e9f329e64c267d1ae983f3aec787',
		securityPoolImplementation: '0x410620f6dbac3ff50e56ebbbb3942df2a594bce08e6ce9e686b548cf4689e742',
	},
	deterministic: {
		questionLedgerImplementation: '0x732754f74cc5220846bba75c1308fd1e817a2f8e29a224ba9bb1019ca38560bc',
		securityPoolImplementation: '0x97207907ba2b54046f8e6b6727b77c978c81f946833e92016bccf00c24baa00e',
	},
	mainnet: {
		questionLedgerImplementation: '0x336ce8eded0cc2d38f1f67463942624be4dc347a0302ffdb73e656dbb88fa401',
		securityPoolImplementation: '0x63d6fa60cf899af68661b4447188a90322c3a133f02e1049265491da89d14598',
	},
}
