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
	securityPoolSettlementWriter: '0x75ba2e2d4e6cacf7cf67c3f424cb81cc1674bcd4995e95d4c05c5d33dc453825',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x227128a5254a21966a6f51d4b5b808986ecbfb2fe58720372cdb921bf8060ea0',
		securityPoolImplementation: '0xae2f7c33bebde37f60f5a83ca416d5773f05a56d41501e7735ec9fd2f55697b2',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa178ce86a7f7ac736cc1e8a938bf0a66fa1402335bbcc3771b821157464eddc7',
		securityPoolImplementation: '0x9a821deeabb423cec7113317efc70f40a1f3bae02c89f5e08fc071fc7d6c69b1',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xeb193c052df4a9a2b16df946f097fe92f1f5c76c2be0540099b249d28cee2aa1',
		securityPoolImplementation: '0xeb884e09f883a5b572f87f8df5658694dc9adde6c89a8124b25b26cecbc5a4bc',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x177e7ebb6bae65973ce2012eca762ce7839bf85037124e7846e0c65187e5f6f6',
		securityPoolImplementation: '0x0e171be1f49988262a11694b89a5a9d6290cc1f6933d70ef444c964a69740079',
	},
	deterministic: {
		questionLedgerImplementation: '0xd59a73b3b9483b404b67cdff037f5ac44aec2da73acaa4f62ef99605c818ff32',
		securityPoolImplementation: '0xf7a13681b2e2ac59dc984d242dc4bb0fd852ffac9c55e34e6315747a0c4d3489',
	},
	mainnet: {
		questionLedgerImplementation: '0x93d8a152593580c47b6a960bef6aac0dbe83fb267eab9c2dd457abf6400c9639',
		securityPoolImplementation: '0xbbc3a233c442d55d04d77ae4c2fb66c592de5ca649793c39ff65b6ddbd0ebcfe',
	},
}
