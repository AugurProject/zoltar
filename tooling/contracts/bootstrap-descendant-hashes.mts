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
	securityPoolSettlementWriter: '0xddd6bafed7059bfe2c70cc53db74aa170e7967c5178f9a63cd8d965c7c6b334e',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xd0217ccfa5352a72469d2ca3817798fc47239048337b777d3fa42e89f3e8bb2c',
		securityPoolImplementation: '0x6885db76272b6fcdd00f43e06c1ed705243b6243c7223630a35f0efb7f949e03',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x69eae5c20990f98f872faedbb8b35f27064a4d580b28d1686a6fa1c7f65554be',
		securityPoolImplementation: '0x22ee34a5612b2fc51dba13401afe2a55a2b7c1faa19ce47b5527a908d12da998',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xece6a1f05709a2e0ba9b930181326106b761567519f5e61d40c45c90aa3a1da0',
		securityPoolImplementation: '0x3693613916e9ee50509b1ff7520e86fa3867386ac5215f8929547b9e4673ddc6',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x5a4bb09c5cf4a553407bb47236cfc9d22f5dcd0a70312e50539850a4337fd200',
		securityPoolImplementation: '0x0518c334d3353b650729e788d65b44505ee068f0ff48dfa141dc432483ce5e6c',
	},
	deterministic: {
		questionLedgerImplementation: '0x58c3417ef0e2e2bef7c1a48fa81271cfcda98dc2198b2f7383af18026eea9bc6',
		securityPoolImplementation: '0x63281e9a5635a84463c4e37bc0726edd52190e31f448e868ed37eae242702e31',
	},
	mainnet: {
		questionLedgerImplementation: '0x8267239f21b61c9245e81d0e2527b418c5dbdcdaf3677927779d8149b664ad94',
		securityPoolImplementation: '0x810747f9e188ccff768650888285a2e0741573e4067f45a92356431c6589a618',
	},
}
