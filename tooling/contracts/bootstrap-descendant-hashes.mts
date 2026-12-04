import type { Hash } from '@zoltar/core-shared/evm/ethereum'

/**
 * Runtime code hashes of the contracts that protocol factories create on first use.
 * `sepolia` covers Sepolia and any chain with Uniswap's published Sepolia WETH;
 * `deterministic` covers testnets whose WETH is the deterministic WETH9 deployment.
 * tooling/contracts/deployment-runtime-hashes.test.ts verifies every table on Anvil.
 */
export type BootstrapDescendantHashProfile = 'deterministic' | 'mainnet' | 'sepolia'

// Every descendant except the question ledger deployer hashes identically on all profiles.
const PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<string, Hash>> = {
	securityPoolCapitalRepairAuctionDelegate: '0x16991d44200de7d38c2b97e8c191fc354c5d545cf28435007ca9356e71b4db09',
	securityPoolCapitalLifecycleDelegate: '0x5f537f7dd000471b76ec97b646cacdc8938b58456d22841e257f9326466e5209',
	escalationGameCreationCodePartOne: '0x6a017d43c67d22277cf4ea975d06f7e0364c22452b8b4cbf4ed0f65898c4a4ec',
	escalationGameCreationCodePartTwo: '0xb43db4fc4325a52516c42dae93be5fbe754eb8dc778150e5d28a7fc1fe541e3b',
	escalationGameProofVerifier: '0x5aa6504d64b29c199426476a35cefc3da39ca1d6d170b7938b3476aa539a4f89',
	securityPoolAuctionCreationCodeFirstChunk: '0x3fba9f0d9abb9b5c82d1fa2a87262baa7452d401ff1177a76d88cac6fe6a9901',
	securityPoolAuctionCreationCodeSecondChunk: '0xc4d9368a7b63100f805c94f8b4f6a38f63f8ec6470c4ceb9e997c041668fb825',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x61b4d0d26d6d97d89021a6f9c4c0aa6a3fc911aea2656ce3fc4a166143185283',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c8be17008dd580d0319cd929bfb78c2975028ea3247f948d6f75186b83f494f',
	questionLedgerCreationCodeFirstChunk: '0x66b605b62bfa465a70f60ed35778a12064f3cfbe724cfab8120ab09f086bd407',
	questionLedgerCreationCodeSecondChunk: '0x7149a7e379d3aa677113c364979c61089c63402981dbfa8f5da6e56ba2d29345',
	securityPoolForkCreationCodeFirstChunk: '0xac5371c2b77bd5a7364040d0cdc283bbd843e6961cb5d19e9b38ea2154fd5f40',
	securityPoolForkCreationCodeSecondChunk: '0x4b1b3bd5f361a064ece4b8ca40bd53ae9ed6eed64dca2a1be8027a2c7b265f83',
	securityPoolServicesCreationCodeFirstChunk: '0xbef1106d40eb04317ee7b96027b1fa5b0e7e50f163a2a6ff0ef5e7cfccf5f9ff',
	securityPoolServicesCreationCodeSecondChunk: '0x5c4089854927ff64d88a32827bb74d666b76c2ab481af6a71402ffaf849e925b',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x9548bcd28fb4d4717f20a38a528474ab19a1af2d0d6c572505558d7415e0d4eb',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x1a28451cfccb95987a927289d1257ee70c182409325d74bd2428baec4bc37066',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x7b5462da9c2fdad7e4eb159f39a0a4b4994aafd4fc002afe51d3a25ca24e88b8',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x36e43f399cc5be282a379913362c158da17a98db9736f2318feee028d6197073',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x6b2cb80190672f4566a1f1a74af7b8a266929c432a6fdc2c645403ea3ba9ff8e',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x85385e41dd1064923ef07572b3077ac9a493ade5c32fff5dc4d4d51ecd139a95',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x3c8aee6eb32dc8a55c1f369bcc6bd99400103326a852a403992e1ff68527e7f0',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xf1d399e185629afa336296d86a1fdf9a4c23cc420a41328ced12f4b4f5215b9d',
	},
	deterministic: {
		questionLedgerDeployer: '0x3b33eeacbdd798bed55a66502b3d789711933316e9a3c89fb82c3394cf99fb55',
	},
	mainnet: {
		questionLedgerDeployer: '0xaa771d8bb340a9ad4067792ae39f0a2798a12a39da76fb3513c56880a495bb22',
	},
}
