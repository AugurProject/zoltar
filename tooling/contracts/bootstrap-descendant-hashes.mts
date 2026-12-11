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
	escalationGameImplementation: '0xfc2e139ed23772dadd96990f139e0139e8691d45c51862bb6fdfd0baed3d129f',
	securityPoolSettlementWriter: '0x45dd30d15097fa74a84253c62c89a36b4ab0f43fd1cdb1fc79a7fe010e461d9a',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xb164c61ee489865bddaec87052ba570e8ab9a751195ed19c3da17b986bc83c45',
		securityPoolImplementation: '0xd54990207415dc2bbb9cd7ca77dee92cf04325624dd6feb0e8e5bff7359014d5',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x231c0e20a544ed2ad99ed876dae547ceea1725d915951c4adb9115d14a5c3acd',
		securityPoolImplementation: '0xfc3d03a05e0ccf3c57664b7721633a863847664876e679ab035f3bbaa80c2ca7',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xb2310da414789244cd3cfeae5af84512314fb3a85bd039006a30d1844cec0303',
		securityPoolImplementation: '0xae3a12c92b006aead2ce5504d5cc666a329e9395723083273ca4829958198fa6',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xe07ba82914802e90f412ac44682465d4a8f305951f3f20ca76046c60f1582666',
		securityPoolImplementation: '0x2ef960df7b9469a992708964f30102d277a342ba947177f6d2c974ee45441f32',
	},
	deterministic: {
		questionLedgerImplementation: '0x31bda21ff80a13bf802a9eb70af5a9cb3f09372e6064521e5ebd2079a97ad512',
		securityPoolImplementation: '0xd4ff56fdc5df1c4ab4bb6f5ae595b3b63a225cc3f59839720226feff41318d20',
	},
	mainnet: {
		questionLedgerImplementation: '0x982ca1d38f072e3e16f0a2cfff43e0db98a2435178f0f18f019285420b77cb15',
		securityPoolImplementation: '0x1939d9985818a26edba6dc2db4df94b88348e2b2c07a3142c06b7fcaba19c9e7',
	},
}
