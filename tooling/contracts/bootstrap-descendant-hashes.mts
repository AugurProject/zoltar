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
	securityPoolCapitalRepairAuctionDelegate: '0x17f48cd875260775d5a46c5c5f02d26d4a3d8c46c6479410e6becd5eae3f5e8a',
	securityPoolCapitalLifecycleDelegate: '0xd561fe17a80bb2a79eaaec0fb9745bda1709d3693b83338d7bffede4e4e898ad',
	escalationGameCreationCodePartOne: '0x5517a98c6154f6b3a61f9968e274f2acd59a873bcfd739adb0011a303a3c3404',
	escalationGameCreationCodePartTwo: '0xe2afe86147db8fc8d7d9a2d270f219d8e4c178af5fd86701ed82d8fa3e9f64c1',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0x9a61e2583481e21a2e86b33ca81dc0b416526570b7426b8b0188d179b8c940c9',
	securityPoolAuctionCreationCodeSecondChunk: '0x79975d938a1453d98c98241aa7895f6e56b48c4380c4140fd6513827998c935a',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xb7f784d2a75ce2de353c365206c63ab48e5c39254adf5cc9f6c058968709debc',
	securityPoolCapitalCreationCodeSecondChunk: '0xfe0dbcc12a7ad2a2b997185208db2111ab80ad99c423b20b4bb5523dab35e8db',
	questionLedgerCreationCodeFirstChunk: '0x2aecba6796aa0d7516b77ba3b0b823f26da27ccdb0f19b716a134778d6b54067',
	questionLedgerCreationCodeSecondChunk: '0x861100d92d538483c902df4ecdc0c33129c20ea56c2e8d7762ce2bc1638bb61d',
	securityPoolForkCreationCodeFirstChunk: '0x31c357cdc98cc38b258a0f7c585dcf0768dbda90fdc8f56367e399ac74015083',
	securityPoolForkCreationCodeSecondChunk: '0x3781dcbc6501bd137a23b0bd12c375713920d027d5c46892053f2ecf3048491c',
	securityPoolServicesCreationCodeFirstChunk: '0x94421463ec0a98d3abbd6701805c8e8cd64bd86a86fe1d848bbc2bf663cc0c29',
	securityPoolServicesCreationCodeSecondChunk: '0x3407c2eec766066b2f2e0503730fb8244f05b73a9a058c9bf7fe9c364f494274',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x9671ce714fe6217aba355f9a6b12bbd369db1c6a99305bba0c35943125cc01ef',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x75a37b4d909c2490316db786de80a71a78fc0279162a07a1769f6c5757329c91',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1f9a0cb77a2f8dca1328816f70704533cfea066063297ab37ca4401b3a31bafb',
	securityPoolCommitmentIndexImplementation: '0xcc3e4de5d00e44af5b4fe93fcca50f3c2234832d66c9d3a09e3d4ba236276c4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x707c041f845df67919ec4547b5bf958a8b2be6cbc68bece5463da1f908801a41',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xfb7170f4d480de15ab2af827232c436cc6e4849e0cf94451bc9b21e7442ed05a',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xc837d4aee324a04edffe0aec9bca24fa1c1fc324869964ffcabaeb794ed6c6c2',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xb82152ac9f2a2a745efb1a8d74cecdb60dc45bd5b3bb4b3656f576e25833bc28',
	},
	deterministic: {
		questionLedgerDeployer: '0xe3611a86f80102371159069bae738f83f59a615621bfc5612f803ca5bc49cc2d',
	},
	mainnet: {
		questionLedgerDeployer: '0xa22473c3cd97f281bf63da5406d6d0ca6527026c0111d4b7d3251a0be8b01165',
	},
}
