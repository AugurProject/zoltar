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
	securityPoolSettlementWriter: '0x75ba2e2d4e6cacf7cf67c3f424cb81cc1674bcd4995e95d4c05c5d33dc453825',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4465bf9705b3cb35e93d3b560cbca7ca999bc2055f155497c2a9dacb6cc4f1d5',
		securityPoolImplementation: '0x8c91bca35ec0f3095efec2d97568b3ab0e94ef41a5ed40b544a2506379a00f1b',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x2483f73431196e981883e0758e9f0c7fdffbf569e0a4757ff09fc24c7358e120',
		securityPoolImplementation: '0x58487ad59856144113cdbc7f2350ef9b23e68c5d14bcfd06fb7c24517f24b8a2',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xd5327874f19d5bae5e975a8b736b08631be6d3ce24e75743eb5a967af70ea856',
		securityPoolImplementation: '0xf2399e099a242fd6cddb395d0c39c3209f7ba7f6ff40faad7451cf50420a6564',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x5d38a32eada6bfbe1fe1c897df10efb4f23729e77091886c34dc11ee2f24664c',
		securityPoolImplementation: '0xa206d690a09fcea8fe4036530204596d76bd15c7c4afc1f8abb400430e2a83b9',
	},
	deterministic: {
		questionLedgerImplementation: '0xc6ed32df489c36e49c2396500f8bb3d9c5ef6e07e419ce84ad5c11ec16e68e3f',
		securityPoolImplementation: '0xa4e0c32453519a83514d36a6b91132828fbd42a68e85f870cc02ed70936afff0',
	},
	mainnet: {
		questionLedgerImplementation: '0x26f56f339399845c199986aaabb7410c457f9c81192109b2410bab8b6d40c561',
		securityPoolImplementation: '0x4bd3035610b7cbaf673cee08e0de5ff25ee252f722beac4908c5fe0f609acfb2',
	},
}
