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
	securityPoolSettlementWriter: '0x45dd30d15097fa74a84253c62c89a36b4ab0f43fd1cdb1fc79a7fe010e461d9a',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x981232dbc1c1e3759b0201746da5a4f3df2922d7f8f859e3259360ec9d526ed3',
		securityPoolImplementation: '0x820ba97facb8b5b5acce26c129a763e52c62a781c0831c5801e06569917669e3',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x95ec2ca5da92cb828388431ce7263cc4fd7318b306911557d6d18b65d7d2cadd',
		securityPoolImplementation: '0xde70e622c3a1d46dca3ed566bb5934df86701701c10af0bdd250dede5498c4b7',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6d7bfdfe24d4ced643f9c789a53bac747fd1e8764789ad27a34a9552ae624706',
		securityPoolImplementation: '0x091119c6bb2f726109aa39f6f4cbba646937b5fb8ed88207952049462e08cbca',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x5b6a6ad54165d32c630aa4ce27931c46d371df696fe6af87a5a36cfad419a2ea',
		securityPoolImplementation: '0x7f3e051cbc46a9ba0b26933860d2dd7a4f18b54107d8755c76294c50ebb9f42d',
	},
	deterministic: {
		questionLedgerImplementation: '0xad5178711b37f9e382fe8eb7080dfcd1d4185e03c63dafde8ba40c6e25b5e12e',
		securityPoolImplementation: '0x113dc8575e06e05b0a0f26c0b8da3113d6c8d6b62eb8812ffb1cf07db5d10120',
	},
	mainnet: {
		questionLedgerImplementation: '0xb7115a8f9133cf34952845ecb40282f364884a654e611ab6f8852f40589c249b',
		securityPoolImplementation: '0x479360cb2ff2b770a9e952d89de1d3ccf4da3ace8a60450878348decaa3e37c4',
	},
}
