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
		questionLedgerImplementation: '0x19b06cedbe46ab74987a35d5c9c6a01805b7afef079c92e164344458ad9ef560',
		securityPoolImplementation: '0x0511404b0b2d317f28262d0b249c9c8c80343d99cfe5f074145e21c75c683a7f',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9b456063aef19b7b54855713c01c95f4617c7213739b5085594286c0fe42361c',
		securityPoolImplementation: '0xf149760e7e81ede31b00e7fa1d12ffd050a3c114fb51c8bc260ea00c5c5d8c55',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x8c667a6aaa2143e21a454abbe675fa8b55428e1f43a36ca205bd18a4f716fadb',
		securityPoolImplementation: '0x8eea5dfb2bb894b0bcb60a21e7e55526002596f9f999adbdbaff1786774ae3d4',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x3c25168c77a48ab317de48c487c5fea453a5c5485c09b5094cd324ac4f91ec19',
		securityPoolImplementation: '0x356f4266e674b72af744e88b8673215337e2374d65cfcc2a3da0a697cb11f947',
	},
	deterministic: {
		questionLedgerImplementation: '0xcb5893d870830b28685f541277e25f07d52d35772af5b9d973ccb63b2566bcb1',
		securityPoolImplementation: '0x188956a0521a139481b0d0d398645229f56b9d9bbfdbf61cb4789197f2b7f0e1',
	},
	mainnet: {
		questionLedgerImplementation: '0x090afb263d29d842de5e86af87820b71511e6e13a73a9b0e6fb199117ce7efa8',
		securityPoolImplementation: '0x05823b3b20128023b698a27e66ffc55a4d9e1b07095ee62ac82d5fcac608f503',
	},
}
