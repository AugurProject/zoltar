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
	securityPoolCapitalRepairAuctionDelegate: '0x4f93c93a9a4b44728e4afaa3c09e3129ed8fa95e35b450c3182d6a85e7c5e195',
	securityPoolCapitalLifecycleDelegate: '0x082fe73dfb50fde99a542b05db3e640bbde6d84489bf72a6f301b9b4ef8fb8a2',
	escalationGameCreationCodePartOne: '0x8b4ae35ecf17d320b8d5e546438ed232f00615e70bf82b4bc52f9bb34137291f',
	escalationGameCreationCodePartTwo: '0xef81b0a631434720ca4968f21c4786e94fe681b8cf061c4fe9fa9ee039b617bf',
	escalationGameProofVerifier: '0x4fcec8f5da165c39e5aedb2110198a938e9b1d8fcda8ffed4ade6d246d3b40b1',
	securityPoolAuctionCreationCodeFirstChunk: '0x7cd6e8a0c36c7e555b67cf8f54da951060dcaf1a08001f1ad718514510fba6d7',
	securityPoolAuctionCreationCodeSecondChunk: '0xa1842a8a7cd0005a7985e8893cad6038b3e57f13bd0e4b4609d5167c56f59748',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x2fe517ce1f5331bfc7b5820e34760fbf875dbb0ca4067c05398df907879223c1',
	securityPoolCapitalCreationCodeSecondChunk: '0x2d39ccbf84d12402761e9c92f1427ef68d0731ef46c8354bbc59aa66d0d9a45d',
	questionLedgerCreationCodeFirstChunk: '0x7126b301e2b283871fefd190a7abc358fd7026a99341de20235f75d958980200',
	questionLedgerCreationCodeSecondChunk: '0xccb0a9d649b0f2283e94fc503deb1f8e2f9c9d796eda4805af48a8a13b96a9b7',
	securityPoolForkCreationCodeFirstChunk: '0x547f05b72d21364fd9298ec3e0f6d7a3edd8e3805451ea373e0ff4a5a7d9af48',
	securityPoolForkCreationCodeSecondChunk: '0x92e34683222c6b077c9d05df50b077ef76db76a1b397907a5c1f33a4c861632f',
	securityPoolServicesCreationCodeFirstChunk: '0x1a29c182d5fbd1323d818ff8ee1be7558c474e8317892c4e58506f18b46a44b6',
	securityPoolServicesCreationCodeSecondChunk: '0x9bd73d7b591892b5f08eee05b34897151f9e95fe2a824493a1f5d34d43f5434c',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xaaab4d7b0f81a14e35a63d7e0eb45fbe028afb400f36e71817d6f7fe33ae9790',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xfe32a645d81d6fe1126b62e44f511ec94e4de00b54c72bc7538ebcb90d183e61',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x597d830fd0d8242edb8c25b5435dddab38eef854838a5aeb3ea6f3acaf6cc29e',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xbeb835fde02d0c0e328e03cb2033c6c7c0d9c69dbd5bb6f6b6b1a9c83976d65a',
	securityPoolCapitalFeeStreamsImplementation: '0xe89484826d3d716f0c7c6337cf71c1302178f8faf3f947e21dd13d8814a41b03',
	securityPoolCommitmentIndexImplementation: '0x6f167f23b2f22dfdd5de4931c0598a70c5b6a701a83f710847731789d5075175',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xc5d4f61337890892efb4679838191dd2d81630111598811160f8aea919a684ec',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd4d1a09ac3363a1b191f031572d4368dbe321db0d9c7eb20c1c2cd41ff758628',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xf3a1d40579aa954c4d0c69c35a6df14eed3f7e21b339523ff21d19354b367bf7',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x28ca429ab20b7648558a51542a600ccef5bd28aa7fcbd0fe37d4f68652bdb2fa',
	},
	deterministic: {
		questionLedgerDeployer: '0x32efca7fb248eb61a5493c8fcabadcdec8b38de8c63c94ffb7080c6982e039d0',
	},
	mainnet: {
		questionLedgerDeployer: '0x1da5b71d7862834d7635f7dbad49ba12fd304d41df31ec2e21c5bef4c63e14a8',
	},
}
