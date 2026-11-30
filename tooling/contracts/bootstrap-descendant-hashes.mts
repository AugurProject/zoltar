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
	securityPoolCapitalRepairAuctionDelegate: '0x01a62f9e7e01e3853d81e1ff1f53a6a8f395773049f5eee3185e2825b1104454',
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
	securityPoolSettlementBookCreationCodeFirstChunk: '0xe5d345f9b793d8f3b406f0a3810fe0fbc1b667e3c3094cadb083c38d8499f203',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xd2af8724c4213dec066ff6ccee5326a9dcdf929b7b8e896973aadf4111303471',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x7515633543e5e855424ac5bcb3fcf8bda8b43c7d6da20a15dae4db97eb76fe57',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xc13fe0755a748d86da49a16ee95fe7a73ff539ef3d7a07e98b68e98ba66c0792',
	securityPoolCapitalFeeStreamsImplementation: '0xf0b67874988b64b4c0fbd7b271d4a34f499d5ba4de0967c964052b51d5440181',
	securityPoolCommitmentIndexImplementation: '0x754a4575f93c826637364828c3d0b0c561d15e3dca8cceadda4b2b507b4b43c2',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x2e57eddc5bc4f2308dc1fa6176238540e706ec8b71ed1e9495326263b64ae38e',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x12b25788bf824bbacfbb0e9e1361b2eea9feae08d8333c3330f03c03ffbf9cdb',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xdd7944db2d780a92278e5534a77845daa79a39efab421f453f4adf3bb0a4b23a',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x6e7de209b35cf4d8c12df69f7a679db153755e9407fc56bf3c72b91cdee58269',
	},
	deterministic: {
		questionLedgerDeployer: '0x08ea0c0e9951d26df0b97e3d259b2faf0a1be0b54adc65d0f5cd3ee04a6d5cba',
	},
	mainnet: {
		questionLedgerDeployer: '0xaf8088b3fed309695d1643623e6958a3bf59a9b8cef7c29762889b438b0e9074',
	},
}
