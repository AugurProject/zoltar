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
	securityPoolCapitalLifecycleDelegate: '0x9dbd8b3ad6c66112701e6af8cb100b7f21085a9c2b9d97ce5c26085c517093da',
	escalationGameCreationCodePartOne: '0x63b49729cd58f0a310a08b52c0a6d33686aa17a3348a30602e4d75301467ac91',
	escalationGameCreationCodePartTwo: '0x0729889fe32346c3cc07caebc516886638db8a1f3214e551c79270593cf7d1ad',
	escalationGameProofVerifier: '0xc1af128dcfb8f63dfae3e99e460c6f667dd3a2d3601c3e4add144b49f25f3844',
	securityPoolAuctionCreationCodeFirstChunk: '0x3f471f61527e534dc8cd6b223ec63ca650bc6967aa332f62b05c8fc3dc88f4a2',
	securityPoolAuctionCreationCodeSecondChunk: '0x679901536e242c91133fd7109ed8dabf1a34d6d65bfed1ff9362da879fe66e52',
	securityPoolAuctionVaultImplementation: '0xb7544bdc5016ff8552e6568f409dbea33df44b46762b08e5ac15fd14043ae19d',
	securityPoolCapitalCreationCodeFirstChunk: '0x7393ae6714dd070b397e9f8ed1f40ffb527f6e1b36e3408acce544802edd1f1f',
	securityPoolCapitalCreationCodeSecondChunk: '0x6a4cf449a33e5becdd957c9c3aa71979d7bb65bdec002bc147eb1350c3832e4a',
	questionLedgerCreationCodeFirstChunk: '0x3f45a4d11810595697c015f4d954258a795fb3a193b51239201d7d678d813ec5',
	questionLedgerCreationCodeSecondChunk: '0xd548754bcac680f654cb383a30ee637164ed6c52feb3b29cfa8f342a814d21d8',
	securityPoolForkCreationCodeFirstChunk: '0xbfc84df17f263b6b927986c7605c3c7a46286474e38bece8eb5e39f39fd127ee',
	securityPoolForkCreationCodeSecondChunk: '0xe7b50e95ae0baac079c9e3d363f5e4b178f9c426c95f04230117287fc8ac35b5',
	securityPoolServicesCreationCodeFirstChunk: '0xba09f762f6031c7e51f5d609320ef1e71a87dcf6ebf0351ae7310881f8c7ebbd',
	securityPoolServicesCreationCodeSecondChunk: '0xab48301da1aba605058bd0820d6330c8fc9e4f5a20faf738f8c1488fc2a029a3',
	securityPoolSettlementBookCreationCodeFirstChunk: '0x37e238bf18a2d311efdc1650a4ed909dd02d2ee7e04363af6260cdf7c51b1f5c',
	securityPoolSettlementBookCreationCodeSecondChunk: '0xeb2dd9c734e81bf315351afc0061b72ffb93331d48b07454f9cb1396b48d53ff',
	sharedPoolPriceFeedCreationCodeFirstChunk: '0x03aad8e220bacf6a94a1684558c40e05e0e3bb1bd36fc6755a2a59b1a4567d21',
	sharedPoolPriceFeedCreationCodeSecondChunk: '0xf65daf7a02c3bfa8aa9f0c5c49e838628a3c7890269e58d46300848996599483',
	securityPoolCapitalFeeStreamsImplementation: '0x1dd785b682ec4c98cbda572d1be9792cf7fd80b1b4382ee46d28f33b3cd4c03c',
	securityPoolCommitmentIndexImplementation: '0xb6f53b09e3832b495d76ec60ce6858d069d3ba6eb776a06e84929ee3e8802b4f',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0xd5a3aef3f623ab2c490df9f3f9948e7457ca53e36a98a12b48d4a8866bc57c35',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x77ae38e95c3b3f60505b3def5e62465b332af52edb7ae105fc44dd706cdd5a38',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerDeployer: '0x716fab8a514ce7c86480f9570c3816a67753e234f1689af910db9de884f6a006',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerDeployer: '0x6ffce846901e2e6acdf7a596a969d7f1e13be204f50757dc971fe13158e5ea44',
	},
	deterministic: {
		questionLedgerDeployer: '0x017c96753dc35e0066889ebc60e92f590acfb0c83f889aaaa2605f702f2d78be',
	},
	mainnet: {
		questionLedgerDeployer: '0x0f4a73ddf63a074517732f68807eae2875c0afd0389c41bb34dfb8feafe2c024',
	},
}
