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
		questionLedgerImplementation: '0x0c7f3d0c8c4952d881f01eab1672095bddb972eef6fbab49e796e8e28d777179',
		securityPoolImplementation: '0xcbd2adca23d17bc38602d709a4f00524e0c5dd7614a05a0f4ebcc13857feacef',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x40c81f98debfe39f0e3c16479ae29c0516be7d56928555cc9078980ba3d846f6',
		securityPoolImplementation: '0x92157f4c986a14b6a738f51cc5985b3dd5b844d11da540a1e56b8ccec1970516',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x605409431a2437c2b9fd6d268028bbcd9497a95d7b49163634ee1f75b1bf4ea5',
		securityPoolImplementation: '0x56e296454b1f32816b09f8eb8eba5ee5058cefadcc01c47f62fb004adbbb6375',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x0912eb5ef403447a9bc5885469a0ec852450e684f9528b0506c70ca002f1fbae',
		securityPoolImplementation: '0x5986635915a9eca0e734c9ef5c3e3b6886b0101ffa0a8d724fea2c412e6d9d19',
	},
	deterministic: {
		questionLedgerImplementation: '0x07a85b0430f929ceee1bea82ed6de912e8e1588ae79eae973939b1ba8735cc37',
		securityPoolImplementation: '0x42d83737690564dfca5b69ee00dad4231c95d14dff1555a3424c5f10f14c27f2',
	},
	mainnet: {
		questionLedgerImplementation: '0x1115fd7282b77cb74a817bc3c7bf93162003edca027a9c41e0cf68967ca068fc',
		securityPoolImplementation: '0x0dd0875300b3d11c57e39a8b7e3c4ebbc7a3e00c90f585ce423f5332843e7c69',
	},
}
