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
	escalationGameCreationCodePartOne: '0x185f34961c66418f4f9e216d4ad25ea0650f2dfe0daec16e586fb3011dfba20e',
	escalationGameCreationCodePartTwo: '0x7a165f49414a49a938822e132474d5bcdd10c8785721d8f10c33eecb51502f55',
	escalationGameProofVerifier: '0xdeb7bf3786d85103f354852b359cf7d91bdd319b76f3c40cb281a700a1fb0f03',
	securityPoolAuctionCreationCodeFirstChunk: '0xccca13140fbdd3a2843343ee3549e2ce8f438bee14542af198d9f2c60fad2630',
	securityPoolAuctionCreationCodeSecondChunk: '0x1a538ad50be4ef7f4bd47c83e92e2acb4c967f2e7bcfe24fca1d0e1e8373ec67',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x5da3596af2cb92fd5dee8b2ac463f72a704a64b3c44f7d078e5889fbcb335eb6',
	securityPoolCapitalCreationCodeSecondChunk: '0x6da9f8942460e049a0a3165b7eb9fda7922aa6067f9bfb964d80973d981b843a',
	questionLedgerCreationCodeFirstChunk: '0x934da2f25d6efb19f148602d4f3da534942cbed42b3599fa3c4e50bdff3a7cee',
	questionLedgerCreationCodeSecondChunk: '0x2458c1af1e8250d361683a3c33c3234b2302ed6e81f0b22da2e212f6e56c94b3',
	securityPoolForkCreationCodeFirstChunk: '0x57e21324bb99f9987929a803e2e6033f5f6f05c1c86b15b8b0b88b8aa3909e33',
	securityPoolForkCreationCodeSecondChunk: '0x562896225ae65c80121448ec23be172302af7359ee449a2afefc7c087c2dae44',
	securityPoolServicesCreationCodeFirstChunk: '0xc75f5e6d8ac58faace68034bd58910746f6983acaef1187fc0d46e58e286e4a9',
	securityPoolServicesCreationCodeSecondChunk: '0x46580db74ee68569f01c11d601a714508524c9fd99f112e2195e1e15f2b173a4',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xaea39fb5b757f30d26ea12d3e568afa80eb0c49ac743b4ba166f8f957c6d88f8',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xccf85ae1c18ef923f0f172812f49df083fca5e4c5cb7aa35a230de6f5973863c',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x72f75e3917b164193ddfb6db837dff9f500c74ea8b120cf4e5832a2b5f1269fa',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x559e3aed2220d9c891bd87e051d23c2529bf7ddf587aa26b101c8017c91fe04c',
	securityPoolCapitalFeeStreamsImplementation: '0x8178978bb5e8f761485c0b381a26f2a227e1a9b42ac3784e43b51be4bb4a97cb',
	securityPoolCommitmentIndexImplementation: '0x72dc164453a0a5f62556ab1c77f26e16a9f6efc3e9436b94e99b6edb093c8e65',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x3c52ac8607e9b45ef4cfda1391c0436105d58d0f513911eb43115ea18ec4d836',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x30b1124f28da9891d7e479d3a2632876724651fa44d263e6bf56f05e8164d2b5',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x5f787d000fe459ed2238f3e795da9e7d0dbf7c2fff2b1e06af83b0631becce19',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x026ad4354692161a423b29339137a03d487ca0d1347bb22aeaa72b726f872e00',
	},
	deterministic: {
		questionLedgerDeployer: '0x17722343009d88563705b97ac6bf5e7db51c4e06b67d128089415072ddf0bab0',
	},
	mainnet: {
		questionLedgerDeployer: '0x098cbc805366f02ff9bc23c1ffa9d10251558e4df17fe2fc129936303d1f1a2c',
	},
}
