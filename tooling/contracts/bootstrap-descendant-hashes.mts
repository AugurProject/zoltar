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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x47b73dda9e0d73ae62ffe02361893957723909c0255542053ac60bfc55f48d66',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xdce9e157c34cf9445f5ad0b7dff2a8e60edc3fdbc7fe33d8fbb3eb4a77c3b31e',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xd3ff106bae2958261b6afed6f87e9aa9c79da6910aced04ff072c2a2a30ec118',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x1ece1fc2c42060f2b891f11541954c9b383db899c9d6199781c9990232572f87',
	securityPoolCapitalFeeStreamsImplementation: '0xcfa43e8a7bd75aaceff2b33f0db7dde77a069ee86aa8cc336bdef5222de59d86',
	securityPoolCommitmentIndexImplementation: '0xc258cbaf954b3e74e7716a6a5617dec919497319c5a6d02417a5ffe3bc0efbb9',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x2062e41a9c6633939a53661946b036eaae5096fc100d861a750b61fb34be1761',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x6b7d63a80f3b1907f96801ead0c0f118df9730f7784fa980569b53a2bd3b6278',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x112cb8c6d14d843d28ed9f97b12f2a5c0d27df923210dcc57037c18a218e204a',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x2adcf1549a93d6728ee3cf099077f7ccc4d2f2ab31e16e960695a59b6ad59a9a',
	},
	deterministic: {
		questionLedgerDeployer: '0xb3328931b4c893e760b3dd0b1b3d91b9b73317f731ea7010eb658f1ba6f107f8',
	},
	mainnet: {
		questionLedgerDeployer: '0xe7d886afb804a876198b134f5a5f6be8d6cc7b4c5b62ea2da454724eb30d6217',
	},
}
