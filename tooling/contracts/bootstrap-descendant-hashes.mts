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
	escalationGameImplementation: '0x164a564c936d007bb8c59135b41059b8a7d24137b71bfb6b9149f610c8f34be3',
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x29954e3f2c441fbf2b4e92e2fed5cfc609ba6d26629ff58fdd2cd9b439301919',
		securityPoolImplementation: '0xb05445dd407f9f246b1537675879b9e3042486b45eabd7ddc61cc494d97ef464',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x1fe7e27e0a7c0c1d8e0f4146af1eaa75e76628a97c497b8d87be3347c1b089ab',
		securityPoolImplementation: '0xe720d2631360f127ecb8611f8578d0cb3e422046acaf6b8b87f7708e4ecdd4a4',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x18a316916d714d6eb1527c5fe98fc909dd9c3e0d3c2db7aa38bab17c418f8f03',
		securityPoolImplementation: '0x0606009f7049b0585ae428281bbf86c4b272467f2b02e4323cf2ddd5f38e5c9c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x966e3d722b4f66d3df38f8d449b540de2a27c019915c5c661f44e17d9c1b0183',
		securityPoolImplementation: '0x7cb1d88afec9eb2e3d3bfb9cd3699585a779061325488c901853966508525e62',
	},
	deterministic: {
		questionLedgerImplementation: '0x45d484560e60bf9a479638fe298f43135c7addb07a5230910c33aa20bfbf7fa3',
		securityPoolImplementation: '0xa9fab4c2314637bebf46acc57ccd21bd7a21054800d25a462144aa8314629686',
	},
	mainnet: {
		questionLedgerImplementation: '0xd6600f3336f4785616d812de19b326732a8f1d816fdf83064500dbfff52fe6b9',
		securityPoolImplementation: '0xd05a410bedf94aa82bee268205bf7b3cc20a612f5432f0dd6b6909d71d689e75',
	},
}
