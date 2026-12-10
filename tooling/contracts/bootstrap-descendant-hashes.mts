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
		questionLedgerImplementation: '0xbaa66ada1f56d7878d1bbcefc6be2708f4bf01f9128f08c316db954c54143736',
		securityPoolImplementation: '0x23e6ae863e6e986db213bc1cb6f38b0414028e0eac57b8e0ce3c358166e80de4',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xf74354702a0ccb9fde034c7278d8218af55d80cde2d722a2466a010d7192e786',
		securityPoolImplementation: '0xf21b25d8164a2fca86e74c1ebfb4e08fb2ef5a28bb6af52d395066924fe0ca52',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x587e5bd7d57b70144152ba31620a10fc2644181ace2f025bb6017a470837c243',
		securityPoolImplementation: '0xf50c73cd7dea7aa8200619897285b787f5aa4d9a8c6438a37526dfc2ca17d982',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x4e6123837ac7c3a5995c84ae06d795359170f8f2716f76801cca23bb833b53a5',
		securityPoolImplementation: '0x00cb3f01c525102f1f8dc3a0545557d29c403fd5a6b110b23f22ac3104590de3',
	},
	deterministic: {
		questionLedgerImplementation: '0x8977496713332c0e4e54d47e73e80f760edf3c10399ef98db5804df908e5cb44',
		securityPoolImplementation: '0x729fdd07db3df5ab3dffa0a72e57f36338987acdc75dbd53e13c1be3741fd9e1',
	},
	mainnet: {
		questionLedgerImplementation: '0x6b87d80ac20ccd07f027685005715b79e04cc6c6b023558a66e30551b962ffc2',
		securityPoolImplementation: '0xd117ca027f058675c8dabea6ae48bc244b6d52a9fe2cbf8402734bfb7ff27e58',
	},
}
