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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x49fef009214ff9f2ff7b89fb39624f353da4e37394dd0f64194ee94b008f12f2',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x941c4f27cca6592140091c08487b248b2d300ebefd5649e1a3d39909262ecc46',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x121360bccc148d59e31a7de0534effbac2d4fa9ea6ae75cdf17abb114d64be10',
	securityPoolCommitmentIndexImplementation: '0x41edda44ef0d81a938c76209d54ef119b358c9ef4df7d805a67a3af4df8a3227',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xb4b2350a1e3554d8f1913d0c46ebb9590d4dcbf8f78d11e8b92f4b0c1da87549',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x1177ec018b1dd928cc07c7e659ed175db17a740d21e8ee0b36eea996f4420c36',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x147e399d87291497654ef86363f3d527cd4eea3af4ba69359d638b74d37c8649',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x27f056bf1f24a510adf14cc946fe6d143b61e02f7c3e8361196f8ebbc270471d',
	},
	deterministic: {
		questionLedgerDeployer: '0x25cb85a4983e6569dc9977ffa6b3eca9d169671690ae9f72ee5e32634e7d28ee',
	},
	mainnet: {
		questionLedgerDeployer: '0x0b4b8255cfbc34be218cdc517e021b8b51882c4f09ced2e26c551840fb727f52',
	},
}
