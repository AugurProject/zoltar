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
		questionLedgerImplementation: '0xf8a35ef516a2ee7b6604b5d225facf9c7570ceff3f439669632f692016535bd3',
		securityPoolImplementation: '0x77f3988ba56f54271fedafa5e61713fead2873e9d42cc9076ec2422eacf314eb',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x13ed3cc179c1f5d8bed5d32a070233abcef37844a21c63b5f1be451e0c5e9e78',
		securityPoolImplementation: '0x0f0781b5495cedce8c168991fd03e95649ddb281935709609dd4471413ba79ae',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3eab0e9cd33c437937ad2c08779026c3d7f769d8fea8e645322c53a5af697aaf',
		securityPoolImplementation: '0x3fc74df6eb44b622f7502d81e93debfd7430837086ee6db95488f6b872e08438',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xfe078c610a60d7225863f4c67df27c8b264958028e32428f632a7943d915f765',
		securityPoolImplementation: '0xddea0e8de46226f818263adb97d1c5bf62f03eba3b2974fab58658bfa351f3dc',
	},
	deterministic: {
		questionLedgerImplementation: '0x383e36f66ca55009ae7f292608c5de993490531a32870a2ed605362a20b57b03',
		securityPoolImplementation: '0xb322cdfea6ea9a55142e8dabeafd7f4893faf5a8faadf131850c82f4f8eca2b7',
	},
	mainnet: {
		questionLedgerImplementation: '0x7f0be468241b20015106296f0a951988cd83869d527020bce57c7f6427df2181',
		securityPoolImplementation: '0xeade3af6e4d19d48593fb51ed3e9b5518371b81f509a0da323075609f59f947e',
	},
}
