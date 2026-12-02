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
	questionLedgerCreationCodeFirstChunk: '0x47b059703c994d048503948648e78a2724976e140a34df7afaee49ef55447e12',
	questionLedgerCreationCodeSecondChunk: '0x1e16b304598e9e4076258d914ecf19492641902b6b9753152ec9bb2008be73ed',
	securityPoolForkCreationCodeFirstChunk: '0x870146cf9eedce5ba417081b296d3a3d830d4027a30ae4e3dddc02f567add4dd',
	securityPoolForkCreationCodeSecondChunk: '0xede976e631fe1926a148fb5a84e2464cfcb68158ccb6e8f04ef5a78b8f476310',
	securityPoolServicesCreationCodeFirstChunk: '0xb84675d2005f69b27ea740d686f00012f60ba512dc18611fe0593f3a4e0a5bd6',
	securityPoolServicesCreationCodeSecondChunk: '0xb99a227abe179c3c8b002ba50f71fbab244b650b82f6504e1e65b8fe99ad7aeb',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x0758eea9c537020a2135fb457c1fd6fe3777b902b94019216f14f58632a117ac',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xb3e210312ffdfc02e4d0d23a3acc180456f46b8fb6d2a7e00f486cf125ebe9e0',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x1f9a0cb77a2f8dca1328816f70704533cfea066063297ab37ca4401b3a31bafb',
	securityPoolCommitmentIndexImplementation: '0xcc3e4de5d00e44af5b4fe93fcca50f3c2234832d66c9d3a09e3d4ba236276c4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x114c0ca15f5fb27d55a1a88a18d68fd40e0081d4f86476bbd493dea9e6f74d3e',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xdccf80b27fb9e83cbfb5e8faf5c0539091b583509fbaf83da43fdd5c51bf90f4',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x9a484d1a020e92f9f4e9c64f82cdac3c245b4101d67bbb9dc9eca861500a7111',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x5356ad8b7a798d88404b9c15b24aa086390d583ccd8af6a3c18f38f0e81ce536',
	},
	deterministic: {
		questionLedgerDeployer: '0x4b62aecef18b1a447ad0c423e0aa0f7518672afd118b2ecf756592845076f37a',
	},
	mainnet: {
		questionLedgerDeployer: '0xc5c3add915e4fd7ba37c6dee5114d0390a4451625fcf4b6d6f37d10a1cf17628',
	},
}
