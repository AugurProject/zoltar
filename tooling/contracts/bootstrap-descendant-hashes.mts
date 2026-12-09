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
	escalationGameImplementation: '0x171addde777b4a1de4dd5020956f19bedc378663a604917cc0d8108576619503',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3a9aa69d6ee606ee27b7e1274051134f5114dcf27c778a18f2de7a8e5f75f880',
		securityPoolImplementation: '0x36a5968c691b6ba13776751d11c0c86d7b5e717afabcac662a5f4efcf0a7e002',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x167692d3581631880687e5d1009e3404b609af6b6b3885f025ae46a128c45b59',
		securityPoolImplementation: '0xf40d28dee3fae8640e6e66030a3696fc0adec15ce80ab81439a60723837c70d6',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x5e8c496bc228f5e0888e1b799cf63bebba0223d12af241c739ecb2a58764ffa0',
		securityPoolImplementation: '0xe3fb41663bb9f1a6ba7ff84c9b69026e080fc204b52cbc4bdc0dac0a8d64ce62',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x5869423612ff9a167c04aa02794465fbbe90b3a298822420b51d5496b4ed134c',
		securityPoolImplementation: '0xb7b8bc4ba43562f8eb6679a85f4f5769154ced5b4b26c003b7532aa99ae9ecc0',
	},
	deterministic: {
		questionLedgerImplementation: '0xada9a64b68d686b8965745447ecbfa133d870d365dfe99bb11529f7601242f29',
		securityPoolImplementation: '0x25f3a937e2a3f7b8b9238e2e0254869e9c516ec7ba535a5a6f6059255fac5ae9',
	},
	mainnet: {
		questionLedgerImplementation: '0x32e0c77c9805cc54ad619a7be6d2cb4403b349daeebc857e25dce26e230d6bb1',
		securityPoolImplementation: '0xd79d4ffe7038d41b9c9113761211c31ae11900fdae99dfdad8ac2a6964dbbba9',
	},
}
