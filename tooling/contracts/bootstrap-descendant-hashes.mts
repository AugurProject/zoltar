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
		questionLedgerImplementation: '0xdd09f73effde792b673fc2fb45b702358bccb32a94ee9a756ff1980d78a8d332',
		securityPoolImplementation: '0xfa5a8709b9e5b12ae16ab8e97cbdfda741c1aac30679b0b5ddba3943e4cb61b2',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x5179f40dc099f81af1a54da0144f0dcde462087e3c47398b887a67cf869a1570',
		securityPoolImplementation: '0x57521decb0b91d2cbcae946f49a11f35fc9fbd895a9663f9e69f6033d5d156c0',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x16d4a3569a0a70152d82c98644d210b0ccd2ff2a0d71de8d48282cb2481a262d',
		securityPoolImplementation: '0x8b444453d2d7474688b24004a2729307055232becc6d762f24c30c048d711dd8',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x8a135275c1786f6e9c908abaf06f73d8dc2133399993c5e2448f0ec247132615',
		securityPoolImplementation: '0x392e4a13ee0dddd3293b64303fe722c7c1e666766a15859929f6607d9d26677b',
	},
	deterministic: {
		questionLedgerImplementation: '0xedd3c81080e36cc4bf5087e7dc769ef0a8414480a2b48b8b40aaa3cd26fcb231',
		securityPoolImplementation: '0x0ed4d6e9c0cade6b0006ab3942d87c27865b851a49c0028d5033f2f8b8ccfa22',
	},
	mainnet: {
		questionLedgerImplementation: '0x4f3091b62bcae8109344e8cdfb2f3cbb6afa5aeddc1f59b6ebc23831b844f78e',
		securityPoolImplementation: '0xbec5e9ec367803eb77e48182a045061abe8047a61f9768f931a629622871e9d4',
	},
}
