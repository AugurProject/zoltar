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
	securityPoolCapitalRepairAuctionDelegate: '0x89e54c7727ab2b04bf8ace2c457f5404fad9544d243e12b7b64833102706225b',
	securityPoolCapitalLifecycleDelegate: '0xabed4aa8efb3548d31e361e2212e8412a296ef431d374d9bd1720a819a28456b',
	escalationGameCreationCodePartOne: '0xd4c583a7eed4d3d2fdac6bdd0367bb6190eb6eabbd8817879c188ae7da6f4c86',
	escalationGameCreationCodePartTwo: '0xb31d7782171ed1fd5ff05062cd8698966812be6b973b5477bd65aa6997b1a2af',
	escalationGameProofVerifier: '0x78e65fb731e9795392f3f03600c2769b99be84c04b8acd97bc4af7817d36b40d',
	securityPoolAuctionCreationCodeFirstChunk: '0x643e36b77f7ea06fe5f5e6af07c48a7cb3f01de28348cf07fe7533c332b0ec12',
	securityPoolAuctionCreationCodeSecondChunk: '0xb0eb6ffeb440dae5dc22a01022ebb92952ea5e346397cec802ea045def784eba',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xffe30fe48957ccd70773da38f84898b867d11c4adf22130ba088a24a11e75bc1',
	securityPoolCapitalCreationCodeSecondChunk: '0x6e1c3395da3d3cbd0fdcf02c1cf4fce2196087e2226d1e8785f95e40f5df3685',
	questionLedgerCreationCodeFirstChunk: '0xde75f1a9db4b134430811971789883c1edca06401e47547958d8982de4e36480',
	questionLedgerCreationCodeSecondChunk: '0x03f294c81ba02c2d2e5a91cc073718c9a3a6a4e61960fa55fdeb24552bf5bf9a',
	securityPoolForkCreationCodeFirstChunk: '0xeb4c8f66faa54e4901802c0cc26799f20f7759c1927d09b8ef4133af37523e19',
	securityPoolForkCreationCodeSecondChunk: '0x79dbdc48eb73b3dccea6ea8706bdbdeff79999848c3cfb178cd01d64e4a974e2',
	securityPoolServicesCreationCodeFirstChunk: '0x17f462b10fcf7a1be8ab32fbe982ad3a129cb05b14c51e3d4d4823f99b330f0b',
	securityPoolServicesCreationCodeSecondChunk: '0x66ab6e145a7a28a90bb4390ffef4c6b4b699460023ef4d80b6ff1c5f544cb717',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x9395daa8f4c072045aa247644b1d36f6065a10480735aad171cecb803b801303',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x308d1d08d7e3981d153c28a2fb5b0ab089f7fb9b946fbc93435d9a724349c5c0',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xd3ff106bae2958261b6afed6f87e9aa9c79da6910aced04ff072c2a2a30ec118',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x1ece1fc2c42060f2b891f11541954c9b383db899c9d6199781c9990232572f87',
	securityPoolCapitalFeeStreamsImplementation: '0xc2e4c674b58c34eba924e2350ccb29ec5344902d6a7070c07e124e86dc7a9663',
	securityPoolCommitmentIndexImplementation: '0xe8e2afafd2f3d9211ab5ee05304742b0ab0eeda6d1a985ab1cf76f1d525f9b62',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x1ff009a2dbf78dd315871d772726cf333158deb019673d571589074361fff79a',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x23cd9837c71da6bd1c169456b1aa7502edacdfc8e426d935dbf1fb725de20f5c',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x78ae256c02912cf3f030e68a9e3dcf37ab2fac5417b83b8d2589f01160ab9c7e',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x0afb4efe4355667426a88e04aa5bbc1ad8cbe8a70254a9f7543d615e4f29ae6a',
	},
	deterministic: {
		questionLedgerDeployer: '0x44cfb2de6b4ab34ccd607129909883544692f1045cc5843bb97a107b21dfd97b',
	},
	mainnet: {
		questionLedgerDeployer: '0x477ced025b04f7396f1b9e2d2a2c17d4b8e8a6011ccefd2e39e81cfb4b6acf13',
	},
}
