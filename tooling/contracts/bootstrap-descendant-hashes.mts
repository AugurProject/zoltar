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
	securityPoolSettlementWriter: '0x63834a3ce38f8a43ffaa6042ce3c4a8b456cd804255173fd43694639dd4c492a',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x029625118463c03e3d68550413fb05320077ac65b097a1d5c2a9f6040be7c564',
		securityPoolImplementation: '0x7afe640e589041df8ee5f7d84f5cd5bb9264a2cccf5d7d42204a64462a573bf6',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xc32263f9bf38f0ab50753826f0c3ffe20dcaa49c6c15f56827b5da4597fd33c8',
		securityPoolImplementation: '0xb0522497a6889bb614b3919e04d66a40cf4664f71f55673e14b0d3d0fff4cfb0',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x08f61a45ab75c88274a388d3400ae086b47d7b88f44b390e10ac4ab785b68354',
		securityPoolImplementation: '0xcc95e60a541d6f064242d0303c50734e00fbe05115198e702b8590c7efc6adce',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x44b9905afab224c843ddd1afe06c050a599be2f0ffd69252c17a89e2c1f60e7c',
		securityPoolImplementation: '0x72500bd83fc121bdf410be97b5195ae0f58bf150e17cf3f64349ace541a46c3d',
	},
	deterministic: {
		questionLedgerImplementation: '0x436af3c81bd497c847e5c2afd2e1dd31cc68ab185553aa0b6ca97560648f49fc',
		securityPoolImplementation: '0x0e0dd5dacc8c2939b9371e4a8beb916cd76a6b2e725987b54bc69ab1b7207154',
	},
	mainnet: {
		questionLedgerImplementation: '0x949b20685c3281bf12b8aad016ce6399d7385c4cff74f2b650091912fe346ce7',
		securityPoolImplementation: '0xcde04dad89491975e9dba55e3489b104036bddbdb24ccbe4b25d9338923e591b',
	},
}
