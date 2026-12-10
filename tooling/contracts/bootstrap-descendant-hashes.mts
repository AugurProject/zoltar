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
	escalationGameImplementation: '0x3569fd976c474f57c590cd53be615fa74aa9079c79cb2e702a0813341ef1e559',
	securityPoolSettlementWriter: '0x580e840b69026fcb2839eaa96d3b8aa4cfe222cd9f91241767eb8233ba76b197',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x72b8f578729f8a5b5730deda8732eedc27ad16f26640604b6d989a8ca11e7499',
		securityPoolImplementation: '0x85d95f36612928663c7875b85d48d131672665026cab7419bc2b390b602888bd',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xf0496468e4c24944ad9b7bedeb2356bf846e9719c4beaa53012d8ce84f8fbdfa',
		securityPoolImplementation: '0x7be9defc05fb0ae12f5b4ed030a930f5827405e4c0a56854d6a415667414ef37',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xd29b95af80d6c8c8f17c0a47d8b8d8bc7b07deccd80d83a6ab45dd591f80fe2c',
		securityPoolImplementation: '0x0b91bd843450389f0f86d27554e3d5c5ee12dd75337281b9d6b103d63ab984b7',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x6b7ba8cc8f70d2585cfbaa2ab1491b4d054b9d0c6a93b3aee116ef0d3cb96d6e',
		securityPoolImplementation: '0xa6a96737ecf3d0e39f6bb1b247d8d13e3b314712be2b440bd29418a4a431a968',
	},
	deterministic: {
		questionLedgerImplementation: '0x99dfb95addf38d90cda8c5d14e884b3669e22393415c6f340bd49d002a42ff55',
		securityPoolImplementation: '0xb63578efa83784a063c327bf7f66e81e27114060d3984419581a027752f7cc7f',
	},
	mainnet: {
		questionLedgerImplementation: '0x105cd03d0a061021653fd7945dc817d105879bbd3be23e45b44bbe225c828b34',
		securityPoolImplementation: '0x29d586449372c2a784380f9da18f4073f0f08ee9e698f51b2bb2c5d619d41b7b',
	},
}
