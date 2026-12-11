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
	escalationGameImplementation: '0xfc2e139ed23772dadd96990f139e0139e8691d45c51862bb6fdfd0baed3d129f',
	securityPoolSettlementWriter: '0x269447737af0f89fca01709bec327bc449a6796a2278238cdcd571ea451cad90',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xa6f1fe0571c5f0d7fc554dfb4d663dff753fcc7104a90b864ec1df9120fed7b9',
		securityPoolImplementation: '0x90696381da6e6244551c1398c85e0421e4bc3ad56af52b8b499d625c3ba903e8',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x49d47778f40304d52060675ccbb57ba4c634c2aafe966b389042e1c4e66583a7',
		securityPoolImplementation: '0x8135e4af7678a29a6558aa7dbb3ae2174c9ab82feccd616c74dc1d8db34b6de4',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x5f4c19b4743f13e3917d427f33932d38f7df4539f1646d6b0cc4c1f3669c52f9',
		securityPoolImplementation: '0x7bf95e78494307e57a11c7acb028b5022feb289d083ddcfd02ec667bdf8c6650',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x5064f8df2e08caa03d06529e922c6a072569dc7f9bd91202aaa128a2bc485677',
		securityPoolImplementation: '0x3151594443c174cfa58be7f0307a3252fc9c66aad7d2a6eee8dd62866d0cbc25',
	},
	deterministic: {
		questionLedgerImplementation: '0xf5e25e94da8a57ac66602f83435cbb9acdbedf5295c8c6379ee08dc3031c1439',
		securityPoolImplementation: '0x8c676db2dcdf367a8678ab45a39530e617bf4bf16ca8ff9f3f11eb7b89e42eeb',
	},
	mainnet: {
		questionLedgerImplementation: '0xacf0854e056a4079a93d0f4456c5b469fe424b3b98d9758e70de3ffcc9d6c4ba',
		securityPoolImplementation: '0xf59805a365ec03cbbe70acb906cd25e29873c46a4d526ea1d83374be03512dd9',
	},
}
