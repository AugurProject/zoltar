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
	escalationGameImplementation: '0x3df488c00c700e93ca0a7eebe7cc03c1e719ad1c9208e9f48a85dea9ec1b0ddd',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa1b99edfa16e4854d0fbc5879875c86b2d1be37875fe085fa92fdab0790e865a',
		securityPoolImplementation: '0xfc4dfa48a9692626f8bd470558de37c4b673c4fbe201e81f305a80be184fa9e5',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xe915e9e89725b1fef6ff68a838b744f0f164522d6adacc222538646568c2a151',
		securityPoolImplementation: '0x02ed6d761e850fe4af7d9ebc11b6bccc3bd7a82c40830143fcf1a6171597dbaf',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3f33b977769a0ef895eecfee1806f0e28949882296cfdbaaa469c9aff7f25365',
		securityPoolImplementation: '0x8770ef0acaf8c00b43e550fbcff3a6cad987efe03077de21cbbd81e79f618061',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x1fbe0fb51f63790f7d160306d08a6b06d34965babdcb6275ed20fcd9a9c6daa7',
		securityPoolImplementation: '0xef10a956c6493e63d881faac85646fc966a6556ab514540e27d6db7ab35466f0',
	},
	deterministic: {
		questionLedgerImplementation: '0xbe331a0a3a59b322e9e9b59030889a3567711581e9b6bd7097daf4b8517f8c19',
		securityPoolImplementation: '0x25f7fad276c35a668d2c7ddc8b382a98112b60d1c7156f062517a87a8356afce',
	},
	mainnet: {
		questionLedgerImplementation: '0x2a0e0bab1dc46ca6470d18cb6f24a7a55cfe6d4c6a4b39eea415c263ec66dc00',
		securityPoolImplementation: '0x53dcfa83764270b67c41947d973459c25adff24d2e71466e0310480d23c67014',
	},
}
