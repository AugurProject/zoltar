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
	securityPoolCapitalRepairAuctionDelegate: '0xb823c946b4dae278293b76b51f5099ab0ff7a3fbf94afb80801fe7f06f310ec3',
	securityPoolCapitalLifecycleDelegate: '0xfe6bd2a27bf7b54423659bf642977359214b8ac6ad966113339e71ee76bf650e',
	escalationGameCreationCodePartOne: '0x1f272cc41972555314ec6db61b5cb8528d5fca575932770b84019a29be1484ed',
	escalationGameCreationCodePartTwo: '0xcb54bc76a5599d3ff59a23370d44602b7dc17e3ba99e38cf7ef1d59ec45119e2',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0xccca13140fbdd3a2843343ee3549e2ce8f438bee14542af198d9f2c60fad2630',
	securityPoolAuctionCreationCodeSecondChunk: '0x1a538ad50be4ef7f4bd47c83e92e2acb4c967f2e7bcfe24fca1d0e1e8373ec67',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x5da3596af2cb92fd5dee8b2ac463f72a704a64b3c44f7d078e5889fbcb335eb6',
	securityPoolCapitalCreationCodeSecondChunk: '0x6da9f8942460e049a0a3165b7eb9fda7922aa6067f9bfb964d80973d981b843a',
	questionLedgerCreationCodeFirstChunk: '0x9a1ab0887f6dc2576f10f09cf71589078265ff3d42198a773309172a35f0bf95',
	questionLedgerCreationCodeSecondChunk: '0xc46e518eced5a50a864ecb1e235910686a397dc8c2397462e1f6af5f42545e54',
	securityPoolForkCreationCodeFirstChunk: '0x57e21324bb99f9987929a803e2e6033f5f6f05c1c86b15b8b0b88b8aa3909e33',
	securityPoolForkCreationCodeSecondChunk: '0x562896225ae65c80121448ec23be172302af7359ee449a2afefc7c087c2dae44',
	securityPoolServicesCreationCodeFirstChunk: '0xc75f5e6d8ac58faace68034bd58910746f6983acaef1187fc0d46e58e286e4a9',
	securityPoolServicesCreationCodeSecondChunk: '0x46580db74ee68569f01c11d601a714508524c9fd99f112e2195e1e15f2b173a4',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x53c8082e4a3a906eb23527cd9d160698eb42e0ecd914b47eea95960479f972c4',
	securityPoolSettlementBookCreationCodeSecondChunk: '0x9a4e97a6d214e2d0c21dbb1f06bab405fdeffebc9f4e9a9127364588613ac84c',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x8178978bb5e8f761485c0b381a26f2a227e1a9b42ac3784e43b51be4bb4a97cb',
	securityPoolCommitmentIndexImplementation: '0x72dc164453a0a5f62556ab1c77f26e16a9f6efc3e9436b94e99b6edb093c8e65',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x03d0431608f664fb2edc0d2d7096444debfea40d27bee3ba064e969667d50d3a',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd16ed3e932c91b1ad1ce8f14779917fe643eddf8a17babdbdba783abd9909061',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xecbe5e9343ca8b1b6d51977a78fc15fd909d6fedc7faa9e52afd4e8add2e49a0',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x2db8db33966edc3930268c30a77de5d8a345fe4f7268e16a7273fdcb0e59f0cb',
	},
	deterministic: {
		questionLedgerDeployer: '0x206a5e053e3c66ce22b9ec935a250c9fa1f8e277c14a7faea3a8e2654d426ac1',
	},
	mainnet: {
		questionLedgerDeployer: '0xb6e2b9c20e5600121632f7e702132882fa0537c58b53c082c6fdba7ef0f5f318',
	},
}
