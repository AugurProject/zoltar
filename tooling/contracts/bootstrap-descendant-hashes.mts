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
	escalationGameCreationCodePartOne: '0x185f34961c66418f4f9e216d4ad25ea0650f2dfe0daec16e586fb3011dfba20e',
	escalationGameCreationCodePartTwo: '0x7a165f49414a49a938822e132474d5bcdd10c8785721d8f10c33eecb51502f55',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0xccca13140fbdd3a2843343ee3549e2ce8f438bee14542af198d9f2c60fad2630',
	securityPoolAuctionCreationCodeSecondChunk: '0x1a538ad50be4ef7f4bd47c83e92e2acb4c967f2e7bcfe24fca1d0e1e8373ec67',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x61b4d0d26d6d97d89021a6f9c4c0aa6a3fc911aea2656ce3fc4a166143185283',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c8be17008dd580d0319cd929bfb78c2975028ea3247f948d6f75186b83f494f',
	questionLedgerCreationCodeFirstChunk: '0x934da2f25d6efb19f148602d4f3da534942cbed42b3599fa3c4e50bdff3a7cee',
	questionLedgerCreationCodeSecondChunk: '0x2458c1af1e8250d361683a3c33c3234b2302ed6e81f0b22da2e212f6e56c94b3',
	securityPoolForkCreationCodeFirstChunk: '0x73856c770b552c60f01f3de930c2148a0707b3a2ce027e25a6ea746d33a45387',
	securityPoolForkCreationCodeSecondChunk: '0xe6cfef7d314d978083b1588637f547be8b21f30ff6b46a1f83b6630ad4c32da2',
	securityPoolServicesCreationCodeFirstChunk: '0xc75f5e6d8ac58faace68034bd58910746f6983acaef1187fc0d46e58e286e4a9',
	securityPoolServicesCreationCodeSecondChunk: '0x46580db74ee68569f01c11d601a714508524c9fd99f112e2195e1e15f2b173a4',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x60574f11248499708d595d1275849d198571394822749ee8d66b9d3273b53389',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x1b9e0076555fba1ea8bf60f791c60a2db4e92b7d6197432a70b29628a99180a9',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x40f8a5256f93d34538ceb3cf514ec8aab708009a9bf75471ba95e8e38fd0f616',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x3474a54a389bb6b8444d546395482f804e92dc272cbbe5fcb576b070b4f84a53',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x793ce0595594cc660e6aeada5b3febc93008538277cabd286cecae43878bf2c8',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x7b51f8b9c2cf7546a99f60b13e488fabfcad7416439afbb8b6f0b1b19f82f221',
	},
	deterministic: {
		questionLedgerDeployer: '0x51ad4e5eb0b5d29d0e690b92921b274cd30af14e2927252d0d4fa1c402ebffa3',
	},
	mainnet: {
		questionLedgerDeployer: '0x94f66948b2e1c8c295e725a8ec62c2116b21178a060c5d9f40c164ef8a956cf7',
	},
}
