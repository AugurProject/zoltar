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
	escalationGameImplementation: '0xe2933be9543157d128fae560de2492869e1ad398f0c8461fa9f9e23697accbfa',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9afac1c066b625d47a3d506ba463d28f9deefb2d8d307ae441f0f1d2f7d19f4a',
		securityPoolImplementation: '0xb47e018144550a8f78529144f1ae81fdf0bfdf66908e8b59386dac30f51c1e9a',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x564c2f438146a5381336c0682e5d4fd34d3d88d45ce78e3aee3f1e33a29cc675',
		securityPoolImplementation: '0x3d5484e89ccd4680e5338b94abdef60d33b887de9913e11b6e5261dbcd000d50',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xbca29eae9e6decf5cc3d237c9ab89d527db0310f9aff6f9bb0a839a24eb33d49',
		securityPoolImplementation: '0xd7d0238908dc013b58cfb1594d33cd8e02bf2280df486e54e3990846b79ef1ed',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x8a3d164d11a8bc3f7dfbc53a1391e79631f563150edc0def4091d9b653b62617',
		securityPoolImplementation: '0x46525584923f98f7c96b5acd497a643e2cc3b6f7788004f7a887e22cfcbc0918',
	},
	deterministic: {
		questionLedgerImplementation: '0xf716756643274b71f9b2277ed220d067c4eb0249c516b84700d0b9f3419f08d4',
		securityPoolImplementation: '0x924789cc22247ee41a8e854aecb7fde308ae7fd128bd1deaca7c6af4d11f481c',
	},
	mainnet: {
		questionLedgerImplementation: '0x14bc8abccf2e6b5960873ce7acf413c481f11f19ac25fa471f6a9a55d238494d',
		securityPoolImplementation: '0x5ecd8e7088f61877cbfb09b86b2b7076724351a816e80462b1d66168df6e539d',
	},
}
