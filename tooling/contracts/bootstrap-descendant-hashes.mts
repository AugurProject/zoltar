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
	securityPoolCapitalRepairAuctionDelegate: '0x03eb6817c81ce99ce3924f9ded5534292f51df392ac66147fd02d42c98286c6d',
	securityPoolCapitalLifecycleDelegate: '0x1064082b1d293cb156b2ae2f9826460c29b4c864178c3f9d0f00aaeb61f56b95',
	escalationGameCreationCodePartOne: '0x5517a98c6154f6b3a61f9968e274f2acd59a873bcfd739adb0011a303a3c3404',
	escalationGameCreationCodePartTwo: '0xe2afe86147db8fc8d7d9a2d270f219d8e4c178af5fd86701ed82d8fa3e9f64c1',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0x9a61e2583481e21a2e86b33ca81dc0b416526570b7426b8b0188d179b8c940c9',
	securityPoolAuctionCreationCodeSecondChunk: '0x79975d938a1453d98c98241aa7895f6e56b48c4380c4140fd6513827998c935a',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xc2df4cf7075e2e1a31b2d1407ad843634e4e5e32ba0c19199b0dbe50b0cc221c',
	securityPoolCapitalCreationCodeSecondChunk: '0xf934df623a974517f61d1107006eca9bf41266761c76cc48adf603de3620468b',
	questionLedgerCreationCodeFirstChunk: '0x47b059703c994d048503948648e78a2724976e140a34df7afaee49ef55447e12',
	questionLedgerCreationCodeSecondChunk: '0x1e16b304598e9e4076258d914ecf19492641902b6b9753152ec9bb2008be73ed',
	securityPoolForkCreationCodeFirstChunk: '0x6eb06d0e69ada84be92f25c4d71f112d5c7b059c08d1c6b59734dd945050ca82',
	securityPoolForkCreationCodeSecondChunk: '0xa44f1f169e5113cb616f79405d7e54ab492a2558ca3ec1b21ec3461d4f5aff26',
	securityPoolServicesCreationCodeFirstChunk: '0xe61af501fea8bfb7f80c130fd75c297e14ca69b876f9978e004e98b1d051b3e7',
	securityPoolServicesCreationCodeSecondChunk: '0x10afaf8fa03adf17dcac886e56cd6b2b3c77f83f851d4d5abc2debb755561d2d',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x1266cac66fb2c73e1f1ff447bfc99338389614b3b2fa9600bf331ee691712ef5',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x1f990792d5ab3c5bbec9e5372ca0238f62c4a54ce27c7ae5c4bb4617139b3484',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x121360bccc148d59e31a7de0534effbac2d4fa9ea6ae75cdf17abb114d64be10',
	securityPoolCommitmentIndexImplementation: '0x41edda44ef0d81a938c76209d54ef119b358c9ef4df7d805a67a3af4df8a3227',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x7da07df06eac596c243ba529b0835becd2ea9f79148cc418fd2d749deae6270c',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x80d65fb6fa53abb429395ef52ece5a44a805b79c3dafaa0ae0982a61bcb2fafa',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x1fb17d8e9578b4d7c29f32d64b6db4387e23bc86e468627548e378c874aa07b3',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xa632bbdad958f176942e7b7d8b89d2499ce8450fdcec3179dfd8142694517324',
	},
	deterministic: {
		questionLedgerDeployer: '0x80cf6bf372a4434fbcdb6597c1c29d0fa00feb57939a195706b4fc0ec42fe4fe',
	},
	mainnet: {
		questionLedgerDeployer: '0x97d2e3368829a55e6aaf94d335db37bce48d773e84cfd759fa03b71ff98688d5',
	},
}
