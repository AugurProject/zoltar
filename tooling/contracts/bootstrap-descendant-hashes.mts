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
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa4997ceb1b7788187f716a83368bea62ca09bc1bb083713acacfd70bbb5dd819',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x58b249bfb2d929488eb0e216462eb46d33949d4dca189898d30e2630295823ad',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x3225d4e9045f38eb4044cc242b6dedb2fec18de994e8e32d759d43c3e7a22d56',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x9a0c8897744cee24d9f4842080fcf8c304f3b4cbb3fe8805dedf1934087166aa',
	},
	deterministic: {
		questionLedgerImplementation: '0x71dc3e62e788e75a4044996b6c7e9847c85a667cf45b511a1772bc2110b8884d',
	},
	mainnet: {
		questionLedgerImplementation: '0x2d7d4cf93e7d9dce14ec825ed986a300cc52df61daaf890666157746450fcf8d',
	},
}
