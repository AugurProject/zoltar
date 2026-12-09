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
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x70ab9f5c651190b02d8e4070614fbe58809a06679a8acdfdf0191efb9ff28896',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa59a5f1e68df3a62ed3825132c4d7a91a4c6c013561543d9d7f035e234df368a',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x5373ce3a7a7812cdb7ae08ed93871e315917be11112f46eccdd6d1408b496567',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x9001d0f88c4fbc09f58da31a8e8ed317712439ab4c98f15a63646a4d3ff77d8c',
	},
	deterministic: {
		questionLedgerImplementation: '0x12975fb085b5fbc292260481678dc2377a8a325df22218cc0c2e7d1794b451ba',
	},
	mainnet: {
		questionLedgerImplementation: '0xe714ab72867e9000922292e7b242b0e5076e868bce6dd22ed47b838cc6881195',
	},
}
