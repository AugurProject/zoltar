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
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x02cfcafe81c86aa0e600b7eff73a58bf0cb428dc05dad1fa1a9e64c115f8f5c5',
		securityPoolImplementation: '0xb2a6b7f30e7f338c03b837d56b1ec57ba8cd6c6ae439052ca17faa72cde1f2ea',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa452cf3fa7f0f3cea6c40993d8c397a79296b3daf5769b7a1e6d30ddbad5d476',
		securityPoolImplementation: '0xf49805295975e37adc2c6fcb0110e33c3506a5af02b40a255bfbdba99af0b43c',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xdbd5e867fb0e07e95ea24d2230ec5478643f35cab70e0ae23b04c0b29022c8d8',
		securityPoolImplementation: '0x6ba2a4d2ebc12f6174e7a2af5d509db9c50bb62c9078e8635e67ed5ce263909b',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x1a524da90905e482bb555c5a7b288ac2c8b48648efc29f3438b8a286a5b9544e',
		securityPoolImplementation: '0x41ce53776b40cdfbc389d863c6f9bab16059e13489df595336a9760557ca1e42',
	},
	deterministic: {
		questionLedgerImplementation: '0xa0cec4e50a78b105564210dfd79b01303b20d76d77caae8d2f0f2148a008d51e',
		securityPoolImplementation: '0xbd4d537ad750356a4fd45d1425b79837daf390916a8e45465e6615febf631124',
	},
	mainnet: {
		questionLedgerImplementation: '0xdb6982b450542e942adc98270617ce0ca815487b6a377f6172c70cd950849b48',
		securityPoolImplementation: '0x44ece7906763756e9a796c32efde7661c18ad5c0e0cc44b101b23edbf11c1f71',
	},
}
