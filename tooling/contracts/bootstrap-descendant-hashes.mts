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
	escalationGameImplementation: '0xe2933be9543157d128fae560de2492869e1ad398f0c8461fa9f9e23697accbfa',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xefeab6ea72e4700869bc47ce8c6fa3883da44a3b2d22d0a83322e4a5d33ccdcf',
		securityPoolImplementation: '0xceca0c78da9d0562cb77c378507a216104524775a92440d408fbad2c80d6a1f5',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xb3021a0810b3647c96f43d6d9cd2924fc829f4ff4be656cf8262ade751b8f0cd',
		securityPoolImplementation: '0x05e04e80e2d312ad79625f9cf0e1c3184b01226ab1ff32051275a10350b6597e',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x2220cecc0e47a0d8f941bfb7870660ac9883c2eac9306f6958f4523d6aed8491',
		securityPoolImplementation: '0x008d138dfbdb34cda16b828adbcd4b2b4649b216a05c9d6b9b42ef3aef9e5b2f',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x222058ba3b167794c78d7aa33452212781a776d9ac9450c2282ddfda3be5620a',
		securityPoolImplementation: '0x15137fa64140438d4d1d597c4c016982638715b93923d2e5dc9cee0f2c22861d',
	},
	deterministic: {
		questionLedgerImplementation: '0x3e35597c514a1e753377b07c5829eef52e43a79189552e81a1f99577b6ec7478',
		securityPoolImplementation: '0x4e38d209e62fc763a8cd07352bb6e314d0eb1fad2c2ef3cf88c26eb8b5f78541',
	},
	mainnet: {
		questionLedgerImplementation: '0xb8c93bcf4bc03fc8255e6ee2c7b2ecb9679a15a54256056cb30e6f72cc0438bb',
		securityPoolImplementation: '0x57a6148eef0ae5898639610f35b378b14da429b8c706cf0d40ca7a44ce3ef779',
	},
}
