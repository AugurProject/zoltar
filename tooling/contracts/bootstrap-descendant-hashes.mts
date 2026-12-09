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
	escalationGameImplementation: '0xf364636be868b2a95c02ea5beb961c1fa436f527da8f1a75bf76cab24f41d4e4',
	securityPoolSettlementWriter: '0x9253d40123efefee58ef0f45766a69304014b90741ed9b9c465183186d3c32bc',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9b33d0559430246df9887948a05c1016a803bd1d9f231a3918b2bb4056e84a81',
		securityPoolImplementation: '0x14f130d8abd9d327d530220cf5ec1fd55cec50cda21bb004fe7708ff020c3b92',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x348a4dc08d2d7879020b200c857c5e6f8d260dc037f38c1f10a06e9c68e60131',
		securityPoolImplementation: '0x2bb3553d0e9e5f642334c2d36f2d069e55d3205f88be7c66d081487fb69dd6d8',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4c1ad9dcbd1f478c9795556788ab0b45760eb5768bab9263a0609d2d682c4aa7',
		securityPoolImplementation: '0x9abae49559658e6435a7599f980e76b23a03e17fcdd7f0c4604b8bdf1e5dc5aa',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x0b46b1bdca04103a9eb5da2ca3e8dc9f52bdc38a73458a72b82bf144d1f33bc7',
		securityPoolImplementation: '0x5cb6d6f2e6c88403b335775208dce3a5c594ccc9fbf9d89028f4348281513a2b',
	},
	deterministic: {
		questionLedgerImplementation: '0x5832f3566c404396adb1743e8f0c1e26d6ea66cf15f25fc24299a187a59e07a6',
		securityPoolImplementation: '0xedb3e8c32804dc35347f0bdd67ad423a5a4016564833ce08e16f9679ded508db',
	},
	mainnet: {
		questionLedgerImplementation: '0x4b480e1bb4fb7e4aea4746418609d97e287f4dc8119cc327eac05443677bcc3f',
		securityPoolImplementation: '0xb1b0336dbac2e27f663164f5d5db2cf0cc436044a1fba558a310a0310d561a87',
	},
}
