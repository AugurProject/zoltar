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
	escalationGameCreationCodePartOne: '0x2e1fdb9b195ae0814b3423bc8d51c79ec2ee0d7f0aeb1d57d4e39c207d6c7ee0',
	escalationGameCreationCodePartTwo: '0x2402819c120b31749f4316e661c7b3d651cfd4c91a137259fa87d0caca66e008',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0x9a61e2583481e21a2e86b33ca81dc0b416526570b7426b8b0188d179b8c940c9',
	securityPoolAuctionCreationCodeSecondChunk: '0x79975d938a1453d98c98241aa7895f6e56b48c4380c4140fd6513827998c935a',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xc2df4cf7075e2e1a31b2d1407ad843634e4e5e32ba0c19199b0dbe50b0cc221c',
	securityPoolCapitalCreationCodeSecondChunk: '0xf934df623a974517f61d1107006eca9bf41266761c76cc48adf603de3620468b',
	questionLedgerCreationCodeFirstChunk: '0x4b594ae8af1e052475f4fa2f92ecde6e7df85ec077fa199780090a10d228fcdc',
	questionLedgerCreationCodeSecondChunk: '0x9afe95d23754fc3356795ae11cf72d0416cca7d1cadb490ff1ed2e6c61d37119',
	securityPoolForkCreationCodeFirstChunk: '0x6eb06d0e69ada84be92f25c4d71f112d5c7b059c08d1c6b59734dd945050ca82',
	securityPoolForkCreationCodeSecondChunk: '0xa44f1f169e5113cb616f79405d7e54ab492a2558ca3ec1b21ec3461d4f5aff26',
	securityPoolServicesCreationCodeFirstChunk: '0xe61af501fea8bfb7f80c130fd75c297e14ca69b876f9978e004e98b1d051b3e7',
	securityPoolServicesCreationCodeSecondChunk: '0x10afaf8fa03adf17dcac886e56cd6b2b3c77f83f851d4d5abc2debb755561d2d',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x9cc8cad8ff1f46de2e77b7630abfbdd566f138998fc45c36b59b4d4f533fa8bf',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x06e04ceecceecf47443588598cb9a30a2ca3c81e36201de8a45d20c9f45e10a6',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x121360bccc148d59e31a7de0534effbac2d4fa9ea6ae75cdf17abb114d64be10',
	securityPoolCommitmentIndexImplementation: '0x41edda44ef0d81a938c76209d54ef119b358c9ef4df7d805a67a3af4df8a3227',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x0485239f2f568c49ee4b50e4a22ae6c1dc12f1bab13595f4db5170908138ee1a',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xcda8f7b84658671ebce3a0314ff998b185e0c21c3bad6e8af51952abf7f3e0d5',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x65d6db7f0179246e2d10dd96b7d649d40ecf5c3d10b0e2a93a2b7756c463418c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x4bc6486f60d45fc43bb145aad21eee90942a1c60f6b17c93966aeb8d187c97b7',
	},
	deterministic: {
		questionLedgerDeployer: '0xf1a5e89add8427aaea764f216b1f633a5f5e9d373f6c799a7b47c6bec489480b',
	},
	mainnet: {
		questionLedgerDeployer: '0xf14303967cf47609f76eacf4ca784b031cfa240a75da626551098db99dbb83dc',
	},
}
