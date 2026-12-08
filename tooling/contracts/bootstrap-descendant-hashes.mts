import type { Hash } from '@zoltar/core-shared/evm/ethereum'

/**
 * Runtime code hashes of the contracts that protocol factories create on first use.
 * `sepolia` covers Sepolia and any chain with Uniswap's published Sepolia WETH;
 * `deterministic` covers testnets whose WETH is the deterministic WETH9 deployment.
 * tooling/contracts/deployment-runtime-hashes.test.ts verifies every table on Anvil.
 */
export type BootstrapDescendantHashProfile = 'deterministic' | 'mainnet' | 'sepolia'

// Every descendant except the question ledger implementation hashes identically on all profiles.
const PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<string, Hash>> = {
	escalationGameCreationCodePartOne: '0xdfa9643f2e64e79a688e350349f24fe0b548b085d68a3cb228768d95ef5149e8',
	escalationGameCreationCodePartTwo: '0x7c1fe6b599af169ce92f1cf5d55672ea0e781884508133395d348491c379f157',
	securityPoolSettlementWriter: '0x4974a8ba072c20db4c9e39185b0d65f0faea392a2b870c647cea2c438b94d621',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x6e8742b97e880beb8ca2c513144f1451dbf016973c6fa628bda377a2adfa3234',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xcd28ed7ec5bc335918006108899bb20a01bb55c87f867c961c26f594b4bed68a',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x73a8ff4f9b7802ae2ec95dbe151c28633c3de1a087f8065a15bf6abccb3a1baa',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xa3563541989a54343a8e6435a21cf307ea2371b9f9c889eb62498ec9f39e7874',
	},
	deterministic: {
		questionLedgerImplementation: '0x9f9af596a6a0dc6e8d77c1b4708cc7b0dac6d3f683073e1c9dd59d850859f964',
	},
	mainnet: {
		questionLedgerImplementation: '0xf8a417f52377cf22f69fc1092c7475e0679c65f539eed3a027d5ab40f4db55d8',
	},
}
