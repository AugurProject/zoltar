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
	escalationGameCreationCodePartOne: '0x3bea9a727116183fc685161cb74fd083f323ae14e7c0fc83c50d45b2d9ff3631',
	escalationGameCreationCodePartTwo: '0x2630f7ba0ac9fe13b8b270764b5e169ef3e834883cf1955d5a15f0efe096be40',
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
	securityPoolServicesCreationCodeFirstChunk: '0x22d629b02bfc28de72ad71857c071cc6822e942c0e10f32bf0fc121dc720c184',
	securityPoolServicesCreationCodeSecondChunk: '0xac373b46f179b1931942861aae20847252253354e3f358eb00d92cacb98ccf01',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x115af46e777992b0919bc5b3830778d7654dbd8bf0b8c4837165c5196864603b',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xa30fedb651628d5eb2a86d920453ba0b18403d845229db8fa7fce67abc24c2a4',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xf169554ebdc43bb20485a40903257602d3433eef6e1ccf8f62629d7831fbe1d9',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xb9d06c75d56eb4b22dae24d20d6f142b9c85629c0f28b7c9491d84164fa290dd',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xfba25d950933ca8310efaaf625e1574ed068824935239c00181604ea24365f76',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x5b0bae33f9ac9757f1bb1604dd313aa8365a2a47ac51b22b10f43e55f3c935ba',
	},
	deterministic: {
		questionLedgerDeployer: '0xd9403c2bc280e5d3ac787cae5a610414441e8a0e96a7bfdee07ab3b650e5030f',
	},
	mainnet: {
		questionLedgerDeployer: '0x13b20e065868b5e58f13741530f2407d582106cf9e9478341642b5a42f1fd6cb',
	},
}
