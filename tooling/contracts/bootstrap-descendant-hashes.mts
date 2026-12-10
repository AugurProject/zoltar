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
	securityPoolSettlementWriter: '0xb103ff3ee91e8b056494166b3a1bf7a64216c41bf9eaa7cf5d446a8efe927842',
	sharedPoolReportCallback: '0xddfc52de52015c175fe56829e8436232072829eb65c34ca8fa9a87db552b1bdc',
}

export const EXPECTED_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x9894bf2ccb2a542460b4c21b692df8677612f7e4e22d3437466f0e90759f5e9d',
		securityPoolImplementation: '0x2c40e9b7cdc5446be35be01da4f02cd6ad3070cacf96a8ca08553e29521e46b2',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x8e27a89592a429b3202985d9998c9c6fd90a35153ec03b198b715dbf47cc1663',
		securityPoolImplementation: '0x72899a454c33f3832917a8773625b468e2524c8bdaa802e7d443b3022ba1349f',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x7ea5acf3da6b9638a803c8fc0e2684a7685a17937941fe8b5b44919971b6dc53',
		securityPoolImplementation: '0xda53635ce4071a2d7417ad357e020a7903d1562468223aab922a3560ad62d092',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0x26007ebf373a5d2324168c1c3715f15a8b1c0928f5198b6516a0e4a519950f03',
		securityPoolImplementation: '0x45c36702750bde11de97031a7fbbbaa68f088cf3540880ac413d9711f89ec832',
	},
	deterministic: {
		questionLedgerImplementation: '0x1822f15e792ec809c32b74616f5f360aad15d890fd6380b458738bef4f2ce933',
		securityPoolImplementation: '0x08bfc48d7e332d5366b9f8a3b0a115633f933579bedff0f511497f6f50648401',
	},
	mainnet: {
		questionLedgerImplementation: '0x0cbd2e336a0d6866728f693dff687dfcd7b10dd9ff06249b1dbaeee52af60bbd',
		securityPoolImplementation: '0x230dede3250cc21b702c0bf70f3a7696345ee0f12f45d9df9c12e7c6f45abe9d',
	},
}
