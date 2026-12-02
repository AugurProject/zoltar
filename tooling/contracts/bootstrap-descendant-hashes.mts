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
	escalationGameCreationCodePartOne: '0x99ac69120ddfc89afdde3d7d2a28d3efab588e03abe92a889207687925eba2a3',
	escalationGameCreationCodePartTwo: '0xd51450e098f73a6174e16d7161cf8e437d12d4f52b449bd3ab49fdfa518c9242',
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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x966f735527cb6b8047a824104f05f0ad870d8290a053694ae4f008adfec44d54',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xef5506dfe663dfd66a47b5fc71724c4209773be333d23076246c18b71cde3a7f',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xaa0058ecc943283fa03f9af1efdfd0e0afd732681951f00a174fd0e2f3b654d2',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x051daaf0343652520e0967c1fae6dc340c2c1c38874f378b4e5b123178186024',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x370efebb730698c9653700a3fc64d537702b85cbe84d7f01c2fba814f66ab8ff',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xe8fe655f82b2d9e34785b8bc90e0a3c8f46f9c627571fe2073bc24af26a77521',
	},
	deterministic: {
		questionLedgerDeployer: '0x091b99ffd8bd280460b4272a158d7312bf0710bd7c0aa20f3c00f28fc3b917de',
	},
	mainnet: {
		questionLedgerDeployer: '0x92cea04f9a8d0daf228019ac6869cf1e58e3b6dce2030a71b17bf412935944ba',
	},
}
