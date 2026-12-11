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
		questionLedgerImplementation: '0x05dce7d47df1f53ea42829c62d2c2a43e7a70cc32ae2622a8feabc1e53880195',
		securityPoolImplementation: '0x445e33e7924fa3ae912502c1577fe8464f1a39898762fc3b6bf7ec49e085fbbc',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x90aad0ab9f38a54e53628c1b4d4e3d2810795caf18a19a5ce55e9b25533af619',
		securityPoolImplementation: '0xd06d7e52c4a73ef308b05b7ee4684060d029dc355ba1ac638c4bd2f4da59ed6a',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x57e9302041224a4dfa5baecc124ee5b3be31a6f2cbf36c805f4d7291e6a8ca9d',
		securityPoolImplementation: '0x1eeb95617b42beec07d514cbc30ca53816f18e634734ef1b6d37cf5a96216fcf',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x96d8cb296a25ac93435fb1e83db1d8d43ce21c44218145c5e5e763bf83ed5cc2',
		securityPoolImplementation: '0x415f5c64baf2bedf4c461c0ef6dba4072a8d54014b83279d900e7e4bc19fcd35',
	},
	deterministic: {
		questionLedgerImplementation: '0xd89fc7a6e162e419c44f2c04ed1a60358e831ff03ceb726d20a75533a246a8c0',
		securityPoolImplementation: '0x328bfb6e267aab130303ea6bc85177c5824f47e585a7c975be25fdfeeb2bdd88',
	},
	mainnet: {
		questionLedgerImplementation: '0x66aef10440e969af9c8418cdfcf3a4929fafd029916c2fc1124a3cfda7d69260',
		securityPoolImplementation: '0x557db85ac7c842d052a6100948e9744ba16032a85ab331ea2cb0e3c2b23428ed',
	},
}
