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
	securityPoolSettlementWriter: '0x8657c08d06c8592179aeb1a43f3cbf2830b86fea0e201f20818c2e6fa18a8a40',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x1ee9d9b4d001d378e281c05ea7eeea0878d77ed834ae40a1cf497f2a22670afa',
		securityPoolImplementation: '0x8f4227d4bba771fa1ecf99122339424f9d18ef1d5a7d285d71cafcf54f890fe8',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x7e1cedc9afa9c9e487c228dfaf30f36539e66be567f3b1c6014f91cc6a6017af',
		securityPoolImplementation: '0x912bbf31fedb6fc5ba36fdec5e8d641dd9aa354af60d512372bf31d12457ea0b',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x99457eaf7eb80ff2c43bacabbf59044e5fd8e94e971f9d31ff9c97743223f0f2',
		securityPoolImplementation: '0x5d8c027e2c222135f0ae233ecd20771f31eb9c4b1c0584a140916427db4838cd',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xd3e38c7aa8cb393982b4f553a49d90b73c9f84ed049af8230d0bd2b5bc7ead3c',
		securityPoolImplementation: '0x385fb60764d4335ba4de8c4da3758dd5448cc74d48c5311c7d1d6f5bb1b71f0d',
	},
	deterministic: {
		questionLedgerImplementation: '0xc4098bdf4bf079d52c0478a1ac1c7e8aab07b09f9ebf1bbe614d7ec7ffe6ea75',
		securityPoolImplementation: '0x65162e079123fcf6b696e766bb33ccb6a3086430a0bc72ec11202e257dfe93da',
	},
	mainnet: {
		questionLedgerImplementation: '0x03d99beac7d8c9dc9b6c0cfa6b38c1b06d35c92bf70f4ed3ac033af727f51bb0',
		securityPoolImplementation: '0x9bd31c04135fd5fa31fdbe9ed9a6c1bb99cff15d927eb600281d4472873eb26f',
	},
}
