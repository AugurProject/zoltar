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
	securityPoolSettlementWriter: '0xbd1104fc407e3bb3a2dabc18aa968b510b95c0d1d98ba86cab934029fc985dbd',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9002283d49dabf6152e10d86af913fcecbb4de769ae3fb3461489b8885bc6e19',
		securityPoolImplementation: '0xcc206c457785949a2636fb71edb240a1daf0b44c67af4da1d4174e525d7b017d',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x26df14fde2b122746ca434f91d0adc99c24d7fa35f148f32a4be64364103f186',
		securityPoolImplementation: '0x97501d5ee09b5afc30d2681deeeabc0f5192e66064948d63f322108bc051066f',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x53e3917d5b28375135053e3222f0da9763a1953286de92053054d8624814b3b3',
		securityPoolImplementation: '0x6969975487c9ca92c8bcf3a01c5b1e5232c8602d70b97a9661a5d294b04a581b',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x58a40def54696012ef40bccbf7dfdbb64c263178e08a5e5c14ac12c651684d47',
		securityPoolImplementation: '0x5a519ad6a84b8ee36131fec5a70a838c67aa1f74d2181b9eff342a68f6bc0992',
	},
	deterministic: {
		questionLedgerImplementation: '0x71bf346f50d5a0a2a2df97add0ee8ddbfab27d47d1f9babf2924558e4fa0b404',
		securityPoolImplementation: '0x1c7b7b476b6e101f926b044cc65efbe783054c945f21df8a3b68099fe6a5d25a',
	},
	mainnet: {
		questionLedgerImplementation: '0xed7deb876d23f729057baab7ea9ba208219b81df574e7c0bbf4e4d8ed0fa9eec',
		securityPoolImplementation: '0x9f81c7f32ce8d17303c10f2bf41543b2c0733aac8034f9f80a4231a3e357da1f',
	},
}
