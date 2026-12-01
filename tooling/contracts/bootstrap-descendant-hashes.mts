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
	securityPoolCapitalRepairAuctionDelegate: '0xf1f53ba5ad4c39a2c42d96afd8e6ea6e573af56a284b1483b33f62747d0077dc',
	securityPoolCapitalLifecycleDelegate: '0x3ed90101395dba3163e95fa4f0d13639cb73258986f569af3985e513c80b4126',
	escalationGameCreationCodePartOne: '0xf61bbc2e931c9c70b1a4ae64c168dca313cf506bdb04727265367643a55486d8',
	escalationGameCreationCodePartTwo: '0x12d01f59dff139686776415e9f02b76203bc6d8389b8710266a3ccb8966ace23',
	escalationGameProofVerifier: '0x78e65fb731e9795392f3f03600c2769b99be84c04b8acd97bc4af7817d36b40d',
	securityPoolAuctionCreationCodeFirstChunk: '0x140dbb5951d6bfb3bfc4492dab8a243332644613b4416d11e633a7d085190307',
	securityPoolAuctionCreationCodeSecondChunk: '0x6597fd15c2048d19331c39115512cae2ce63d3f246346208918e2ce610c7d28b',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0xa7e2e50bddf8b3a67e9d74920b878c57a4320b5a54080bf5e4eae57d1bd85465',
	securityPoolCapitalCreationCodeSecondChunk: '0xc561b9f27e5f1a3fc37bf2074fdd4cafd5c54d06d6ca42b4b8f921c06931abb6',
	questionLedgerCreationCodeFirstChunk: '0xe33658257e90b8a747a51f8b59351693d0f98e5be7540df4b4cca00d567c713b',
	questionLedgerCreationCodeSecondChunk: '0x21a142c3995b240310dfe88862bc3b9fe035c1c097149ba690542c5f223870a2',
	securityPoolForkCreationCodeFirstChunk: '0x0fc344fdcfde5a259faad625f349882f4a38ba5d312852b8321ed07185e369c1',
	securityPoolForkCreationCodeSecondChunk: '0x8a9a0ba628d46d6996604ec2077775020a8ef4cb0f4ef7919dd5441d15b577c4',
	securityPoolServicesCreationCodeFirstChunk: '0x1bbcbabd5d9fe2b22498a7e55294749f787d23b20ba3a5c3debd6a635397aab1',
	securityPoolServicesCreationCodeSecondChunk: '0xfecfe6fca2aae56175b9370f542f8577ceb5ae552f2a3aa1a8d842fe79ac7c4d',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xe0704dc2eb640adc48fe6b82d36635c24fa006068d3017eb892318247a0f18e6',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x84e1ffe400730961fdf23dd4310139e951ba3501982998c8ae5f549fe97ce215',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xcaef232ff6a6465003cbf7f038c5fb5aea8c41f81737e7cbf7d97e3bee94e4e0',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x08a2ed78f9781d2e791d09248d9866020bed99dbd0d8c59378ba66f5f26e7942',
	securityPoolCapitalFeeStreamsImplementation: '0xdebd7b0be886042c378ae6305b1be13b48d9a7da299eae9d095a5057fdef5be8',
	securityPoolCommitmentIndexImplementation: '0xfc047fce4f041b474c18059023773ccbade92002de0f5df441f55cee2090f9b3',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd8809754e10ed06d127e836c040369788df46b4a28013789cb77f00835ea3034',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x149ce02a5fa3dc7b35b36accb4da3915da449b9e8f45a69fbcad213a6fc47bec',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x35c9caf112167c6858339b164595920a6d27529bf9d20f00fc1671277c221876',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x20b0275c1ddd0720159f584c20d8df5fbcf9080c350047f2fc82b238a3b1e986',
	},
	deterministic: {
		questionLedgerDeployer: '0xe218ed854c52f016226ecfdf3afb9bdbb2fc61c6aa42e7acd02cb5e65d1f50d6',
	},
	mainnet: {
		questionLedgerDeployer: '0xec1ed183a4311f49c255777526afa4628e8389b2a5daae091cba58cde224f5b5',
	},
}
