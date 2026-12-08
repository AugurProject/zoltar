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
	escalationGameCreationCodePartOne: '0x00686238f9a4e9d0b1f82da8e85d64dab0e0cbf2c69c1d67e4e1f7eb2a764421',
	escalationGameCreationCodePartTwo: '0x0f066b165f28f22a2af3faf2fc2cde5e1f295163b6916e683803e76dee1384e3',
	securityPoolAuctionCreationCodeFirstChunk: '0xe93a509210ef4c34a4e49fd669d06e1d1cc5624d84cfd143641ae2da5d128d04',
	securityPoolAuctionCreationCodeSecondChunk: '0xbb4fec419dad048a722cde8e0ae08350b2c98975a030d0570033b15226b8fca5',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x019e4f902dce491bffcf1d08ab9011359c51077efdd55433f4565dad7cf33fe3',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c03e3cd850ef7f497b9c75f756c483580fc3485b1fc1edd8814d53e0f7a51eb',
	questionLedgerCreationCodeFirstChunk: '0x6ddc1978abb2bb6ed57c9cf206059182a2f99e4148bbe347a51299913d8c54f8',
	questionLedgerCreationCodeSecondChunk: '0x84500cb9be6e87729513181f4e66ee74a6189baefa43ae52c071e6f999c88cb8',
	securityPoolForkCreationCodeFirstChunk: '0x189a7f8787afe4d22f9c7451f6589c6ad5f8455b8f8511dd00253bb27dd5da2b',
	securityPoolForkCreationCodeSecondChunk: '0x7aff0e5ab79d010b6b6f853cdf66fc340451b19dee88908482b3210e67b1e4f4',
	securityPoolServicesCreationCodeFirstChunk: '0xba09f762f6031c7e51f5d609320ef1e71a87dcf6ebf0351ae7310881f8c7ebbd',
	securityPoolServicesCreationCodeSecondChunk: '0xab48301da1aba605058bd0820d6330c8fc9e4f5a20faf738f8c1488fc2a029a3',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xf8e0e36741a96aa507dc3996689e07718439c3bacaf17fd1386f17494d23902f',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x34e52d50a53c8e1f99c59403136a9f33c61c10a65fdbc754643b5b7f82c1402e',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x6f4455ce86c47e529021ae0eff3fc7b64c8b1e6ad557222a92f34adc6ce0b996',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb8e5dcbd5d629e737082f6459090626b2c1c5395f21a9979ea21f6090df50b7c',
	securityPoolCapitalFeeStreamsImplementation: '0x1dd785b682ec4c98cbda572d1be9792cf7fd80b1b4382ee46d28f33b3cd4c03c',
	securityPoolCommitmentIndexImplementation: '0xb6f53b09e3832b495d76ec60ce6858d069d3ba6eb776a06e84929ee3e8802b4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x8085afb772c17cf903c8c64efd65ac362f7757e27c60274e07d1da822647e4d4',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x4746974b0a53080dfd5bb407be3cf446ff6d490d495d9f05a7096feb1b10e229',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xc5ab54ccfd15ad4e5d783bdcf4c2b9e628328f2a15f433169e3248d7f442260e',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xc5c08f4daccb9e962063c6f895701eeae7f7ca4869f510dc30b4c5121c80887b',
	},
	deterministic: {
		questionLedgerDeployer: '0xfd01af6ce1fa40b6d1e827d670ad6721da32450c2649c5558026fe408e7bae66',
	},
	mainnet: {
		questionLedgerDeployer: '0x8cc5acf0e91f549698a0e79380fcf704b9b8016acb4cd127af0814cd282b23f9',
	},
}
