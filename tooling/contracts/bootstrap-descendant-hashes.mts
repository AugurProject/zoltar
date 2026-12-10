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
	escalationGameImplementation: '0xdcff442203d9052f21137a69abff73da9b7ed628999620db2eb60e5cdbaac52d',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3a4aad821753e7241c83d185e04b5f56a7e3f56b251016c8724a0a03003f3813',
		securityPoolImplementation: '0x7ab8b9527cbef3056017731ff6b6167f15bdf470b0a4bfa255e01a88680c8e41',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6ce18ab86361aaa31d9eedbb183554b6f5cbdb72ad10424bbb880c6a9c7fd441',
		securityPoolImplementation: '0x2492f1951576f58454841edcfd84e4da69c9858a72d8e41c4b54371e2f6fd8c1',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x010930b6d6a4a8eab8ef5cb3663579377b4d103c0d650eed540e238b4e1160ad',
		securityPoolImplementation: '0x46245c9c6065a127df7da81fd0de2b7c52a195dccd26270038ca2289586f5e75',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x12c6204d2569015f8963e1d5060f588384614f3281d15f5af34ebfa0b3dba8cd',
		securityPoolImplementation: '0xae34265578f16627e6c03349d20eb312ebfbb6801cd550c8853515b753b082f6',
	},
	deterministic: {
		questionLedgerImplementation: '0xdd0a78d4ec0fa371dac62842dfb1ffccca6d4ddbda64c4133fdc2be3fb23eaad',
		securityPoolImplementation: '0x25383ab81a234d48d116d2c8cf8649712bdddec10d793a41da7498387df02631',
	},
	mainnet: {
		questionLedgerImplementation: '0xb9d96d8ae5541b3a55eae12632fb363a502e7a2a520f755659398fe701600fdd',
		securityPoolImplementation: '0x764b7e4226b99dc469189d36f9501592c383410afdccd3c6bb82e4d1850b98b2',
	},
}
