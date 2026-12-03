import type { KnipConfig } from 'knip'

// Workspaces two levels below the repository root resolve shared packages from their sources.
const sharedPackagePaths = {
	'@zoltar/core-shared/*': ['../../shared/core/ts/*'],
	'@zoltar/zoltar-shared/*': ['../../shared/zoltar/ts/*'],
	'@zoltar/open-oracle-shared/*': ['../../shared/openOracle/ts/*'],
	'@zoltar/statoblast-shared/*': ['../../shared/statoblast/ts/*'],
	'@zoltar/trading-shared/*': ['../../shared/trading/ts/*'],
}

const config = (options => {
	// Package scripts discover these in normal mode; production needs explicit roots.
	const productionOnly = (patterns: string[]) => (options.production || options.strict ? patterns : [])
	return {
		workspaces: {
			'.': {
				entry: [
					'docs/charts/chartRuntime.ts!',
					'docs/runtime/{deploymentMaskDecoder,docsShell,responsiveDocs,interactiveTools,invariantExplorer,mmrProofPlanner}.ts!',
					'tooling/**/*.test.ts',
					'formal/solidcore/inv12/PartialChoiceExecution/execution.test.ts',
					'tooling/contracts/prettier-solidity-batch.mjs!',
					'bun-test-setup*.ts',
					'docs/{charts/virtualModules,runtime/globals}.d.ts!',
					'tooling/contracts/build-app-contracts.mts!',
					'tooling/contracts/{deploy-testnet,deployment-plan,run-deploy-testnet,uniswap-deployment}.mts!',
					'tooling/docs/{build-doc-charts,documentationChartBuild,check-doc-charts,check-docs-examples}.mts!',
					...productionOnly(['tooling/ui/projectArtifacts.mts!', 'tooling/ui/simulationSnapshots.mts!']),
					'tooling/contracts/lint-no-nested-solidity-ternaries.mts!',
					'tooling/repo/lint-no-{bare-catch,signal-wrapper-comparisons}.mts!',
				],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!', '!docs/assets/js/**', '!formal/solidcore/inv12/PartialChoiceExecution/execution.test.ts!', '!tooling/**!', '!bun-test-setup*.ts!'],
				ignoreDependencies: [
					'@fontsource/ibm-plex-mono',
					'@preact/signals',
					'@tevm/memory-client',
					'@tevm/common',
					'@zoltar/open-oracle-shared',
					'@zoltar/statoblast-shared',
					'@zoltar/trading-shared',
					'@preact/signals-core',
					'abitype',
					'@noble/hashes',
					'@noble/curves',
					'@scure/base',
					'micro-eth-signer',
					'micro-packed',
				],
				paths: {
					'@zoltar/core-shared/*': ['shared/core/ts/*'],
					'@zoltar/zoltar-shared/*': ['shared/zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['shared/openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['shared/statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['shared/trading/ts/*'],
				},
			},
			'ui/coreShared': {
				ignore: productionOnly(['ts/tests/testUtils/**', 'ts/tests/simulation/testUtils.ts']),
				entry: ['ts/tests/**/*.{ts,tsx}'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!', '!ts/tests/**!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			'ui/zoltarShared': {
				entry: [],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['../coreShared/ts/*'],
					'@zoltar/ui-zoltar-shared/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			'ui/statoblastShared': {
				entry: [],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['../coreShared/ts/*'],
					'@zoltar/ui-zoltar-shared/*': ['../zoltarShared/ts/*'],
					'@zoltar/ui-statoblast-shared/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			'ui/zoltar': {
				entry: ['ts/tests/**/*.{ts,tsx}', 'ts/index.ts!', 'ts/index.dev.ts!', 'ts/simulation/tevmWorker.ts!'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['../coreShared/ts/*'],
					'@zoltar/ui-zoltar-shared/*': ['../zoltarShared/ts/*'],
					'@zoltar/ui-zoltar/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			'ui/statoblast': {
				entry: ['ts/tests/**/*.{ts,tsx}', 'ts/index.ts!', 'ts/index.dev.ts!', 'ts/simulation/tevmWorker.ts!'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['../coreShared/ts/*'],
					'@zoltar/ui-zoltar-shared/*': ['../zoltarShared/ts/*'],
					'@zoltar/ui-statoblast-shared/*': ['../statoblastShared/ts/*'],
					'@zoltar/ui-statoblast/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			'ui/openoracle': {
				entry: ['ts/tests/**/*.{ts,tsx}', 'ts/index.ts!', 'ts/index.dev.ts!', 'ts/simulation/tevmWorker.ts!'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['../coreShared/ts/*'],
					'@zoltar/ui-zoltar-shared/*': ['../zoltarShared/ts/*'],
					'@zoltar/ui-statoblast-shared/*': ['../statoblastShared/ts/*'],
					'@zoltar/ui-openoracle/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			'ui/trading': {
				entry: ['ts/tests/**/*.{ts,tsx}', 'ts/index.ts!', 'ts/index.dev.ts!', 'ts/simulation/tevmWorker.ts!', 'build/core-deployments.mts'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/ui-core-shared/*': ['../coreShared/ts/*'],
					'@zoltar/ui-zoltar-shared/*': ['../zoltarShared/ts/*'],
					'@zoltar/ui-statoblast-shared/*': ['../statoblastShared/ts/*'],
					'@zoltar/ui-trading/*': ['./ts/*'],
					...sharedPackagePaths,
				},
			},
			solidity: {
				entry: ['ts/compile.ts!', ...productionOnly(['ts/gas-costs.ts!']), 'ts/abi/abis.ts!', 'ts/trading/deploy/*.mts!', 'ts/tests/**/*.ts', 'ts/types/*.d.ts'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!', '!ts/testSupport/**!', '!ts/tests/**!'],
				paths: {
					'@zoltar/core-shared/*': ['../shared/core/ts/*'],
					'@zoltar/zoltar-shared/*': ['../shared/zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['../shared/openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['../shared/statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['../shared/trading/ts/*'],
				},
			},
			augurScan: {
				entry: [
					...productionOnly(['src/indexer-process.ts!', 'scripts/test-chromium.ts!']),
					'browser/app.ts!',
					'tests/**/*.ts',
					'scripts/{build-browser,build-metadata,prepare-tests,check-import-boundaries,check-project-metadata,dev,report-abi-coverage,serve-demo,snapshot-project-metadata,verify-compose-source,verify-export-page}.ts!',
					'browser/live-app.ts!',
				],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/core-shared/*': ['../shared/core/ts/*'],
					'@zoltar/zoltar-shared/*': ['../shared/zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['../shared/openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['../shared/statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['../shared/trading/ts/*'],
				},
			},
			'bots/shared': {
				entry: ['src/dashboard/header-notices.ts!', 'tests/**/*.ts'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: { ...sharedPackagePaths },
			},
			'bots/chaos': {
				entry: ['src/cli/*.ts!', 'scripts/*.mts!', 'tests/**/*.ts', 'src/dashboard/{dashboard,retirement-dashboard}.ts!'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: { ...sharedPackagePaths },
			},
			'bots/liquidator': {
				entry: ['src/cli/*.ts!', 'scripts/*.mts!', 'tests/**/*.ts', 'src/dashboard/dashboard.ts!'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: { ...sharedPackagePaths },
			},
			'bots/open-oracle-arbitrager': {
				entry: ['src/cli/*.ts!', 'scripts/*.mts!', 'tests/**/*.ts', 'src/dashboard/dashboard.ts!', 'docs/chart-runtime.ts!'],
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!', '!docs/chart-runtime.js'],
				ignoreDependencies: ['prettier-plugin-solidity'],
				paths: { ...sharedPackagePaths },
			},
			'shared/core': {
				ignore: productionOnly(['tests/**']),
				entry: ['ts/**/*.test.ts'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/core-shared/*': ['ts/*'],
					'@zoltar/zoltar-shared/*': ['../zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['../openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['../statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['../trading/ts/*'],
				},
			},
			'shared/zoltar': {
				ignore: productionOnly(['ts/testing/**']),
				entry: ['ts/**/*.test.ts'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!', '!ts/testing/**!'],
				paths: {
					'@zoltar/core-shared/*': ['../core/ts/*'],
					'@zoltar/zoltar-shared/*': ['ts/*'],
					'@zoltar/open-oracle-shared/*': ['../openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['../statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['../trading/ts/*'],
				},
			},
			'shared/openOracle': {
				entry: ['ts/**/*.test.ts'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/core-shared/*': ['../core/ts/*'],
					'@zoltar/zoltar-shared/*': ['../zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['ts/*'],
					'@zoltar/statoblast-shared/*': ['../statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['../trading/ts/*'],
				},
			},
			'shared/statoblast': {
				entry: ['ts/**/*.test.ts'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/core-shared/*': ['../core/ts/*'],
					'@zoltar/zoltar-shared/*': ['../zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['../openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['ts/*'],
					'@zoltar/trading-shared/*': ['../trading/ts/*'],
				},
			},
			'shared/trading': {
				entry: ['ts/**/*.test.ts'],
				includeEntryExports: true,
				project: ['**/*.{js,cjs,mjs,jsx,ts,cts,mts,tsx}!'],
				paths: {
					'@zoltar/core-shared/*': ['../core/ts/*'],
					'@zoltar/zoltar-shared/*': ['../zoltar/ts/*'],
					'@zoltar/open-oracle-shared/*': ['../openOracle/ts/*'],
					'@zoltar/statoblast-shared/*': ['../statoblast/ts/*'],
					'@zoltar/trading-shared/*': ['ts/*'],
				},
			},
		},
		treatConfigHintsAsErrors: true,
		treatTagHintsAsErrors: true,
	}
}) satisfies KnipConfig

export default config
