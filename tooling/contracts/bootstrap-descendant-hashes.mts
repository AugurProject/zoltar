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
	securityPoolSettlementWriter: '0x63834a3ce38f8a43ffaa6042ce3c4a8b456cd804255173fd43694639dd4c492a',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9d0424a5d01d7d1ec1c74bc0fbb3bc41763081e4d3457aa7733beba5267ade3f',
		securityPoolImplementation: '0x19a1c394f258758a0b27b5e3d30cab2fbdbd2368ee1596c8f4299b57543c3bed',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x97c8ddc34f8647df84d404c63caacb9c3bfac784d60086bfa6c3a1786fe312ea',
		securityPoolImplementation: '0x31e144f92d35589dc2129c55c716c2a4bc79f810eae4201f2952cd5435ed5f23',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x44bbb25578dcfa390b2e1fca6558afdaee0c45753428c787887bb1e10bc2a37e',
		securityPoolImplementation: '0xcb8671e97b918e2ceae86e095a120f756f504d8ce5209365f66e83773aff782b',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x45abdef5f83f75a9af7f7a1f1552bdab1ff3550b309f9e9e595fcfade3e30d05',
		securityPoolImplementation: '0x907070494fd104b0a934647a1b55da172192b50b191ef96476a5767f7466ef37',
	},
	deterministic: {
		questionLedgerImplementation: '0xaeb1eb4d039b47d105e4b1d6ca31ece5e251e635aa81a710d6c24a1d97c051c4',
		securityPoolImplementation: '0x3a981ab451c36cdbb46ef48428f0e50e688912fc708af510c82e4530b9f99cd9',
	},
	mainnet: {
		questionLedgerImplementation: '0x115fde334daba5a50e1319ef8a7dfae4c57fcd7af8f75ccb42244e96d5f161da',
		securityPoolImplementation: '0xfccdf14256112e86d4e4e0ea94c90844931e6f1e3fb9bf2e87441402e29afd41',
	},
}
