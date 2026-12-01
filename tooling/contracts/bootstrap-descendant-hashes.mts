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
	securityPoolCapitalRepairAuctionDelegate: '0x2fbd950360a3c512632edf23c082ad78185ca4449c699ac405ba1dd5c474f92d',
	securityPoolCapitalLifecycleDelegate: '0x7e9477024922660fed0ec691b6361a098183b8d09d90214706a299ee906c6155',
	escalationGameCreationCodePartOne: '0x7f3ed39035e44defda625510e5f9e829263839df8d1e28a243731b4f0d043ceb',
	escalationGameCreationCodePartTwo: '0xbe1a0120aecc5e9732456150d6557835232385c8a9dbf9760b0b13c20b8afae2',
	escalationGameProofVerifier: '0xa6d2bd6f60644ae48d54a032facd2363562e53aa7f4d9f34aa046cf83a64aace',
	securityPoolAuctionCreationCodeFirstChunk: '0x084dc19fb88c4c8e71a02be9b6c9d11968c931521f99b9618f2b83b7b562d930',
	securityPoolAuctionCreationCodeSecondChunk: '0xfdc73fc9c135fa6f7a59451d76d9de2ff9479c40d5cf4d606cc690485f37c60d',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x2d5a8a3e314ea0807943e36e1968da0ae03f120a72a0fdbcbf300e5e7608157b',
	securityPoolCapitalCreationCodeSecondChunk: '0x6cc5136e5133d0a372539cd7959a007fde9d3c3e2e8b4e3844e73dc9d458c956',
	questionLedgerCreationCodeFirstChunk: '0xde75f1a9db4b134430811971789883c1edca06401e47547958d8982de4e36480',
	questionLedgerCreationCodeSecondChunk: '0x03f294c81ba02c2d2e5a91cc073718c9a3a6a4e61960fa55fdeb24552bf5bf9a',
	securityPoolForkCreationCodeFirstChunk: '0x547f05b72d21364fd9298ec3e0f6d7a3edd8e3805451ea373e0ff4a5a7d9af48',
	securityPoolForkCreationCodeSecondChunk: '0x92e34683222c6b077c9d05df50b077ef76db76a1b397907a5c1f33a4c861632f',
	securityPoolServicesCreationCodeFirstChunk: '0x4c3e75e3ea8189fb97f066a8dfeed2e0c395838067a16ba9ecd71b61fd78b0c3',
	securityPoolServicesCreationCodeSecondChunk: '0x1515189c66f9a2ae65cd461bdf7832184bfe12232acd63ab79d82c43dcfe74cc',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x420654498055278d4783a7fc00daf368dee7b786ae59f02a2ea0b445dec850d4',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xfa02ae8a6c934bde651e98e161edcc322ccc6c43249f9d2af29291f495baf1cf',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x7515633543e5e855424ac5bcb3fcf8bda8b43c7d6da20a15dae4db97eb76fe57',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xc13fe0755a748d86da49a16ee95fe7a73ff539ef3d7a07e98b68e98ba66c0792',
	securityPoolCapitalFeeStreamsImplementation: '0x1a3063b2d2c985ecb561a17343db7262b232904fb89d9e20a48ad320c8bea1a7',
	securityPoolCommitmentIndexImplementation: '0x15c31f30002e7cf969ab0279729ddc46161b473094ebede095c7d0ff5b97e197',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xe327be4bfba605199ab3fb3f531a6a4f4024ede5ff2d36c7962956afa92ac7a8',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x068a070a9fb4b76881eea63a0dbe23a8d4c52792646181b818cc22c15ee83915',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x6fed7e56941ac27fab31b10ddaf5349e0e50131601c66d822291022e806ecd33',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x22f297af21c8263b56e9c6870cd9b1bf75ed5cb56a120f78592b9e0f8f89fe68',
	},
	deterministic: {
		questionLedgerDeployer: '0xed7e0955b657068f5f3d1ec9d04fc92b87f70167d4430ce300e57cab5e3879b7',
	},
	mainnet: {
		questionLedgerDeployer: '0x46e9a3e2d8c1dab57c89f2ac9d1a16877d16c894b6ad836a55fe708b45412b73',
	},
}
