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
	securityPoolSettlementWriter: '0x4974a8ba072c20db4c9e39185b0d65f0faea392a2b870c647cea2c438b94d621',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xde135a2367a588e65d393c8e7908e8e2c576b9cd01cc8d65b21121969acd4e24',
		securityPoolImplementation: '0x6f8764777af5f7e5859d284d37f9fb83a2d33a3c87c94aad2f1aac0ca06476d5',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xea890de6a13a2f1278b8a72ec19da8eda02719771d67cb1c5573cba46e1833e8',
		securityPoolImplementation: '0x0b5ca3c6d310d19438f88c8ad4fc95adf4b1ab56f9c28b7454f4dea0e8216c23',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x8c4105be1848a605d251b25e0b8ded56657103fd25614bbff48d44c859963b20',
		securityPoolImplementation: '0x60a587a7846121fe93444b95b1cf7677f3cea38bdac04fe0d6aeea0bbf928b9c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xdf440a61dea062197f001d4e3ae41fe8e4fd69e9d08e6bcba232cadb87af7593',
		securityPoolImplementation: '0xd6a4af1bba5ceb4beca3a9ba8c1c0bbd82b25a2e79fda3bfa138cfdecb09c676',
	},
	deterministic: {
		questionLedgerImplementation: '0xc8c12ddf1d1b76b51290764cd747dea84ea06a08663f9eea0c7efa13b0dae270',
		securityPoolImplementation: '0x5e232aa57fa3c5576d827826f1e3c95380f5484ea2353bb231e6f080526be361',
	},
	mainnet: {
		questionLedgerImplementation: '0x636ddbde865852262b327938321dd93c03bad4285c2cfc8f3e2a802efcb89b53',
		securityPoolImplementation: '0x3cac7b40c252d9e8d4f0256a8bdf8a961cf12cec6ce2f7f29b1e4fdc5e6e30b4',
	},
}
