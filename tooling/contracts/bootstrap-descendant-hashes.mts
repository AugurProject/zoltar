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
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xf9f064e3efe928a98efb86a5448902f9505b4a9dedcae5d3d1f21fe7b9ec296a',
		securityPoolImplementation: '0x0e79a3a2e72262efe08276da7d8d81e4e6209a9bb09aef79efb4b7fab9360707',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xfb45edeb186f475e1aa789ffb45977e54edf1cfa0c22a0c9ac7a55951748299a',
		securityPoolImplementation: '0x5412bbf9a157ca293c254e1dacf846a86fa7ca7538847afc5e8d9529245626e1',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3831fa533f0e883a41b80aa3c0791207f3cdb12305c6a72b7b36ba29a6fe3c03',
		securityPoolImplementation: '0x9dfe676e3e5e949e5691655c4507de1f9f269dd6e227ca918202bb5b9bd42ace',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xd8225d2566deb14d51284837ea6b6a03b36d72d51f20371e18889c518ec989c7',
		securityPoolImplementation: '0x82bcbda5bf4f53b7419fdcf0bba1961a1f5841643dab48de623d517fa7230f76',
	},
	deterministic: {
		questionLedgerImplementation: '0xff77232734a39b18f70bd4ef1af2d9afbc90b78fb9af41999361a5745889f54c',
		securityPoolImplementation: '0xf4ced62456d00873e98a0ca2150e7ae2898a6737595fedf85d131e4cbb1a3efd',
	},
	mainnet: {
		questionLedgerImplementation: '0x074b4336f8ce4bc54aaf75f4de0b48d09220ee79832b984378ed69362dc8d39a',
		securityPoolImplementation: '0x1d3fd9d861eb51d4d664e63fb85bbe4ee109f78d1ee9ce1b266aa8366c52e724',
	},
}
