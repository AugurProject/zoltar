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
		questionLedgerImplementation: '0x64ddc218eb13ef08b28d14e1b6a354f7115ffaa7557381a8c91c96e6ee702256',
		securityPoolImplementation: '0xf33690b45e30469df93d8ccac4e047ad13a0df5a6d64eb4a5f23c743324de3b5',
	},
	deterministic: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0x10258024627550629f2b4f96df58e9739c677de70b766222069db14a68ab1a19',
		securityPoolImplementation: '0xd6ab68047d22fda4d251439b2edc0a60e2095bb28ee78ceebf002e2766a82699',
	},
	mainnet: {
		...PROFILE_INDEPENDENT_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES,
		questionLedgerImplementation: '0xc40214a5124d219f30851895ee16ba20fc98e85f92703827535254b1f7c24aa4',
		securityPoolImplementation: '0xe1fc139aa42cd9841136ab8cf4f39db6a73178c7d2d303c6cd77025de1446a3a',
	},
}

// Only descendants that embed a selected Zoltar address differ between the two genesis deployments.
export const EXPECTED_NO_BOOTSTRAP_DESCENDANT_RUNTIME_CODE_HASHES: Readonly<Record<BootstrapDescendantHashProfile, Readonly<Record<string, Hash>>>> = {
	sepolia: {
		questionLedgerImplementation: '0xc4094080c6b4a19a7df1f636a253d810690581aa7a893a716030ff4c15250497',
		securityPoolImplementation: '0x48f21cf98193e1daf0d566475931d38fc95cabe79397e67eab8f5c1279cc4857',
	},
	deterministic: {
		questionLedgerImplementation: '0xd7b386a2bd7ae8db6a12e23d998a4fde7408dd07857cbb57b640d037fea2abdd',
		securityPoolImplementation: '0x0558c87c44a2a02c59392028ce41c24fbaf46a6617cfbede0b9778b3f82d32ee',
	},
	mainnet: {
		questionLedgerImplementation: '0xc7a2107f4b4dc9977ef538e20dcbda654bf16d41c6f8584ba98208c7e66e1360',
		securityPoolImplementation: '0x3a3d23f46fa2fafca8bd938f724dfdd2e625da6d05cc68ea2d91e2c1379b15b6',
	},
}
