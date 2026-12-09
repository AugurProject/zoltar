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
	escalationGameImplementation: '0x000112a4d4ae0bc3975b1aa6538dd851003074836bedae1a851b61d80a8b7b0a',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x54a3828c4d58f845afc63d537a3aee3863b937672769e8d501658495fff67e0e',
		securityPoolImplementation: '0x802dd95f966479607c9b0431d670a5f4430470f0ecff53aad49191d9a92e7153',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4095b263557e2a13204752ee50a7f70ab1e74f56491a94a13ab8ba739a08df43',
		securityPoolImplementation: '0x614129f69730b4f70e3f731af8b97afc27313cadcf8a9e43cd8c7015bc68b92c',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4af9d1bb291094bddc99927823a43963eab0c961364ad3c2e8cf5556832ff5ad',
		securityPoolImplementation: '0x0b9b92a5c77def7055417c5725dbdbe7ec2a6e828db8c7d7c645661bff03df9b',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xf5604ed45fa1e37f5a36846fc42288f4b3816a259364157ca605e17bcdf0a93f',
		securityPoolImplementation: '0x221730586f8b9941f823dba2c73aeefd61df35c57beca096f6a11cabd198a77d',
	},
	deterministic: {
		questionLedgerImplementation: '0x56dbeb07cee7323c41ace571ebc06d10cda485a9fd64e5764f210ba045915077',
		securityPoolImplementation: '0x3a8b1fbd30bbcd5fa6641c76e293cf82929f2883fbf1a3bde8232ed54bfd7f68',
	},
	mainnet: {
		questionLedgerImplementation: '0x4bb659b047adb446c956c195ba5432a62c53d970c82e9e1ceac92db28dafa602',
		securityPoolImplementation: '0x4f574a1fcfb6504b4e8d9ebe39cedfd9294958206899f482c6ba9825a785239a',
	},
}
