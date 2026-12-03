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
	securityPoolCapitalLifecycleDelegate: '0x7cee9189ff3d9ce934ff3281953aef54756fb1ca7777383adcad53dd729d9b51',
	escalationGameCreationCodePartOne: '0x0dc581d425a9bfd6c223294a2b8e98286b4a3731a43094b4218e67b6befb8a1d',
	escalationGameCreationCodePartTwo: '0x173dc7bb3ea39bf51dbd997e5d48b0744edaf30828ade066d778a5f5933c79ae',
	escalationGameProofVerifier: '0x5aa6504d64b29c199426476a35cefc3da39ca1d6d170b7938b3476aa539a4f89',
	securityPoolAuctionCreationCodeFirstChunk: '0xccca13140fbdd3a2843343ee3549e2ce8f438bee14542af198d9f2c60fad2630',
	securityPoolAuctionCreationCodeSecondChunk: '0x1a538ad50be4ef7f4bd47c83e92e2acb4c967f2e7bcfe24fca1d0e1e8373ec67',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x61b4d0d26d6d97d89021a6f9c4c0aa6a3fc911aea2656ce3fc4a166143185283',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c8be17008dd580d0319cd929bfb78c2975028ea3247f948d6f75186b83f494f',
	questionLedgerCreationCodeFirstChunk: '0x66b605b62bfa465a70f60ed35778a12064f3cfbe724cfab8120ab09f086bd407',
	questionLedgerCreationCodeSecondChunk: '0x7149a7e379d3aa677113c364979c61089c63402981dbfa8f5da6e56ba2d29345',
	securityPoolForkCreationCodeFirstChunk: '0xf476363f9d3531657f437a4ac40a577a4c5fbd701a4120e850053bc1b604b80d',
	securityPoolForkCreationCodeSecondChunk: '0xaa86b865fec7125e23cfdab688c3ae7a27bf1d4e7aa1f53edad901e9cf0a5d5a',
	securityPoolServicesCreationCodeFirstChunk: '0x8e0b8d4fb78cdc845d6180c9c8f937dee89794a0d5af42942f82e39156b69e26',
	securityPoolServicesCreationCodeSecondChunk: '0xa05cc0e4f9e29e7f27cd6ce307ead7848054341697f319916fa7788f52664ab9',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x0dd1af75a0bcc34ccd9df04b7a6a530f24f91769d697434ff3bb3608c2127251',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x959f4b463ebd07579ac7979331f20c4568b9678d84a04f80f03813cd8978b765',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x7345c4e71341101be042a0b4d869d98c669c1551342ee0082d2739fe486a1f8f',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xfb4535baafe76adf3377035e67b36decca89c8fab675f34df8d292296c67b7c9',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x4706e0e5d5cdb47ba212ce72028d02bf1bdb86ff1964a75eea245b1f3264eaa2',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xed3f463b00461d3984f83b150e1ce4994bd35a30016c874dde3caff8562df2a9',
	},
	deterministic: {
		questionLedgerDeployer: '0xaef06690006c6a68fecbd74b873768a49c160a912edcbf7bc0cd4afdee14a850',
	},
	mainnet: {
		questionLedgerDeployer: '0xda05c31a2d4ff5366423bda2a063d99b77fe6c52c173c4de2bb9eb3701b73dc6',
	},
}
