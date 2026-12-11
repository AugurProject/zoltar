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
		questionLedgerImplementation: '0x3dcdfe0fd12600dd77bea737af6b879452c4ae8dfa664ed23dc2d73ae9cc3349',
		securityPoolImplementation: '0x44b24a148a1afade30532cf349c78c8465fcf0cc51bcc7af898e85b38275d1f2',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xe6f627f2ba0184b722d7dc2deec780902474fe24b414d04d81c7fd8ce2d34d64',
		securityPoolImplementation: '0x5b7e71739b3503bfc9046bc1d8dd71c61bc516c6d807960366ddb2c2a252abfa',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xfe90d7fb85e5a7e3b65c40f6830d38134131fa1d48d5dd7279e805628fdf45ef',
		securityPoolImplementation: '0x5969a28c706524f9fd908e2654fb368544a4a0fa47d5ab47ff2d744012b76bc4',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x6dc6e198db079ac789d0e85eba67a049fc12d724fd6449bff0087fb4b4c3cad7',
		securityPoolImplementation: '0x698984baa08067d5350d922f1cd7c2a5bce6eacecb19f954013d9a03af70c2e8',
	},
	deterministic: {
		questionLedgerImplementation: '0x87184761dd29383d34a1c761956a5b4071363f810eb6a3e3d27f74380472e418',
		securityPoolImplementation: '0x46badac1307904ada3c884d120fa0fea1dbaf203788ae482f9b154d2170b62ab',
	},
	mainnet: {
		questionLedgerImplementation: '0xf0ed8d45bcb2baa88e852a69b6c4306a31bc016662fe73cc43a9023252efea04',
		securityPoolImplementation: '0xa3b6a44b86200d03de8fa1aad801e32ac537eb1d3cb1cb6c85c6010fc2605918',
	},
}
