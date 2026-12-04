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
	securityPoolCapitalRepairAuctionDelegate: '0x1355023429398087f90f7af3312e39b42f63161a0ae85729aa54e4007581a63d',
	securityPoolCapitalLifecycleDelegate: '0xa368c3daef1c963a44c9e4f155394336d5081710e2f02ef55ca98376fc616652',
	escalationGameCreationCodePartOne: '0xcd7b579777659318ac0efa96c196fe725a6b9a67d9d646db71f9d736f1535804',
	escalationGameCreationCodePartTwo: '0x66823abde87c41dea48283bbbec2fbe12e68fc07b8ce243ba80279f2e361cd78',
	escalationGameProofVerifier: '0xc1af128dcfb8f63dfae3e99e460c6f667dd3a2d3601c3e4add144b49f25f3844',
	securityPoolAuctionCreationCodeFirstChunk: '0xe93a509210ef4c34a4e49fd669d06e1d1cc5624d84cfd143641ae2da5d128d04',
	securityPoolAuctionCreationCodeSecondChunk: '0xbb4fec419dad048a722cde8e0ae08350b2c98975a030d0570033b15226b8fca5',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x019e4f902dce491bffcf1d08ab9011359c51077efdd55433f4565dad7cf33fe3',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c03e3cd850ef7f497b9c75f756c483580fc3485b1fc1edd8814d53e0f7a51eb',
	questionLedgerCreationCodeFirstChunk: '0x3f45a4d11810595697c015f4d954258a795fb3a193b51239201d7d678d813ec5',
	questionLedgerCreationCodeSecondChunk: '0xd548754bcac680f654cb383a30ee637164ed6c52feb3b29cfa8f342a814d21d8',
	securityPoolForkCreationCodeFirstChunk: '0x189a7f8787afe4d22f9c7451f6589c6ad5f8455b8f8511dd00253bb27dd5da2b',
	securityPoolForkCreationCodeSecondChunk: '0x7aff0e5ab79d010b6b6f853cdf66fc340451b19dee88908482b3210e67b1e4f4',
	securityPoolServicesCreationCodeFirstChunk: '0xba09f762f6031c7e51f5d609320ef1e71a87dcf6ebf0351ae7310881f8c7ebbd',
	securityPoolServicesCreationCodeSecondChunk: '0xab48301da1aba605058bd0820d6330c8fc9e4f5a20faf738f8c1488fc2a029a3',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xcc531e649a0b09209e30694df047e40aca45382da516207089ce22c068fd449c',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x23e5aa1ced07acd1e33d9aeceffd4831818e6cd13102a6f5c9193d4bc5bad9c1',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x6f4455ce86c47e529021ae0eff3fc7b64c8b1e6ad557222a92f34adc6ce0b996',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb8e5dcbd5d629e737082f6459090626b2c1c5395f21a9979ea21f6090df50b7c',
	securityPoolCapitalFeeStreamsImplementation: '0x1dd785b682ec4c98cbda572d1be9792cf7fd80b1b4382ee46d28f33b3cd4c03c',
	securityPoolCommitmentIndexImplementation: '0xb6f53b09e3832b495d76ec60ce6858d069d3ba6eb776a06e84929ee3e8802b4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xdb4f2fbf2b4aae5e703d343dc3466b41f7d21114cf09ff5cdb8af5dada022b76',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x4082d5c0d7c0bce46869305ed7c6afd5bfda59198062d71d9190b2a6d95f93b0',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x67b92be7216fa9aa00e70902dc3fe85f78481210896aa176b7f4abd07336ad71',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x0128af6768bee987417250ae685bc27865b5e669c4943b2f20a1951ae23a574e',
	},
	deterministic: {
		questionLedgerDeployer: '0xbe22ca7dedd5a4d482ab7b2a4d38f4696cada0183f26b34d3bd676254b1d7ce5',
	},
	mainnet: {
		questionLedgerDeployer: '0x46352abc7b0ebcb8f6682627ad27f62047252e2dea9e3fa152b2c7bf4d10cae1',
	},
}
