import { describe, expect, test } from 'bun:test'
import * as abis from '../src/contracts/abi.generated.ts'
import {
	chaos_GenesisUniswapV3Seeder_GenesisUniswapV3Seeder,
	GenesisReputationToken_GenesisReputationToken,
	ReputationToken_ReputationToken,
	statoblast_escalation_EscalationGame_EscalationGame,
	statoblast_factories_SecurityPoolFactory_SecurityPoolFactory,
	statoblast_Multicall3_Multicall3,
	statoblast_openOracle_OpenOracle_OpenOracle,
	statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed,
	statoblast_securityPool_SecurityPool_SecurityPool,
	statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator,
	statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement,
	statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger,
	statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex,
	statoblast_questions_QuestionLedger_QuestionLedger,
	statoblast_questions_QuestionForker_QuestionForker,
	statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger,
	statoblast_securityPool_capital_SecurityPoolCapitalLens_SecurityPoolCapitalLens,
	statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction,
	statoblast_tokens_ERC1155_ERC1155,
	statoblast_tokens_ShareToken_ShareToken,
	statoblast_WETH9_WETH9,
	trading_TwoWayConstantProductFactory_TwoWayConstantProductFactory,
	trading_TwoWayConstantProductPair_TwoWayConstantProductPair,
	trading_TwoWayConstantProductRouter_TwoWayConstantProductRouter,
	Zoltar_Zoltar,
	ZoltarQuestionData_ZoltarQuestionData,
} from '../../../solidity/ts/types/contractArtifact.ts'

const items = (abi: readonly unknown[]): readonly unknown[] => abi
const event = (abi: readonly { type: string; name?: string }[], name: string): unknown => abi.find(item => item.type === 'event' && item.name === name)
const generated = (value: unknown): unknown => value
const erc20Functions = new Set(['allowance', 'approve', 'balanceOf', 'decimals', 'name', 'symbol', 'totalSupply', 'transfer', 'transferFrom'])

describe('generated bot contract ABIs', () => {
	test('every contract ABI is the compiled artifact ABI', () => {
		const expected: readonly [readonly unknown[], readonly unknown[]][] = [
			[abis.genesisReputationTokenAbi, GenesisReputationToken_GenesisReputationToken.abi],
			[abis.zoltarAbi, Zoltar_Zoltar.abi],
			[abis.zoltarQuestionDataAbi, ZoltarQuestionData_ZoltarQuestionData.abi],
			[abis.securityPoolFactoryAbi, statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.abi],
			[abis.securityPoolAbi, statoblast_securityPool_SecurityPool_SecurityPool.abi],
			[abis.securityPoolForkCoordinatorAbi, statoblast_securityPool_fork_SecurityPoolForkCoordinator_SecurityPoolForkCoordinator.abi],
			[abis.securityPoolSettlementAbi, statoblast_securityPool_settlement_SecurityPoolSettlement_SecurityPoolSettlement.abi],
			[abis.securityPoolReporterLedgerAbi, statoblast_securityPool_reporting_SecurityPoolReporterLedger_SecurityPoolReporterLedger.abi],
			[abis.securityPoolCommitmentIndexAbi, statoblast_securityPool_commitments_SecurityPoolCommitmentIndex_SecurityPoolCommitmentIndex.abi],
			[abis.questionLedgerAbi, statoblast_questions_QuestionLedger_QuestionLedger.abi],
			[abis.sharedPoolPriceFeedAbi, statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi],
			[abis.questionForkerAbi, statoblast_questions_QuestionForker_QuestionForker.abi],
			[abis.securityPoolCapitalLedgerAbi, statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger.abi],
			[abis.securityPoolCapitalLensAbi, statoblast_securityPool_capital_SecurityPoolCapitalLens_SecurityPoolCapitalLens.abi],
			[abis.securityPoolRepairAuctionAbi, statoblast_securityPool_repair_SecurityPoolRepairAuction_SecurityPoolRepairAuction.abi],
			[abis.openOracleAbi, statoblast_openOracle_OpenOracle_OpenOracle.abi],
			[abis.weth9Abi, statoblast_WETH9_WETH9.abi],
			[abis.multicall3Abi, statoblast_Multicall3_Multicall3.abi],
			[abis.erc1155Abi, statoblast_tokens_ERC1155_ERC1155.abi],
			[abis.shareTokenAbi, statoblast_tokens_ShareToken_ShareToken.abi],
			[abis.twoWayConstantProductFactoryAbi, trading_TwoWayConstantProductFactory_TwoWayConstantProductFactory.abi],
			[abis.twoWayConstantProductPairAbi, trading_TwoWayConstantProductPair_TwoWayConstantProductPair.abi],
			[abis.twoWayConstantProductRouterAbi, trading_TwoWayConstantProductRouter_TwoWayConstantProductRouter.abi],
			[abis.genesisUniswapV3SeederAbi, chaos_GenesisUniswapV3Seeder_GenesisUniswapV3Seeder.abi],
		]
		for (const [abi, artifact] of expected) expect(items(abi)).toEqual(artifact)
	})

	test('the escalation game ABI matches the game artifact', () => {
		expect(items(abis.escalationGameAbi)).toEqual(statoblast_escalation_EscalationGame_EscalationGame.abi)
	})

	test('the generic ERC-20 ABI is the standard token surface of the compiled ReputationToken artifact', () => {
		const standard = ReputationToken_ReputationToken.abi.filter(item => item.type === 'function' && erc20Functions.has(item.name))
		expect(standard).toHaveLength(erc20Functions.size)
		expect(items(abis.erc20Abi)).toEqual(standard)
	})

	test('the named events are the compiled artifact events', () => {
		expect(generated(abis.deployQuestionLedgerEvent)).toEqual(event(statoblast_factories_SecurityPoolFactory_SecurityPoolFactory.abi, 'DeployQuestionLedger'))
	})

	test('every generated export is covered by an artifact assertion', () => {
		const asserted = new Set([
			'genesisReputationTokenAbi',
			'erc20Abi',
			'zoltarAbi',
			'zoltarQuestionDataAbi',
			'securityPoolFactoryAbi',
			'securityPoolAbi',
			'securityPoolForkCoordinatorAbi',
			'securityPoolSettlementAbi',
			'securityPoolReporterLedgerAbi',
			'securityPoolCommitmentIndexAbi',
			'questionLedgerAbi',
			'sharedPoolPriceFeedAbi',
			'questionForkerAbi',
			'openOracleAbi',
			'weth9Abi',
			'multicall3Abi',
			'erc1155Abi',
			'shareTokenAbi',
			'twoWayConstantProductFactoryAbi',
			'twoWayConstantProductPairAbi',
			'twoWayConstantProductRouterAbi',
			'genesisUniswapV3SeederAbi',
			'escalationGameAbi',
			'deployQuestionLedgerEvent',
			'securityPoolRuntimeIdentities',
			'securityPoolCapitalLedgerAbi',
			'securityPoolCapitalLensAbi',
			'securityPoolRepairAuctionAbi',
		])
		expect(Object.keys(abis).sort()).toEqual([...asserted].sort())
	})
})

import { readFile } from 'node:fs/promises'
import { verifyRuntimeIdentity } from '../src/monitoring/runtime-identity.ts'
import { isHex } from '../src/ethereum.ts'

const contractSourcePaths: Readonly<Record<string, string>> = {
	SecurityPool: 'contracts/statoblast/securityPool/SecurityPool.sol',
	SecurityPoolCapitalLedger: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalLedger.sol',
	SecurityPoolCommitmentIndex: 'contracts/statoblast/securityPool/commitments/SecurityPoolCommitmentIndex.sol',
	SecurityPoolCapitalFeeStreams: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalFeeStreams.sol',
	SecurityPoolSettlement: 'contracts/statoblast/securityPool/settlement/SecurityPoolSettlement.sol',
	SecurityPoolSettlementBook: 'contracts/statoblast/securityPool/settlement/SecurityPoolSettlementBook.sol',
	SecurityPoolReporterLedger: 'contracts/statoblast/securityPool/reporting/SecurityPoolReporterLedger.sol',
	SecurityPoolForkCoordinator: 'contracts/statoblast/securityPool/fork/SecurityPoolForkCoordinator.sol',
	SecurityPoolCapitalLifecycleDelegate: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalLifecycleDelegate.sol',
	SecurityPoolCapitalRepairAuctionDelegate: 'contracts/statoblast/securityPool/capital/SecurityPoolCapitalRepairAuctionDelegate.sol',
	SecurityPoolRepairAuction: 'contracts/statoblast/securityPool/repair/SecurityPoolRepairAuction.sol',
	Multicall3: 'contracts/statoblast/Multicall3.sol',
}

test('security pool runtime identities authenticate the complete compiled custody tree', async () => {
	const raw: unknown = JSON.parse(await readFile(new URL('../../../solidity/artifacts/Contracts.json', import.meta.url), 'utf8'))
	if (typeof raw !== 'object' || raw === null) throw new Error('Artifact document missing')
	const contracts: unknown = Reflect.get(raw, 'contracts')
	if (typeof contracts !== 'object' || contracts === null) throw new Error('Artifact contracts missing')
	for (const [name, identity] of Object.entries(abis.securityPoolRuntimeIdentities)) {
		const sourcePath = contractSourcePaths[name]
		if (sourcePath === undefined) throw new Error(`Missing source path for ${name}`)
		const source: unknown = Reflect.get(contracts, sourcePath)
		if (typeof source !== 'object' || source === null) throw new Error(`Missing source ${name}`)
		const artifact: unknown = Reflect.get(source, name)
		if (typeof artifact !== 'object' || artifact === null) throw new Error(`Missing artifact ${name}`)
		const evm: unknown = Reflect.get(artifact, 'evm')
		if (typeof evm !== 'object' || evm === null) throw new Error('Missing EVM artifact')
		const deployed: unknown = Reflect.get(evm, 'deployedBytecode')
		if (typeof deployed !== 'object' || deployed === null) throw new Error('Missing deployed artifact')
		const bytecode: unknown = Reflect.get(deployed, 'object')
		const code: `0x${string}` = `0x${String(bytecode)}`
		if (!isHex(code)) throw new Error('Malformed artifact runtime')
		expect(() => verifyRuntimeIdentity(code, identity, name)).not.toThrow()
		expect(identity.immutableReferences).toEqual(Reflect.get(deployed, 'immutableReferences'))
	}
})
