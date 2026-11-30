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
	securityPoolCapitalRepairAuctionDelegate: '0xaf6a4163e7e37a7ab3957b57cf73aacba4d21208d16faaddded26c26589ec098',
	securityPoolCapitalLifecycleDelegate: '0x471e04299538b50cb4c9ac37ed67775fdd40340a50acc418587d1a3efa68bf43',
	escalationGameCreationCodePartOne: '0x3d1cec663ed627cd55940f4a87037a6e6ca5aa8920b4fffc011bbe4d2dcf7de2',
	escalationGameCreationCodePartTwo: '0xe4e0f1c4380b76cfc59726e75bf85112c039eda918dec20c0eb9f53c8bf3d2ff',
	escalationGameProofVerifier: '0x78e65fb731e9795392f3f03600c2769b99be84c04b8acd97bc4af7817d36b40d',
	securityPoolAuctionCreationCodeFirstChunk: '0x892a742cc635b77bd2ca21542677adaf629818bafc150a3471698057839206a1',
	securityPoolAuctionCreationCodeSecondChunk: '0x1378f908691e19620f412804fff26b7e5abaef571171e6c41eb444e9a914435a',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xffe30fe48957ccd70773da38f84898b867d11c4adf22130ba088a24a11e75bc1',
	securityPoolCapitalCreationCodeSecondChunk: '0x6e1c3395da3d3cbd0fdcf02c1cf4fce2196087e2226d1e8785f95e40f5df3685',
	questionLedgerCreationCodeFirstChunk: '0xde75f1a9db4b134430811971789883c1edca06401e47547958d8982de4e36480',
	questionLedgerCreationCodeSecondChunk: '0x03f294c81ba02c2d2e5a91cc073718c9a3a6a4e61960fa55fdeb24552bf5bf9a',
	securityPoolForkCreationCodeFirstChunk: '0x25c4b8d80e18e6ffa4b395c0ccfce65d9424b3769af6e1b86672fbb34daf6087',
	securityPoolForkCreationCodeSecondChunk: '0x47cfb7c6f13ab908d64990d60a6d13baf502e2e71447c43ccc3153a3985cdefa',
	securityPoolServicesCreationCodeFirstChunk: '0x6c17b6da36b241dc7d3beb5d958d3ce0c40e16ecdfd5fbab24d8e9eba1a9e670',
	securityPoolServicesCreationCodeSecondChunk: '0x35ea6d60bcb0983e01169e105de36ce72186b17f5f9352f206e75f0cb942f502',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x47568214e62844f753ac675d24fb622ccee108816aab8d97895a0f888e88ea09',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x9f8a7df2bbf3ed08784a807d77f58f443f0fc07e3e720560bc24b9803adf4316',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xde61252c7250eb92ea5980160485b44e5a38eb8c56b3f2c923dc3d483d4d28eb',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb82c912d9ea96260f6bc959349f60d4fb4b144724da17c884b907d1a7315188e',
	securityPoolCapitalFeeStreamsImplementation: '0x55e3dca33b629506faa58f3b07a42dd43ab0d3d033e6d463896512a9aee6f9e6',
	securityPoolCommitmentIndexImplementation: '0xb7528fe06682356085d64dca6f7e123ef19f7955b90a57f15ed035ef3debfd81',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xe139bb193b5a7235f81df1ad3089d3f95e44ebd7f95228a4e568aff28ee1c698',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x4a7d65e8b89695f4d2fca501cc7bf46b4f3c771e57cd50ea3da023522418edd2',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x14b8fc07603220fda4ea38d4539487704c228cc8b11c9c055178cd63b2c3c2c1',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x3e4bba4ff02006f8f2e0299cd58176b1b58da6a7c519e949613cf435aa70b539',
	},
	deterministic: {
		questionLedgerDeployer: '0x033d3828b9920047ee9ed013909344c99c22538e10e7ef8b13f6208663d79098',
	},
	mainnet: {
		questionLedgerDeployer: '0x4585eee954b8461ff887ce9c8b7e2832e5b6487ed8721af74df9876b4dacbaa0',
	},
}
