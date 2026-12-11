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
	securityPoolSettlementWriter: '0x0765cf3f061e04489973df36fc2af0c641adfc87ef00b80c2a679d9e6a8493fb',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x24af050427eced575b364e42844349f291dee18386bc5d278e8ec40eaf188d4b',
		securityPoolImplementation: '0x585f2f0fe8227ef3c29ef3ece46fd67d1279631507b010ee8674e22b7131ca06',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xc5642f563a5e104ceee3826bcf24ad6c273e35c8d069847ebe4fe9bea75b2695',
		securityPoolImplementation: '0x8a7b18192a908c90671f6109e99e97f8c1f618afd6b5c669a94390fb3a6eb15b',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xb98f8acd36cdb3afe06e6bcecc87e54988c67060a2db1aedc87ff93e883c8e66',
		securityPoolImplementation: '0x701b62d3462edfb8214055af34833236602812e2c4601d6b2ba29962943c1d83',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xd599cf52ed4f6fb7289e88cb14da42f1cfb99d829454e1b4e0f623fe3b3f6c6c',
		securityPoolImplementation: '0x38a0696db376eb8994dff61416ba81761d7470a9ba368ac8af83e2a1432086f0',
	},
	deterministic: {
		questionLedgerImplementation: '0x44ff56b8e13bf8a0daa61cfd78347d553f14a12b6ae3d7eb5a27fd8a0c07cd44',
		securityPoolImplementation: '0xbda0e77258535ea6dc4518cae8406e6eb8b40e18e3d8b9a061050a6648726b9b',
	},
	mainnet: {
		questionLedgerImplementation: '0x2606091436c651a353551cd259d36be877c3e330ae9a971e7202887e5b8cc806',
		securityPoolImplementation: '0x26433d775780beac8ec2151c59d57b92c9ebee0d28f3fee3abf570584a6fe679',
	},
}
