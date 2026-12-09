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
	escalationGameImplementation: '0x6e1d95c2fa2151d96d97a1b627e51834459f24c52026dd0dc03d92697e109960',
	securityPoolSettlementWriter: '0x4974a8ba072c20db4c9e39185b0d65f0faea392a2b870c647cea2c438b94d621',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x2ddbc9c09e3a5d6b8b060a161a941c69f96d280c69916229efe6322e3e2d0e60',
		securityPoolImplementation: '0xcfa503d193dcb9d229eda4856a0f43cf51a7cb6de44f5f3df2ad466410cacb41',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x19f5ed323c79f87a37eb61061197ae3668580dd8af16896f91324db43be889ea',
		securityPoolImplementation: '0x675c07b6555cc2bbb35d31ea5f25ad9aadbb577405c1d6379e4cefd39e3d95a8',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x8ae5b494e9745436d4f94eccd7cce749271a411f753bc9b893599bdbe9d58a36',
		securityPoolImplementation: '0x7567f24a1535feddf5d8cdfd9340709d917dbdc01175155e753b58d568fcecdf',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xc4db1ad789e153d1c56caeacb79d5ac5645c4e362a8931bdafea877fcefc2e5a',
		securityPoolImplementation: '0x9fbc99e278a4112f9938fcb5cb5bcb44667d13ce3c7c0d1ee21904d1d428b706',
	},
	deterministic: {
		questionLedgerImplementation: '0x59667cbc4be9b70eeabdab37e6b28525887975fd9e47a0e9c0f30620dea18d26',
		securityPoolImplementation: '0x3bed3c5691e25de6ad56dad4d7d6a9939f269ada7881a6aa215b455519970e6e',
	},
	mainnet: {
		questionLedgerImplementation: '0x5f2897589575e8fe04adcd7b5e039ad7ce93f702f52b7130b01b342f121afc30',
		securityPoolImplementation: '0xfd07bc7debc5432afa74cdb51a303d5f267650957831eb262d7bce5f0bb1b18b',
	},
}
