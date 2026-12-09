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
	escalationGameImplementation: '0x164a564c936d007bb8c59135b41059b8a7d24137b71bfb6b9149f610c8f34be3',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3b8e7dd8c4894868659affbe0dbc75634bf5114ab6083188181de1419e795ae5',
		securityPoolImplementation: '0x9cf60b53b114b9160762365306f29fb88ae8fa72456c12f99716cf7ebfbf6846',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xb4ea710429e8638b79ae54968324add1ebf42717f609e0ec06c57676b7c5aa99',
		securityPoolImplementation: '0x595d92bfe1778d572e008aa68ba30f21f74336689f5d565c7fd39eb3f70081e0',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x079f71b4eb0cbaa9ea9c6972c708af362451a1d9a0d774fdcb8d2678ca554544',
		securityPoolImplementation: '0x45ccbc523b98f1aaa86434d0bd538f99a42d9cf929459e64c421ec6edfc78f1f',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xe7fd382be97e6fe811b6d5dcdc511f63e9c3971b64cc08ad940e82d865cd4e9b',
		securityPoolImplementation: '0x1f4aae1d3f363d7c24d75137beaa4b373a5d704f02d2f6ba9895564d5cf5399b',
	},
	deterministic: {
		questionLedgerImplementation: '0xa9ae5d958e1a4c2fd57657da59b64818ea643f6f68756fb00267b8a71f5420f0',
		securityPoolImplementation: '0x13a9318e7f8f2262e13f3b4953e0bf7a9e1c957ec1ad57c57b958b636a8becde',
	},
	mainnet: {
		questionLedgerImplementation: '0xe9bf5f1c3e2b488eb7e6897c3e1cdcf6eade99235fc8587285a2c6159563146c',
		securityPoolImplementation: '0xd8afc25ed6acce8db72df134b6deac1832a01948d288ee668e32c2593af2e28f',
	},
}
