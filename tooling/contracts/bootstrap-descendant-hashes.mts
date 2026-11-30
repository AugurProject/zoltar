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
	securityPoolCapitalRepairAuctionDelegate: '0x6728402179551042f81362d6113b6b9d2b146df771cca5dea17df42dacd2baf6',
	securityPoolCapitalLifecycleDelegate: '0x31428a034e81d828c53d12c1ceb376add3f3a02d84852ae0b6461518eca20296',
	escalationGameCreationCodePartOne: '0x86668a73b4de39e329d94fb076e4aff94755af0d5067f4fbf6a5ece5e8026749',
	escalationGameCreationCodePartTwo: '0x88430a497a5cec749cad8a9812343cc07feecc1cc7cceedaea7662436604ab1a',
	escalationGameProofVerifier: '0x4fcec8f5da165c39e5aedb2110198a938e9b1d8fcda8ffed4ade6d246d3b40b1',
	securityPoolAuctionCreationCodeFirstChunk: '0x381f16da2b9da5170c73d53af368cf6ab7ae893475fbbbe18d9666df2152a39e',
	securityPoolAuctionCreationCodeSecondChunk: '0x82df4f113d17c605e2ac84047b115e91516812a24514589c1fb5305a65d5eee1',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xa7427b127c88d6b3f2afe0e56c547c3001f1dce8470daad3eec44a341accb311',
	securityPoolCapitalCreationCodeSecondChunk: '0xf3082cbb4673f496eecd1f9c59ba4025531c21901b97275ee64a2ce9d851221d',
	questionLedgerCreationCodeFirstChunk: '0x64339a9d53135e14fa62b714526474ed222c73b1bba7420246ad64d521268343',
	questionLedgerCreationCodeSecondChunk: '0x438502e0a09059547ed0bb88a9aa89876b87bed26003630503210319e079e9c4',
	securityPoolForkCreationCodeFirstChunk: '0xe186decc07d365461ed0c93d29b7dbf41d98783fcd67338249c387ae13b0b3ef',
	securityPoolForkCreationCodeSecondChunk: '0x9620117dd1fec603cbb247af6b8377435ba7a82f1896d03b54816ae9a2591f35',
	securityPoolServicesCreationCodeFirstChunk: '0x2cb4f89209d798965c746883acc07410da63a86055f83882d0986af13f6bda48',
	securityPoolServicesCreationCodeSecondChunk: '0x02860d74394ea572db79e5804da37719610625c929fabcd97e55bb44a28409f7',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x327d7009a084344786df14624275215178342e6cd582dd0b33fb7b15c510670a',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x5b245be73ddb9927b27e9142e7a80b7e93b2f2c0fc39f527e5ecebabd3b333a5',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x20e0aea57d30e69726f085d1c1c8ac6d468a1d1d9d9f9dffffb70a0007220f93',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x911f9d506c06ab245eab2fb22c3280be794c2890ef7f4563fda62b986fb8314b',
	securityPoolCapitalFeeStreamsImplementation: '0xbb32b53af8174568fb8b903d448c683a6a38ab16cca85f932fa9d86056c2dddc',
	securityPoolCommitmentIndexImplementation: '0x6f5d075e45b08179684135fc00bcceb73ba5116a9d48c6aa25a029765aa81df6',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xf49349d9c0f3aa84627369de801f02a1d91c690bbde7489ac7c32494ac108961',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xbd5415375f88792cd72e99a03329ca75b3b5a46bdccae1553668fa1a63d1609a',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x57d21c66cf46dcc229c3c1370370f055eb6003773ff077ce1fdc6a084d632c5e',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xc2745cb6014eb2f97b1989047f9cec6dc5ab1ac1c4d6a377d91d5b9ac03e2f56',
	},
	deterministic: {
		questionLedgerDeployer: '0x2f87d8c82d7277a260050e33a4f71e0d38c58468f09435dc2da3ea3705fd48d5',
	},
	mainnet: {
		questionLedgerDeployer: '0x141e2823b73d19019df094c57a00366658b88f4815a52a407008e7dc3715bbca',
	},
}
