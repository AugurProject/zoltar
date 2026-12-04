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
	escalationGameCreationCodePartOne: '0x63b49729cd58f0a310a08b52c0a6d33686aa17a3348a30602e4d75301467ac91',
	escalationGameCreationCodePartTwo: '0x0729889fe32346c3cc07caebc516886638db8a1f3214e551c79270593cf7d1ad',
	escalationGameProofVerifier: '0xc1af128dcfb8f63dfae3e99e460c6f667dd3a2d3601c3e4add144b49f25f3844',
	securityPoolAuctionCreationCodeFirstChunk: '0x3f471f61527e534dc8cd6b223ec63ca650bc6967aa332f62b05c8fc3dc88f4a2',
	securityPoolAuctionCreationCodeSecondChunk: '0x679901536e242c91133fd7109ed8dabf1a34d6d65bfed1ff9362da879fe66e52',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x019e4f902dce491bffcf1d08ab9011359c51077efdd55433f4565dad7cf33fe3',
	securityPoolCapitalCreationCodeSecondChunk: '0x8c03e3cd850ef7f497b9c75f756c483580fc3485b1fc1edd8814d53e0f7a51eb',
	questionLedgerCreationCodeFirstChunk: '0x3f45a4d11810595697c015f4d954258a795fb3a193b51239201d7d678d813ec5',
	questionLedgerCreationCodeSecondChunk: '0xd548754bcac680f654cb383a30ee637164ed6c52feb3b29cfa8f342a814d21d8',
	securityPoolForkCreationCodeFirstChunk: '0xbfc84df17f263b6b927986c7605c3c7a46286474e38bece8eb5e39f39fd127ee',
	securityPoolForkCreationCodeSecondChunk: '0xe7b50e95ae0baac079c9e3d363f5e4b178f9c426c95f04230117287fc8ac35b5',
	securityPoolServicesCreationCodeFirstChunk: '0xba09f762f6031c7e51f5d609320ef1e71a87dcf6ebf0351ae7310881f8c7ebbd',
	securityPoolServicesCreationCodeSecondChunk: '0xab48301da1aba605058bd0820d6330c8fc9e4f5a20faf738f8c1488fc2a029a3',
	securityPoolSettlementBookCreationCodeFirstChunk: '0xf11edd0f0a113d0eff7f9d3720c9be7829bb541d1b0c6f892e54dd3d0ab4bf4d',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xcece3e5f33b97f2f4c3d43675b9519e0b7ccd21e9d7c9d829bee7589c12fa600',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x6f4455ce86c47e529021ae0eff3fc7b64c8b1e6ad557222a92f34adc6ce0b996',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xb8e5dcbd5d629e737082f6459090626b2c1c5395f21a9979ea21f6090df50b7c',
	securityPoolCapitalFeeStreamsImplementation: '0x1dd785b682ec4c98cbda572d1be9792cf7fd80b1b4382ee46d28f33b3cd4c03c',
	securityPoolCommitmentIndexImplementation: '0xb6f53b09e3832b495d76ec60ce6858d069d3ba6eb776a06e84929ee3e8802b4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x8b7a1540ef04656a9fb019b4615f6703cbc2a9a5df6143fd9b6902a88176555d',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x3daa71d7543c4c5ee66d7da7ca80b3963e8eaaeccc0e5bb011a10b1686a0106c',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x53d8ef9da2e74aeabf516dfc109e4eb3e163c17f745e47b4b665f353e4a5b1a1',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0xf4c969266f05acf8fd8a1425ed243c484cf1feab0d85f6500262ea63b309d1ce',
	},
	deterministic: {
		questionLedgerDeployer: '0xb8b68bcefd2cb5ccee25f8be2978b65726a61ff92acf151a4f0661ae81a36353',
	},
	mainnet: {
		questionLedgerDeployer: '0x2b5fcc1d07a9f31e76733b90706b017098040d6e83dd53a3e7e0b9208b6df6da',
	},
}
