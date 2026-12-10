import type { Hash } from '@zoltar/core-shared/evm/ethereum'

/**
 * Runtime code hashes of the contracts that protocol factories create on first use.
 * `sepolia` covers Sepolia and any chain with Uniswap's published Sepolia WETH;
 * `deterministic` covers testnets whose WETH is the deterministic WETH9 deployment.
 * tooling/contracts/deployment-runtime-hashes.test.ts verifies every table on Anvil.
 */
export type BootstrapDescendantHashProfile = 'deterministic' | 'mainnet' | 'sepolia'

// Every descendant except the question ledger and security pool implementations hashes identically on all profiles.
const PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<string, Hash>> = {
	escalationGameImplementation: '0xa2b33c368933d8a82989347cb94b24213726400d4825cb412e561c6c3ed7ad5e',
	securityPoolSettlementWriter: '0x9253d40123efefee58ef0f45766a69304014b90741ed9b9c465183186d3c32bc',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9fd533ad4a4ed76db5c5dc7229890e4624b43c5d4f93a88ecc2fe57ba9135122',
		securityPoolImplementation: '0x6b947964ae9df1bf23046ccd70ff827e5d9574ab0203c7d09dacae18d8b42c16',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xbb6fb292c1ab381acb0fd540bce968645dd03dfe1d33922ffd0938e2dc94091a',
		securityPoolImplementation: '0xc448fbef72f9c24929be328cd57095c16d26162b3d53838f83d2dc39c95db1d8',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x86a04d9352c6145237e2ed4fc66d90dee7242fe469030f39b3733a0f348ccad3',
		securityPoolImplementation: '0x420fe9e70d773f3cc65fd4766a3300467653a5e4dc82a7cbc78ee9fab43a5d68',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x16f1aef2b72bccd288340033843e049c2298f16ac5ba1a5c8e10cb1f3d27529c',
		securityPoolImplementation: '0xc4b1f0393313f261f5846199a14fd0042625dd92dc47c4e3ad5ff3a06f431f35',
	},
	deterministic: {
		questionLedgerImplementation: '0x95c9111f634375bbc8bec8c391cccfeda6a8012b1079376a9e0734f475c59de2',
		securityPoolImplementation: '0x89f3314307210a176a2cda3d095d32cbdb9347aaaa0b86a7ea2056fae961665f',
	},
	mainnet: {
		questionLedgerImplementation: '0x0306779bd54d21ba272e570e280d16ce86833aaff204412b642e2b06d8c2e9c7',
		securityPoolImplementation: '0xe2ae22b3325681d7db8260f68c03c2d504d69c08817a8f2e94dcbf37947e5912',
	},
}
