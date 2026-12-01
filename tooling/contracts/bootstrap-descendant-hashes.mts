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
	securityPoolCapitalRepairAuctionDelegate: '0x544cd9785c94736773e80d7e6896c4ba7eb335431e53c212825587f5398f010a',
	securityPoolCapitalLifecycleDelegate: '0xe26e80f302987ff4e9ef8eabac2e5454c5755f3638154eca5701dbea5477c3ad',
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
	securityPoolForkCreationCodeFirstChunk: '0xd514fd78b8ceda8a1f8cdc4dd463c722184c0b1bb85141925caaaf54ed1640a8',
	securityPoolForkCreationCodeSecondChunk: '0x78793e4c2dd3dd02226aadcccc4cb77d79b3124032b81ec27ba19a894a7dceb9',
	securityPoolServicesCreationCodeFirstChunk: '0x6c17b6da36b241dc7d3beb5d958d3ce0c40e16ecdfd5fbab24d8e9eba1a9e670',
	securityPoolServicesCreationCodeSecondChunk: '0x35ea6d60bcb0983e01169e105de36ce72186b17f5f9352f206e75f0cb942f502',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xb17aa012eeffc3f8b4454b00c180c5d814be8515073f897b06123806d13d44b6',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xd6ff9d018692f2a594324f460db2830cc34f93694d3a8a2cb355ad8d4ef1dcbd',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xd3ff106bae2958261b6afed6f87e9aa9c79da6910aced04ff072c2a2a30ec118',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x1ece1fc2c42060f2b891f11541954c9b383db899c9d6199781c9990232572f87',
	securityPoolCapitalFeeStreamsImplementation: '0xcfa43e8a7bd75aaceff2b33f0db7dde77a069ee86aa8cc336bdef5222de59d86',
	securityPoolCommitmentIndexImplementation: '0xc258cbaf954b3e74e7716a6a5617dec919497319c5a6d02417a5ffe3bc0efbb9',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x92031f4853ebe2314f0882275ceaf2261d3038ed622a4538d49281c81af6fba4',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x70badb71b7857e9362b5c673675eb07fd7dd4c3c63deedfe5d54d4e08ffe55f9',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x7acd4de2613d611a42645add79df0b8abbff1379552ed3d57e5a916960a3abdd',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x41747f69f7e9c412ca2d372a0eb6e9a06b700e96e718c65d9d725c61111d9ca7',
	},
	deterministic: {
		questionLedgerDeployer: '0x0e0791f74965bc88f74439c523c52dd1200a7be8059f1cb92059ff200047cdf6',
	},
	mainnet: {
		questionLedgerDeployer: '0x7aa4a6fab26d55fa90ecb29f5a6101bd8a6845590df319d6eef40e9b09eb5482',
	},
}
