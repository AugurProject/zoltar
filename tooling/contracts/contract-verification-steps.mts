export type CompilerProfile = 'main' | 'openOracle'

type StepDefinition = {
	artifactPath: string
	compilerProfile: CompilerProfile
	contractName: string
	// Source path inside the profile's standard JSON input when it differs
	// from the merged artifact path (the OpenOracle pass compiles under its
	// upstream layout).
	inputPath?: string
}

export const UNVERIFIABLE_STEPS: Readonly<Record<string, string>> = {
	proxyDeployer: 'raw EVM deterministic proxy with no Solidity source',
}

export const STEP_DEFINITIONS: Readonly<Record<string, StepDefinition>> = {
	deploymentStatusOracle: {
		artifactPath: 'contracts/DeploymentStatusOracle.sol',
		compilerProfile: 'main',
		contractName: 'DeploymentStatusOracle',
	},
	weth: {
		artifactPath: 'contracts/statoblast/WETH9.sol',
		compilerProfile: 'main',
		contractName: 'WETH9',
	},
	reputationToken: {
		artifactPath: 'contracts/GenesisReputationToken.sol',
		compilerProfile: 'main',
		contractName: 'GenesisReputationToken',
	},
	multicall3: {
		artifactPath: 'contracts/statoblast/Multicall3.sol',
		compilerProfile: 'main',
		contractName: 'Multicall3',
	},
	zoltarQuestionData: {
		artifactPath: 'contracts/ZoltarQuestionData.sol',
		compilerProfile: 'main',
		contractName: 'ZoltarQuestionData',
	},
	zoltar: {
		artifactPath: 'contracts/Zoltar.sol',
		compilerProfile: 'main',
		contractName: 'Zoltar',
	},
	securityPoolCapitalLedgerImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolCapitalLedger.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolCapitalLedger',
	},
	securityPoolCapitalLifecycleDelegate: {
		artifactPath: 'contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolCapitalLifecycleDelegate',
	},
	securityPoolCapitalRepairAuctionDelegate: {
		artifactPath: 'contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolCapitalRepairAuctionDelegate',
	},
	securityPoolCommitmentIndexImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolCommitmentIndex.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolCommitmentIndex',
	},
	securityPoolCapitalFeeStreamsImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolCapitalFeeStreams.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolCapitalFeeStreams',
	},
	securityPoolSettlementBookImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolSettlementBook.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolSettlementBook',
	},
	securityPoolSettlementImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolSettlement.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolSettlement',
	},
	securityPoolReporterLedgerImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolReporterLedger.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolReporterLedger',
	},
	securityPoolForkCoordinatorImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolForkCoordinator.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolForkCoordinator',
	},
	securityPoolServicesImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolServices.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolServices',
	},
	securityPoolRepairAuctionImplementation: {
		artifactPath: 'contracts/statoblast/SecurityPoolRepairAuction.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolRepairAuction',
	},
	openOracle: {
		artifactPath: 'contracts/statoblast/openOracle/OpenOracle.sol',
		compilerProfile: 'openOracle',
		contractName: 'OpenOracle',
		inputPath: 'src/OpenOracleSlim.sol',
	},
	shareTokenFactory: {
		artifactPath: 'contracts/statoblast/factories/ShareTokenFactory.sol',
		compilerProfile: 'main',
		contractName: 'ShareTokenFactory',
	},
	sharedPoolPriceFeedImplementation: {
		artifactPath: 'contracts/statoblast/SharedPoolPriceFeed.sol',
		compilerProfile: 'main',
		contractName: 'SharedPoolPriceFeed',
	},
	questionForker: {
		artifactPath: 'contracts/statoblast/QuestionForker.sol',
		compilerProfile: 'main',
		contractName: 'QuestionForker',
	},
	escalationGameDepositDelegate: {
		artifactPath: 'contracts/statoblast/EscalationGameDepositDelegate.sol',
		compilerProfile: 'main',
		contractName: 'EscalationGameDepositDelegate',
	},
	escalationGameFactory: {
		artifactPath: 'contracts/statoblast/factories/EscalationGameFactory.sol',
		compilerProfile: 'main',
		contractName: 'EscalationGameFactory',
	},
	securityPoolFactory: {
		artifactPath: 'contracts/statoblast/factories/SecurityPoolFactory.sol',
		compilerProfile: 'main',
		contractName: 'SecurityPoolFactory',
	},
}
