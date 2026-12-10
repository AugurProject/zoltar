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
	escalationGameImplementation: '0xdf369d7aa54eb6fe1f291d467f016fadc2022843910b07f0198afc076dfb0a2e',
	securityPoolSettlementWriter: '0x75ba2e2d4e6cacf7cf67c3f424cb81cc1674bcd4995e95d4c05c5d33dc453825',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x8c6294b8e55ce00a7f8fab8de72a00a2010c794026e9867f6c7a9033117b3a4d',
		securityPoolImplementation: '0xb40c5b76c642f0cee16d0f146085a626b889780cb30aad8600fc6fbf89a774b3',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xad3403ecd1420119d0cea8fe4988245df6db1f3d746e63d7a6199d425ca5df13',
		securityPoolImplementation: '0x9ad4c57c4edff5967e2736d8cc9d30e8e87322f894f206ff8636fdad3fe4b12f',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x85085428fc5019b7749ef1090483ec86a0400919beb4b94d147f707b9c930cc5',
		securityPoolImplementation: '0x92dd566ab0c7bb8ec490941e9fc318130d5c191f8d12a80c5aa5d8bb3c76cf0c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xbd1e2f3325d68d77a3ebc555e14e140a1c39a58a181181d782ec19ae10c41a19',
		securityPoolImplementation: '0xc89e00a6cce5668e52bf23b0cc1c559e54bcb4e1e5caa5d814016e1f0d3c5a6c',
	},
	deterministic: {
		questionLedgerImplementation: '0x810c3210593eb83396a7a37840982ad46a6d2d20bd79ccdd9b47532d9730893e',
		securityPoolImplementation: '0x8d579d4ef316591001e0bd284bc121cb45c456f4f4a658389f7a39bec210702e',
	},
	mainnet: {
		questionLedgerImplementation: '0x3ce43d47c0891cb993f0025561a73cee2fe2153023e649825880eec7ac7206e1',
		securityPoolImplementation: '0xbe2f75dd5b9f36aad914b727a38aaae90813dd6c0f7098f2027cbb684dd86f50',
	},
}
