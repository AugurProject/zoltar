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
	escalationGameCreationCodePartOne: '0x4d94887f99cad2124aee2ee520605cbc7e4df9355e158bda4115797252dd76fd',
	escalationGameCreationCodePartTwo: '0xf20d39cf6be05b71829312d81da0d0b52a019eaf8c022128704e8758f20da76a',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0xccca13140fbdd3a2843343ee3549e2ce8f438bee14542af198d9f2c60fad2630',
	securityPoolAuctionCreationCodeSecondChunk: '0x1a538ad50be4ef7f4bd47c83e92e2acb4c967f2e7bcfe24fca1d0e1e8373ec67',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x61b4d0d26d6d97d89021a6f9c4c0aa6a3fc911aea2656ce3fc4a166143185283',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c8be17008dd580d0319cd929bfb78c2975028ea3247f948d6f75186b83f494f',
	questionLedgerCreationCodeFirstChunk: '0x66b605b62bfa465a70f60ed35778a12064f3cfbe724cfab8120ab09f086bd407',
	questionLedgerCreationCodeSecondChunk: '0x7149a7e379d3aa677113c364979c61089c63402981dbfa8f5da6e56ba2d29345',
	securityPoolForkCreationCodeFirstChunk: '0xf476363f9d3531657f437a4ac40a577a4c5fbd701a4120e850053bc1b604b80d',
	securityPoolForkCreationCodeSecondChunk: '0xaa86b865fec7125e23cfdab688c3ae7a27bf1d4e7aa1f53edad901e9cf0a5d5a',
	securityPoolServicesCreationCodeFirstChunk: '0xd7ee87e9b0258c4163fb532561e7eb67139127807e0c7c75ec8889cc1aa219ab',
	securityPoolServicesCreationCodeSecondChunk: '0xa05cc0e4f9e29e7f27cd6ce307ead7848054341697f319916fa7788f52664ab9',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xac7efb57adeff95f274efa40b8e8199cc91ea981fad07abd41e586974a3037c7',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x2035c385242cd21ce0f7b1de9492e9c551dd78249f734b57718584390e56d455',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xc61cc905058f09072ab29b1511d264ff0bc7592f0d38cb774eddd8275c9adc39',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xa5722a3f813ecf2a4ce75cb6e3d735696755d689f4c979ea304d55d940c60ecf',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x9e35788fab0991f2d9be7a5f6424b963bde7a80bcc9010e97605f45d7e00c56a',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x7a2df2ee349db681dae9d46c74377c4ff6559fafa5f4f2b68fb946988cfff68b',
	},
	deterministic: {
		questionLedgerDeployer: '0xec9a2e71e3f1e98539e98477d06f228d3db143311366defb99a9279922d76b88',
	},
	mainnet: {
		questionLedgerDeployer: '0x1014f106b6f63895e7adec6006af3ae22b395cd386ae7173fe9351169ad02ef0',
	},
}
