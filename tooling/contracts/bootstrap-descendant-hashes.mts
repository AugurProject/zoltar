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
	escalationGameImplementation: '0xdcff442203d9052f21137a69abff73da9b7ed628999620db2eb60e5cdbaac52d',
	securityPoolSettlementWriter: '0x580e840b69026fcb2839eaa96d3b8aa4cfe222cd9f91241767eb8233ba76b197',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6ed35ef38b6cc5c46298c411d5f88db9f3f7c26d1e689d39260d3c73f35a00be',
		securityPoolImplementation: '0x485464656eb037c79ef1f8aef8b518d54da34fc13e081828aa76096b22ee70e7',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x4e383ca0483f95a9250acd1abc29aca3a245cab595ebea33134f1aeb12d4dc80',
		securityPoolImplementation: '0xa893986980ea42e451d00601d8ff056402225c2c3a00c576149e5e1f416d6d59',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6dcc7e3b758df596d8af876e76676eccfdcf2ae4af6484ac6e2f6efcdda6f5e3',
		securityPoolImplementation: '0xd06a9f58dcb3be0d02ddd3f4155cc2f7ca6ebf53f8096e55239011899ca0840f',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x8a32e72fa9bdd59e45610e002e7f0bceebd0ace5490875688d3cd8cf70be61ee',
		securityPoolImplementation: '0x8c99bceaa0c140e5926ee44a18eaf2b99b079c33c8b841473aff58431dac797e',
	},
	deterministic: {
		questionLedgerImplementation: '0x64bd086c9c51929fb3af8823b39da7bb594f1be54dbdbd5299a09cfee67fc9e7',
		securityPoolImplementation: '0x18ae12319253c0210402bb32232a66b5bd8dbd148d2bef7126b640a0528ce158',
	},
	mainnet: {
		questionLedgerImplementation: '0x3adbdd8a8aa875401a7021d472e44de6e143ec229522692a43b8696b31cd4df2',
		securityPoolImplementation: '0x67b602160d67bf2ac0b4bda56f927f53da290aa0c6644ee71ca487eccb2b881a',
	},
}
