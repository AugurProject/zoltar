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
	securityPoolCapitalRepairAuctionDelegate: '0x16991d44200de7d38c2b97e8c191fc354c5d545cf28435007ca9356e71b4db09',
	securityPoolCapitalLifecycleDelegate: '0x5f537f7dd000471b76ec97b646cacdc8938b58456d22841e257f9326466e5209',
	escalationGameCreationCodePartOne: '0x0dc581d425a9bfd6c223294a2b8e98286b4a3731a43094b4218e67b6befb8a1d',
	escalationGameCreationCodePartTwo: '0x173dc7bb3ea39bf51dbd997e5d48b0744edaf30828ade066d778a5f5933c79ae',
	escalationGameProofVerifier: '0x5aa6504d64b29c199426476a35cefc3da39ca1d6d170b7938b3476aa539a4f89',
	securityPoolAuctionCreationCodeFirstChunk: '0xccca13140fbdd3a2843343ee3549e2ce8f438bee14542af198d9f2c60fad2630',
	securityPoolAuctionCreationCodeSecondChunk: '0x1a538ad50be4ef7f4bd47c83e92e2acb4c967f2e7bcfe24fca1d0e1e8373ec67',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x61b4d0d26d6d97d89021a6f9c4c0aa6a3fc911aea2656ce3fc4a166143185283',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c8be17008dd580d0319cd929bfb78c2975028ea3247f948d6f75186b83f494f',
	questionLedgerCreationCodeFirstChunk: '0x66b605b62bfa465a70f60ed35778a12064f3cfbe724cfab8120ab09f086bd407',
	questionLedgerCreationCodeSecondChunk: '0x7149a7e379d3aa677113c364979c61089c63402981dbfa8f5da6e56ba2d29345',
	securityPoolForkCreationCodeFirstChunk: '0xf476363f9d3531657f437a4ac40a577a4c5fbd701a4120e850053bc1b604b80d',
	securityPoolForkCreationCodeSecondChunk: '0xaa86b865fec7125e23cfdab688c3ae7a27bf1d4e7aa1f53edad901e9cf0a5d5a',
	securityPoolServicesCreationCodeFirstChunk: '0xbef1106d40eb04317ee7b96027b1fa5b0e7e50f163a2a6ff0ef5e7cfccf5f9ff',
	securityPoolServicesCreationCodeSecondChunk: '0x5c4089854927ff64d88a32827bb74d666b76c2ab481af6a71402ffaf849e925b',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x60414514c7b023412d0a57e33b32156323dadff8b181f4b942fa3ccc69fe02a9',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xc38e5b73f197cc452f9eab998ce660a8c6cd3621864b6a54d686c1709f7e41a0',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x7b5462da9c2fdad7e4eb159f39a0a4b4994aafd4fc002afe51d3a25ca24e88b8',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0x36e43f399cc5be282a379913362c158da17a98db9736f2318feee028d6197073',
	securityPoolCapitalFeeStreamsImplementation: '0x1cb5a0f0217c58746f62ff0b3874cbd612c7f08229241afc583fdf77dc706cfe',
	securityPoolCommitmentIndexImplementation: '0xe357db18cc26d2edf3b9fad39cc335d399823f5952b39bd12424fc2f4f81bac0',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x4a693dc4ba469837648130dff8c20e3ad185e3e739dfe582076a0c707967d7af',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xad518075efb67e773d9fbe1f8c227a08c32503ced94e6f55dc2fa6beba782934',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x22bcd909497218eadc1c4825211a4fc6b58c689de6be965120c3482853aae325',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x7dd0e98255e3f3c81cf5247e0c5df11d5687906a96fd4152483acef4f00d12f3',
	},
	deterministic: {
		questionLedgerDeployer: '0x60e9094775f94dfe6d7f4283d1a181cc52ba80c135c998523b7bfbb8f54254a8',
	},
	mainnet: {
		questionLedgerDeployer: '0xb9db580b45ddfc645207ab753b181bf5f1d10d3d8ec9969b21bb6c1e3a2f4ab3',
	},
}
