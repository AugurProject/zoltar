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
	securityPoolCapitalRepairAuctionDelegate: '0x3b8cc7be1b74ea51d3dc68acc60c79844399547932dd2fdbd01fbf921e5f7a77',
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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x04312254554f33287589f658250b84dbeb7cc429c36f6dfbff42fc61ee699821',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x21bfd3106aaa63f73762766e9834a1722479753be61a8b0a83ca4a294018f787',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xde61252c7250eb92ea5980160485b44e5a38eb8c56b3f2c923dc3d483d4d28eb',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb82c912d9ea96260f6bc959349f60d4fb4b144724da17c884b907d1a7315188e',
	securityPoolCapitalFeeStreamsImplementation: '0xd3b63e57f42e3376d18348d9ef24f8e22edf836f0d3815f42a2245d9218a171d',
	securityPoolCommitmentIndexImplementation: '0xd509b3d5251cf273214bec01d4d94556c0045dcc5e9114f524a86af4299d254c',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x476e693a73778b92db52f741e06d94b400ac1139a8d7cc395ea21261b15f727d',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x5989199d654e8cf5f7312f94f69fec3b4f1a304c755780c206d2925034f73e07',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xc518ea82481b11d83590addf78a24a1258add77e91852555c7d5adf50b671f1f',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x66ee765d35dc8e5b4cea1e7fe533c99ee5ee16fc0daf972a4df94a9b6cb6448e',
	},
	deterministic: {
		questionLedgerDeployer: '0x8268aae559dcec0dd31d50868b2477b4e8c01dc2d3da6decd26b9dab57fe6622',
	},
	mainnet: {
		questionLedgerDeployer: '0x7a8f97121e4f1fd8993cccd83a9183ff380bf4891b660eb1f7e0d0fcb1383246',
	},
}
