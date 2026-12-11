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
	securityPoolSettlementWriter: '0x1b0c3b1c5893de531ecb625a161c772feb0cb100be8d297c8f947736f6f1c89f',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x05d8b077f4be5900c2ed29c70ce64cc5594095b9c4b6159fb001d30eb514e199',
		securityPoolImplementation: '0x1f190f8706d6b1339a4cb0f07d86607fae9380e46b8c8d5e8d80bfe25ecf5979',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x5c13e4a3148e486b954656ec6a5c188f2e56110b0e2f649c732a57d5c87d77fe',
		securityPoolImplementation: '0x1cd66ca2ed0e6a08cbca1b5b885304cf9b830892b0b6b3166cb34f26ea62cb3e',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x1c044d23aa4001eabe35bcd581177dd7a7a2490d2ec55449b9eda2e0fe0f61b5',
		securityPoolImplementation: '0xad7b9297c5eb40aa8d326665fb98395e1c1a76be57c0f9af85be1f2ba4e6cd78',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xa0f6d6d078df63482e38b8179c82a8e7414c67358ddea3e0b9ab485ea53b4698',
		securityPoolImplementation: '0x23fd1a26a00336c3e6ed0b7a1b15353f3b54acb8231bc3c5ee1f8ad7757a478b',
	},
	deterministic: {
		questionLedgerImplementation: '0xedff1b4987d2c87330339ef240d593904d693d08f887547b4a0a0cb28d361ed6',
		securityPoolImplementation: '0x6b6a3562bf5d5821b422483b96c9da68bf3c4cb26962ed24f96618114f8eed40',
	},
	mainnet: {
		questionLedgerImplementation: '0x79b7876a3e633a5af918ad153e222966f75bc535a37ce8b9ef090466d0e22b6c',
		securityPoolImplementation: '0xc0a628d18552da15b595c6e316898eb2b0f89ca587e7f63e6dcf0e7f4b162a13',
	},
}
