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
	securityPoolSettlementBookCreationCodeFirstChunk: '0x8f38b59a946201e4d774bd151307f4fe1fe92b80a0873719b36caa4bf7ce9233',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x79728c263c0ab1da1ef99c443a6b53f4e97231552ca5107326f13a8d365b4439',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0xcaef232ff6a6465003cbf7f038c5fb5aea8c41f81737e7cbf7d97e3bee94e4e0',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x08a2ed78f9781d2e791d09248d9866020bed99dbd0d8c59378ba66f5f26e7942',
	securityPoolCapitalFeeStreamsImplementation: '0xdebd7b0be886042c378ae6305b1be13b48d9a7da299eae9d095a5057fdef5be8',
	securityPoolCommitmentIndexImplementation: '0xfc047fce4f041b474c18059023773ccbade92002de0f5df441f55cee2090f9b3',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xabb9d92575c88f20c75f9229b465c2ab8f227f7f1a2cda1d5e77174a7f72f1cf',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd76f787bbc6241850f8c4751255701457ca11950df79221f79ca34e59922000e',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xa51bb2a1f7fb93da6d2afc922832f4addaeb462e3921f5f24079b188a30b5eac',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xb292255b66ecabb17e843b355becc1629344562686dacaa145834b24abf5f0db',
	},
	deterministic: {
		questionLedgerDeployer: '0xb4290f75c9832459185d64de242aa9b8ccfbab1d23ad953b798836adde91d34e',
	},
	mainnet: {
		questionLedgerDeployer: '0x6663efb2850f9c1c1eabc725b06d9c7a47ad35b8a385999b1b4840d81dd11728',
	},
}
