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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x69cc3ff8e6de31356b0fc2d634769fb61c9821f5b7c9b751a46df74bc65678b0',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x0a1453901b61bb03addd43034fc1d48d4de18b01afb2b80b2ff4f121bee4af1f',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xde61252c7250eb92ea5980160485b44e5a38eb8c56b3f2c923dc3d483d4d28eb',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb82c912d9ea96260f6bc959349f60d4fb4b144724da17c884b907d1a7315188e',
	securityPoolCapitalFeeStreamsImplementation: '0xcfa43e8a7bd75aaceff2b33f0db7dde77a069ee86aa8cc336bdef5222de59d86',
	securityPoolCommitmentIndexImplementation: '0xc258cbaf954b3e74e7716a6a5617dec919497319c5a6d02417a5ffe3bc0efbb9',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd7140405e4e4c43b68bb7e0038fb96b288963c8ca424b2c6e488944991c4306a',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x5a52c875fe7c824fb1ca58f6d3b26dfeb38c3592d282b746bdc9a53d972a449e',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x7c4b1fd4fa7f79200892a5f1288b1f5fa9889893f61b70f9b4f65813374a920e',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x42b5e2734f7ccbff5b5bb7d6433518fd2288e6bd435bb7b77b7fd2016a663800',
	},
	deterministic: {
		questionLedgerDeployer: '0x41f2d366beace78d3c68f1b9af5c546b929c7c5842de5a38d4966ae0a5d66f69',
	},
	mainnet: {
		questionLedgerDeployer: '0xe2d7e4d1d295b266390dd1a64f125f36243f3ff03a672e88dd00011fe3a11023',
	},
}
