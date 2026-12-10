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
	escalationGameImplementation: '0x3569fd976c474f57c590cd53be615fa74aa9079c79cb2e702a0813341ef1e559',
	securityPoolSettlementWriter: '0x4974a8ba072c20db4c9e39185b0d65f0faea392a2b870c647cea2c438b94d621',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x33a7511c3ecac7b5cbee81148c98230241ed0083e63fe6c35219b8b99975b31e',
		securityPoolImplementation: '0x0baaacb814363f795ce296866700881a32856483c8a510793e91d559ee366896',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xea97d42bcae0045c5af5d618af3cf21de3c4406e40f0d279b311ba5d6ea8cf0a',
		securityPoolImplementation: '0x21e4a96de632bd9c3ab022191ed3e9f0f8ac027d1705eeeff4ab2d77bb1f63cd',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x1d0fe0fa35e552e28186b27db588812f6fba0ca16c933a3350b3015bac381a41',
		securityPoolImplementation: '0xd44801d8fcd583e5938f3ee321f9bbece017dc66b9c006c421ea2c6b137c3357',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x53c69ccce584a1b6773b9fa3130cfd6b2800f2c12925521dba70634dafd74c2b',
		securityPoolImplementation: '0xe83c44960188cf7e5aaf04d8d0923de75a29f5a2fa888529d55e38856d0eab38',
	},
	deterministic: {
		questionLedgerImplementation: '0xcbb58a8ae0f5eb73ac46c1073551ef1f49c140975461c75ffc4e48cae746ee4e',
		securityPoolImplementation: '0xa42eb79fe0bc5362ec6e87b7327453ee1e46eac1a54f9caac503702e58b34d37',
	},
	mainnet: {
		questionLedgerImplementation: '0x1ffb450283c6083ba954bf75af63e2e176ad3a77bba3f8a01bff65db938990c0',
		securityPoolImplementation: '0x5d0637379d783df743e79d381f0c37eee4d786ed8bf28a07aa77764011774504',
	},
}
