import { test } from 'bun:test'
import { readFileSync } from 'node:fs'
import { join } from 'node:path'
import assert from '../testSupport/simulator/utils/assert'
import { getContractOutput, loadContractsJson, normalizeStorageLayout } from './contractArtifactHelpers'

test('QuestionLedger clone storage holds only per-ledger state, packing the state flags into one slot', () => {
	const artifacts = loadContractsJson(import.meta.dir)
	const layout = normalizeStorageLayout(getContractOutput(artifacts, 'contracts/statoblast/questions/QuestionLedger.sol', 'QuestionLedger')).map(entry => ({ label: entry.label, slot: entry.slot, offset: entry.offset, type: entry.type['label'] }))
	assert.deepStrictEqual(layout, [
		{ label: 'escalationGame', slot: '0', offset: 0, type: 'contract EscalationGame' },
		{ label: 'settlementCollateralAttoEth', slot: '1', offset: 0, type: 'uint256' },
		{ label: 'shareTokenSupplyAttoShares', slot: '2', offset: 0, type: 'uint256' },
		{ label: 'lastSettlementSecurityPoolTime', slot: '3', offset: 0, type: 'uint256' },
		{ label: 'systemState', slot: '4', offset: 0, type: 'enum SystemState' },
		{ label: 'hasInheritedForkOutcome', slot: '4', offset: 1, type: 'bool' },
		{ label: 'initialized', slot: '4', offset: 2, type: 'bool' },
		{ label: 'activated', slot: '4', offset: 3, type: 'bool' },
		{ label: 'initialEscalationGameDepositAttoRep', slot: '5', offset: 0, type: 'uint256' },
	])
})

test('QuestionLedger keeps low-level assembly outside the stateful ledger contract', () => {
	const questionLedgerSource = readFileSync(join(import.meta.dir, '../../contracts/statoblast/questions/QuestionLedger.sol'), 'utf8')
	assert.strictEqual(questionLedgerSource.match(/\bassembly\b/), null)
})

test('the factory binds exactly the clone words QuestionLedger reads, in its order', async () => {
	const { encodeAbiParameters, parseAbiParameters } = await import('@zoltar/core-shared/evm/ethereum')
	const { questionLedgerCloneBindings } = await import('../testSupport/evm/questionLedgerAddressDerivation')
	const ledger = {
		securityPool: '0x0000000000000000000000000000000000000001',
		parent: '0x0000000000000000000000000000000000000002',
		shareToken: '0x0000000000000000000000000000000000000003',
		priceFeed: '0x0000000000000000000000000000000000000004',
		repToken: '0x0000000000000000000000000000000000000005',
		universeId: 6n,
		questionId: 7n,
		statoblastSecurityMultiplierBps: 8n,
	} as const
	const bindings = questionLedgerCloneBindings(ledger)
	assert.strictEqual(bindings, encodeAbiParameters(parseAbiParameters('address, address, address, address, address, uint248, uint256, uint256'), Object.values(ledger)))
	const factorySource = readFileSync(join(import.meta.dir, '../../contracts/statoblast/factories/SecurityPoolFactory.sol'), 'utf8')
	assert.ok(factorySource.includes('abi.encode(securityPool, deployment.parent, deployment.shareToken, deployment.priceFeed, zoltar.getRepToken(deployment.universeId), deployment.universeId, deployment.questionId, deployment.statoblastSecurityMultiplierBps)'), 'factory bindings diverged from QuestionLedger order')
	const ledgerSource = readFileSync(join(import.meta.dir, '../../contracts/statoblast/questions/QuestionLedger.sol'), 'utf8')
	assert.ok(ledgerSource.includes('uint256 private constant BINDING_WORDS = 8;'))
})
