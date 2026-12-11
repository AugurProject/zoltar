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
		questionLedgerImplementation: '0x03e3010242a49cec20ebee9eaede2b71ddea03d470981c4095d24134df700805',
		securityPoolImplementation: '0xeccf963e24ac83cf84f0b5492b2c231cf347a2df0118d62a10c244200be607d7',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xb31ff522a9f27bade44ce8296d422106456217590ce0962144404ad2f3c8e7f9',
		securityPoolImplementation: '0x0389d2f1c73d021faac93ef31cd85b7bab805df3bc16e388721d0710417066ad',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3c32a52aaf2b7cb5092dcab3d5bb54482036b09f8333d97a5a389e078aac4d7d',
		securityPoolImplementation: '0xc98a3c2fd053b56e703dbe0470eca219039480117607d7e9b9123f1ee79403cc',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x58d011c3e07e089f68400b4f48041dffdf0eae0faec75615f10138141d730326',
		securityPoolImplementation: '0xdd9a3167ed4396c866a200e7fe88509fcf6aa6ce57ad5a372bcbcfa7a9372c42',
	},
	deterministic: {
		questionLedgerImplementation: '0x2cc5ac120fa8bdbfe618cc1effc16760e5bbc9544fd9fbeb4c01fbdf406e0c22',
		securityPoolImplementation: '0xb5d1549b7b5fb3f65cf65fe49884fa9895c5d1e86f565c9eabfb529d37d294b4',
	},
	mainnet: {
		questionLedgerImplementation: '0x30c0a05a7dd57d0c1f87c0898b8ac902c815c00fe00a88cec662054a1ffcd26f',
		securityPoolImplementation: '0x5b33702dbd7b8a4fa7154344185c66fda958d3efaf68debaaeee5ef16fee28e6',
	},
}
