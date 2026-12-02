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
	questionLedgerCreationCodeFirstChunk: '0x2aecba6796aa0d7516b77ba3b0b823f26da27ccdb0f19b716a134778d6b54067',
	questionLedgerCreationCodeSecondChunk: '0x861100d92d538483c902df4ecdc0c33129c20ea56c2e8d7762ce2bc1638bb61d',
	securityPoolForkCreationCodeFirstChunk: '0x9ddc85de776bff1fba1fbcf31d0b865e5e80a0e578cbf05d297de7491cc5ee71',
	securityPoolForkCreationCodeSecondChunk: '0xd763e84fb8bfe25e2325bcbdda8065cb972945353ae20c4d196cec5d36911081',
	securityPoolServicesCreationCodeFirstChunk: '0x89518e137bedc845a242669853b111c82c551438cfd3fe5d0be9dd2ca41af74b',
	securityPoolServicesCreationCodeSecondChunk: '0xa8359662b01a6ee78bbd694cd9140492a22f06dc0a602c223b918c76643661e3',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x50189b1f0a96cc343a877880df80b1443de697d049923431e8a28c67480a6cf3',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x5fefa2ff7687d9be5ab291c600184f97c79b90a6e88fddf08b6f1ec4cf4184f7',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x121360bccc148d59e31a7de0534effbac2d4fa9ea6ae75cdf17abb114d64be10',
	securityPoolCommitmentIndexImplementation: '0x41edda44ef0d81a938c76209d54ef119b358c9ef4df7d805a67a3af4df8a3227',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x47d48913dd1e33adc3096dab64f82d18b13ff066ef451d463d7a15158904b0a4',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xedb04ed886672528cfc090fc9949fcca0936fd0fb158bf313e24a452387684aa',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x69f3defd99140e328c80b564d6b265591a5d0dc71b2ec3c5c782e99e7304ecac',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x144554cc256d73dcafe4b82a79503b2314474d363f33e375159a85af48bb170f',
	},
	deterministic: {
		questionLedgerDeployer: '0xd35cce2d780bae9f3efc009b7112e6da40438a519407a7841571bd5468b29417',
	},
	mainnet: {
		questionLedgerDeployer: '0x53ed4af6f27f036dc7b5422edd368d0df0c0d5111a27ea1d9248419a54562494',
	},
}
