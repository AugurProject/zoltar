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
	escalationGameCreationCodePartOne: '0x96d799e7c0ead41cb4beeeef36f1b9d489709ef0d374ad5f8fa961e4caed8feb',
	escalationGameCreationCodePartTwo: '0xa3e207c098dd9e42268bf3e924cfdaf04be793e8a08727434c9f97ad914cca57',
	escalationGameProofVerifier: '0x07d8df85f3b72bdeb4bc2237d48f45a34054d68fa81814bb369a02622ac56843',
	securityPoolAuctionCreationCodeFirstChunk: '0xe93a509210ef4c34a4e49fd669d06e1d1cc5624d84cfd143641ae2da5d128d04',
	securityPoolAuctionCreationCodeSecondChunk: '0xbb4fec419dad048a722cde8e0ae08350b2c98975a030d0570033b15226b8fca5',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x019e4f902dce491bffcf1d08ab9011359c51077efdd55433f4565dad7cf33fe3',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c03e3cd850ef7f497b9c75f756c483580fc3485b1fc1edd8814d53e0f7a51eb',
	questionLedgerCreationCodeFirstChunk: '0x6ddc1978abb2bb6ed57c9cf206059182a2f99e4148bbe347a51299913d8c54f8',
	questionLedgerCreationCodeSecondChunk: '0xab76fab4b26b48c9ad9d9230a73e266a4cf5c1990b0810378e851ae6995f4bcf',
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
		questionLedgerDeployer: '0x8c0ffcdb9c81e0b9775629b6b664726c5ea24c7e032b2a411f2822fdac5faa81',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x40d46bc2f3acf18a55ae1550c1039c708a29657a0a7ccef0ed4f4e2d5c89f86c',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x1f34a3c2b35720cb383b5e6f16509ecec97ab00a4f2f5220efc3e78f6ec0a37c',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x2c3a3170c404d7f4afa4c3d43ba56621b475159743014a8a686e4696dc1806cf',
	},
	deterministic: {
		questionLedgerDeployer: '0xe9bfec2854c8a4339c5c2c9ca1a07cd6d8d5f2e0c68b6676305c9a4c060839a1',
	},
	mainnet: {
		questionLedgerDeployer: '0x160ec31f7a40ef4ed01dbf4d634ebcbeda143270101e8ac6eac499a3f71dc1d2',
	},
}
