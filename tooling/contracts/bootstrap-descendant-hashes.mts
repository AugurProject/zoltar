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
	escalationGameCreationCodePartOne: '0xfb0829126f2e8dfeadf4707c728a66baa4c1d5db0434d5b19a2a38bbd934845f',
	escalationGameCreationCodePartTwo: '0x57e4eb3c40940fd72094206180ee5237cf06f07df6aaed7a10e9caa78f606383',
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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x63c07c47c99c4fab1a73b8bc1c949a192536a38330a723142a7d73080999b2b7',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x9535d2041b8cb00bcc781f4578a24c702271aabcc8c757bb6003260167dbca98',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x6f4455ce86c47e529021ae0eff3fc7b64c8b1e6ad557222a92f34adc6ce0b996',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb8e5dcbd5d629e737082f6459090626b2c1c5395f21a9979ea21f6090df50b7c',
	securityPoolCapitalFeeStreamsImplementation: '0x1dd785b682ec4c98cbda572d1be9792cf7fd80b1b4382ee46d28f33b3cd4c03c',
	securityPoolCommitmentIndexImplementation: '0xb6f53b09e3832b495d76ec60ce6858d069d3ba6eb776a06e84929ee3e8802b4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xf6f2e4a14eea26f096add3b51a99dd7a2a803dd218041ddb369095f59ff66d73',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xbdc61d448f004fa67c841545e00da370a429ee0435d6a1b5b2ba6a700c1804f6',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xa80828b482bdf17bf81d0520595f185fe8365de52c7fcdc8cf93a27721789380',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xc508ee0c271f20e7b760f724d2a3c353e938db14b1bd234a71ce27c6b7ce4327',
	},
	deterministic: {
		questionLedgerDeployer: '0x9f22eb415d3ff12d410c52a304d0756ae3aabc8cd7e9e86cf87cf70cf44b5c60',
	},
	mainnet: {
		questionLedgerDeployer: '0x320aa727c9364bd8506f25169a85555ed84e5ecf4ea6dbdc3f0d3e57e400259c',
	},
}
