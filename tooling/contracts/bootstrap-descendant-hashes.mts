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
	securityPoolCapitalRepairAuctionDelegate: '0xed5dca5e8a2812eabad776c202338a1d9f8939a390a8ba79677c466cb9610726',
	securityPoolCapitalLifecycleDelegate: '0xddc5c5d3cb56cc161e1b005fc013e28fd6081a81f09226e4708a1a5c108d403f',
	escalationGameCreationCodePartOne: '0x4359488a1e901a5708cf9f61152e4277d9cb4f6974c6bb5baea150f3949644e8',
	escalationGameCreationCodePartTwo: '0x1d0bf094e7f379247b240db862cc4e4e24733d79b2382d584c5ab2e4bd942ea0',
	escalationGameProofVerifier: '0x78e65fb731e9795392f3f03600c2769b99be84c04b8acd97bc4af7817d36b40d',
	securityPoolAuctionCreationCodeFirstChunk: '0x140dbb5951d6bfb3bfc4492dab8a243332644613b4416d11e633a7d085190307',
	securityPoolAuctionCreationCodeSecondChunk: '0x6597fd15c2048d19331c39115512cae2ce63d3f246346208918e2ce610c7d28b',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xfc306505c973541416ba070ed203cce76703ac894630c519293f92238754757d',
	securityPoolCapitalCreationCodeSecondChunk: '0x950c2fdae61c237428c54e581850ef6d12347ebd0e1e99b22d5afa71dcaae86d',
	questionLedgerCreationCodeFirstChunk: '0xf25b72b7c6341463ae6a9ad587b0b92ea058ebc81dad57b6e44c1bc03074c009',
	questionLedgerCreationCodeSecondChunk: '0xf00c24756777e4ac5f31d388b7486a1b48bc578af9ad513e8011cb126af5be83',
	securityPoolForkCreationCodeFirstChunk: '0x1a24bc34dd347805d383cf35c09a58ae8ccbc6ef8179300b9f1ae582d12e1690',
	securityPoolForkCreationCodeSecondChunk: '0x255c22436b5d20f282bcdbbe3db75a8b9fff8a3d6a4016bca0f241f983beaf5e',
	securityPoolServicesCreationCodeFirstChunk: '0xc75f5e6d8ac58faace68034bd58910746f6983acaef1187fc0d46e58e286e4a9',
	securityPoolServicesCreationCodeSecondChunk: '0x46580db74ee68569f01c11d601a714508524c9fd99f112e2195e1e15f2b173a4',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xb1fe701e3937fe8b0db499e4754f5c81e5c08b05c5c7faafeed56f5d2f0f7790',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xe759cc0ed3bf5742d082572acee07ff362da63cf18a52398b1cfc3a39620a15c',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xcaef232ff6a6465003cbf7f038c5fb5aea8c41f81737e7cbf7d97e3bee94e4e0',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x08a2ed78f9781d2e791d09248d9866020bed99dbd0d8c59378ba66f5f26e7942',
	securityPoolCapitalFeeStreamsImplementation: '0x98d455a9d28adae1a70151acb78904d974a51f1708d0863fd351adc019ddb7e2',
	securityPoolCommitmentIndexImplementation: '0xfc047fce4f041b474c18059023773ccbade92002de0f5df441f55cee2090f9b3',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xfac110be01d063fd82e5c91d032a28f902517aca177a4355c8375cdda95054c4',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x61f7ffd4b9781ab44328a103e8591ebb19ad4150d046709188b07c4e325f629c',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x6f18891ed29e9063b0836392cbd821839717e86eac0ff9aa22e5d6f48a288b0c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x8dde1270d5fcf647d32aae0dc0c08222767207fc245ce4b43069f774dbdded49',
	},
	deterministic: {
		questionLedgerDeployer: '0x14454017dd0748348dc9f56b1355564702f2dbc13bfcdc548dc1c1f5e9d113ee',
	},
	mainnet: {
		questionLedgerDeployer: '0x8ec5e29fbd770c841587954969c3bdbb2cfaf59c6e92a96af598e3362575f7c5',
	},
}
