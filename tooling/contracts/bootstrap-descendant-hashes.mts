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
	securityPoolCapitalRepairAuctionDelegate: '0x51779c57a57d7f366bdd1017738b1e593996e7824a31f6556dd0dc70b65cde39',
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
	securityPoolCapitalFeeStreamsImplementation: '0xd814c297d32f3812b6c592947900eb3dae5bca02da96ea9d474415cccd4ba135',
	securityPoolCommitmentIndexImplementation: '0xb6c0c8e7f31a42d4d1ba098e47975f401757a9dac9bf73e21484a09140f01ec2',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x0a54e567b1a855982af36a38f2c0f0c909a935cb69c673142efef6b838d2ca21',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x7c56d377d4fc597a81bae12eeec95ffbc90b4c44e8f666ae73b1070baeb59cb5',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xa2d466321c14e45e25226cdd059a84688b871a9c205d69a93ecccf2b810be37c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xec973e11d9e1d4684cbf2838e32374bbce9aa222a0420fd284a1aac642836cc7',
	},
	deterministic: {
		questionLedgerDeployer: '0x9dd2d00ae0f9d901a19eda972a16d0e33e72b4a2e1965026ccfd716ab2b5a682',
	},
	mainnet: {
		questionLedgerDeployer: '0x544adb2092ce7ead6947b4836190e9759d9a853237e1d17451db39c3588dbd1a',
	},
}
