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
	securityPoolSettlementWriter: '0x8657c08d06c8592179aeb1a43f3cbf2830b86fea0e201f20818c2e6fa18a8a40',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x716fbf4a4053801126d9654540407db2cb79c324eb7b7886a989cdaec1a350c9',
		securityPoolImplementation: '0x4a6804e2b7a3cb8888fb322b116ee265368cc56e4a54a9ccda3846fa575d5511',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xcdf83ee0f204b213645e3f7b15acbf371d91aedf47e1f49e4879f47e67f41dd3',
		securityPoolImplementation: '0xe59b51804597bfc8e1892a2a3dd8d838984a2888945cc8d0d69975fcf51e9a11',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x02d861f1d9b85324f51e9a44bc5900abc1cc65ab2af9cb259c37b3e8dae68ed1',
		securityPoolImplementation: '0x6b84dcd765e91fece0a80954fe0339cd9f332527a649dc0cb8204fd89abb3940',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x4522d306450b6f534d613686ecf2370e759a9d8e5e857efce27aa3a159025ad3',
		securityPoolImplementation: '0xd84f0bcb067a70a4a1cc66b7d34d603a3c04a4159c691d4a840240c325c3213d',
	},
	deterministic: {
		questionLedgerImplementation: '0x21976b4c04802bde3250b9dfbfb663cdbefd6102e0a5c10d906e0aba31a076f0',
		securityPoolImplementation: '0x6a0e8007c2f79906a40b5dcf53d004bd873f43ca371dee3a2b42c04b6ccd581c',
	},
	mainnet: {
		questionLedgerImplementation: '0x0f4eca4ecfb3f1006a254ea878eb0763b0ceede350bc64a0cbffaeecc1b287c3',
		securityPoolImplementation: '0x736931e650dab6dfd0a87a34e0a942df04f89d2c4bf093a7e2ab627e888548b0',
	},
}
