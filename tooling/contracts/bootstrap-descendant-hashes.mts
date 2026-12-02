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
	questionLedgerCreationCodeFirstChunk: '0x63c36254baf4553308907e61b84c01a899c8f002017e461e8f39376296dffa63',
	questionLedgerCreationCodeSecondChunk: '0x12a0955a6c8936c14191581e914548e54da454dcf110b16fb0ed0dcd982a9913',
	securityPoolForkCreationCodeFirstChunk: '0x9ddc85de776bff1fba1fbcf31d0b865e5e80a0e578cbf05d297de7491cc5ee71',
	securityPoolForkCreationCodeSecondChunk: '0xd763e84fb8bfe25e2325bcbdda8065cb972945353ae20c4d196cec5d36911081',
	securityPoolServicesCreationCodeFirstChunk: '0x89518e137bedc845a242669853b111c82c551438cfd3fe5d0be9dd2ca41af74b',
	securityPoolServicesCreationCodeSecondChunk: '0xa8359662b01a6ee78bbd694cd9140492a22f06dc0a602c223b918c76643661e3',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x18bfc0786a460b5fdfaea38cbdbf8f0a695b779e341699663bb076cc28652fa5',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x0572f76c05717de5c09e2c071984da083a1faebbe796e961d648c60788f2a80c',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x121360bccc148d59e31a7de0534effbac2d4fa9ea6ae75cdf17abb114d64be10',
	securityPoolCommitmentIndexImplementation: '0x41edda44ef0d81a938c76209d54ef119b358c9ef4df7d805a67a3af4df8a3227',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd598b9190f86fa9dd26b05f1773b612624dd8ee73f9977631c2b1f11cb9ba1e7',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xcc8ddcea8efd52f2dfd01d52874a5a44c1cbc7e3f5ac61ce94f3fb4ede9cf5ac',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x6240acfd69609261bb91e8f64963c0c1c18021f4e94eac37940dfca79812d2c7',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x6f30da4b6bcea67a39742be67bf3d9ff77eb0f1d59b9c7ba32300729dc4c21f2',
	},
	deterministic: {
		questionLedgerDeployer: '0x04938ac9afd9f68b6984d4225dc57105c33911e2d270d8358f80f2ef9b43f1cd',
	},
	mainnet: {
		questionLedgerDeployer: '0x6705d648b9e4d95dff45c819736aba0920229b095d1bbb01d56707afb6a5540c',
	},
}
