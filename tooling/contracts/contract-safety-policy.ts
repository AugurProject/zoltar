export type ContractReference = {
	sourcePath: string
	contractName: string
}

export type ExactLayoutPair = {
	host: ContractReference
	delegate: ContractReference
	reason: string
}

const runtimeLimitBytes = 24_576
const initcodeLimitBytes = 49_152

export const contractSafetyPolicy = {
	runtimeLimitBytes,
	initcodeLimitBytes,
	excludedSourcePrefixes: ['contracts/test/', 'contracts/trading/test/'],
	exactLayoutPairs: [
		{
			host: { sourcePath: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalLedger.sol', contractName: 'SecurityPoolCapitalLedger' },
			delegate: { sourcePath: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalLifecycleDelegate.sol', contractName: 'SecurityPoolCapitalLifecycleDelegate' },
			reason: 'Owner registration and fork choices mutate the original capital custody ledger through a fixed delegate.',
		},
	] satisfies readonly ExactLayoutPair[],
} as const
