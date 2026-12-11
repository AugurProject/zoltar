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
	escalationGameImplementation: '0x35ef088d3b9c0bcf99abc0e8fe90836edc39c7e8111df4054328bb89fbb66813',
	securityPoolSettlementWriter: '0xc41f00ad54c50f5f157839d3ed1d51c9b96ae42ea9adc8d910e1807d79bb8805',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6c7e07fcd3d28eaeedabd4997aeaa422a869bdf1c437f6c351d1895360f5131f',
		securityPoolImplementation: '0xfba960e3d5b0282ae4fa6f719e0915e1ec223256320268c681ad95f70dcd1004',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xab18e9bd40083e4e372df4e7af1358a1753c3da0842d02ceb7d43b1c66713d91',
		securityPoolImplementation: '0xf0ad53cf1de9044c093d1f57da9ade44433c954c6d6e70bbf4d488cfa159aa75',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa8813f4e7ea6dc09d529177054b990f48c680f14c8be9c03dad72386ba1533bb',
		securityPoolImplementation: '0x0c2ea7de670c3e8e821c9d4250665f362e4aad05cf59e5619238dc4ab03e438c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x38664ebd346e80da07a624d20dd1c146b3359854b82a211d4464771c9be970e9',
		securityPoolImplementation: '0x9e0049b7727809ac4205612081111cf39c9cfe3577fff5ecfb442cca5be8540f',
	},
	deterministic: {
		questionLedgerImplementation: '0x68a46ba2d272612ebbba7ef97af6154d1b2f39486b617d1aa50bdfd99de5da6b',
		securityPoolImplementation: '0xecfcdc4a3c9c4c36157d2a432e6875ed60931baf0572b82eb5f2680ad4f92b75',
	},
	mainnet: {
		questionLedgerImplementation: '0x8359e3ae30f2cee6a1ad6320e1dbf7fcd387e5f0700d15508854d53a15c502e4',
		securityPoolImplementation: '0xe584780cf5e0889de0cead1ce1f56be5d01e7b1feca0589ca745e5a564516b90',
	},
}
