import { test } from 'bun:test'
import { findDeadCallFallthroughPcs } from '../testSupport/coverage/deadCallFallthrough'
import { provenUnreachableImportedLines } from '../testSupport/coverage/sourceMapCoverageGaps'
import { getSegmentAttributedLinesForTest, getSolidityCoverableLineNumbersForTest, resolveTraceCreationInputsForTest, resolveTraceStepAddressesForTest } from '../testSupport/coverage/traceToSource'
import assert from '../testSupport/simulator/utils/assert'

test('coverage excludes proven-unreachable lines only from imported contracts the repository must not modify', () => {
	const importedContracts = ['solidity/contracts/statoblast/openOracle/OpenOracle.sol', 'solidity/contracts/statoblast/WETH9.sol', 'solidity/contracts/statoblast/Multicall3.sol']
	for (const exclusion of provenUnreachableImportedLines) assert.ok(importedContracts.includes(exclusion.sourcePath), `${exclusion.sourcePath} is first-party; delete its dead code instead of excluding it`)
})

test('coverage trace resolution attributes nested creation frames and their calls to the creation key', () => {
	const rootAddress = '0x0000000000000000000000000000000000000011'
	const calleeAddress = '0x0000000000000000000000000000000000000022'
	const calleeWord = `0x${calleeAddress.slice(2).padStart(64, '0')}`
	const resolved = resolveTraceStepAddressesForTest(
		[
			{ depth: 1, op: 'CREATE', pc: 10 },
			{ depth: 2, op: 'PUSH1', pc: 0 },
			{ depth: 2, op: 'CALL', pc: 1, stack: ['0x0', calleeWord, '0x0'] },
			{ depth: 3, op: 'PUSH1', pc: 0 },
			{ depth: 2, op: 'STOP', pc: 2 },
			{ depth: 1, op: 'CREATE2', pc: 11 },
			{ depth: 1, op: 'POP', pc: 12 },
		],
		rootAddress,
	)

	assert.deepStrictEqual(
		resolved.map(step => step.codeAddress),
		[rootAddress, 'creation:0', 'creation:0', calleeAddress, 'creation:0', rootAddress, rootAddress],
	)
})

test('coverage creation inputs align call-tracer initcode with nested creation frames in execution order', () => {
	const structLogs = [
		{ depth: 1, op: 'CREATE', pc: 0 },
		{ depth: 2, op: 'CREATE2', pc: 0 },
		{ depth: 3, op: 'STOP', pc: 0 },
		{ depth: 2, op: 'STOP', pc: 1 },
		{ depth: 1, op: 'CREATE', pc: 1 },
		{ depth: 1, op: 'STOP', pc: 2 },
	]
	const callTrace = (calls: readonly unknown[]) => ({ type: 'CALL', input: '0x', calls })
	const outer = {
		type: 'CREATE',
		input: '0xaa',
		calls: [
			{ type: 'STATICCALL', input: '0x01' },
			{ type: 'CREATE2', input: '0xbb' },
		],
	}
	const failedBeforeEntry = { type: 'CREATE', input: '0xcc' }

	assert.deepStrictEqual(
		[...resolveTraceCreationInputsForTest(structLogs, callTrace([outer, failedBeforeEntry]))],
		[
			['creation:0', '0xaa'],
			['creation:1', '0xbb'],
		],
		'a tracer that reports every creation aligns with every CREATE opcode and skips frames that never ran',
	)
	assert.deepStrictEqual(
		[...resolveTraceCreationInputsForTest(structLogs, callTrace([outer]))],
		[
			['creation:0', '0xaa'],
			['creation:1', '0xbb'],
		],
		'a tracer that omits creations that never ran aligns with the entered frames',
	)
	assert.deepStrictEqual([...resolveTraceCreationInputsForTest(structLogs, callTrace([{ type: 'CREATE', input: '0xaa' }]))], [], 'an inconsistent creation count leaves frames unattributed')
	assert.deepStrictEqual([...resolveTraceCreationInputsForTest(structLogs, undefined)], [], 'a missing call trace leaves frames unattributed')
})

test('coverage attributes each source-map segment only to the executable line where it starts', () => {
	const lines = ['contract SegmentAttribution {', '    function choose(bool first) external returns (uint256 result) {', '        if (first) {', '            result = 1;', '        } else {', '            result = 2;', '        }', '    }', '}']
	const source = lines.join('\n')
	const offsetOf = (text: string) => {
		const offset = source.indexOf(text)
		if (offset === -1) throw new Error(`Missing fixture text: ${text}`)
		return offset
	}
	const ifStatement = source.slice(offsetOf('if (first)'), offsetOf('        }\n    }') + '        }'.length)

	assert.deepStrictEqual(getSegmentAttributedLinesForTest(source, offsetOf('if (first)'), ifStatement.length), [3], 'an enclosing if statement must not credit either branch body')
	assert.deepStrictEqual(getSegmentAttributedLinesForTest(source, offsetOf('result = 2'), 'result = 2'.length), [6])
	assert.deepStrictEqual(getSegmentAttributedLinesForTest(source, 0, source.length), [], 'the contract scope credits no lines')
	assert.deepStrictEqual(getSegmentAttributedLinesForTest(source, offsetOf('function choose'), source.length - offsetOf('function choose') - 2), [], 'a function-wide segment starts on a signature line, which is not executable')
})

test('coverage drops only the fall-through of a success jump that follows a handled call failure', () => {
	const deadPcs = (hex: string) => [...findDeadCallFallthroughPcs(Buffer.from(hex, 'hex'))]
	// CALL; DUP1; ISZERO; PUSH1 revert; JUMPI; PUSH1 continue; JUMPI; POP; STOP; JUMPDEST; STOP
	assert.deepStrictEqual(deadPcs('f1801560105760205750005b00'), [9, 10], 'the fall-through after the success jump is unreachable up to the next jump destination')
	// The same success jump without a prior failure check can fall through on failure.
	assert.deepStrictEqual(deadPcs('f18060205750005b00'), [])
	// A jump on an unrelated value says nothing about the call result.
	assert.deepStrictEqual(deadPcs('f18015601057600160205750005b00'), [])
	// Unmodelled instructions end the search instead of guessing.
	assert.deepStrictEqual(deadPcs('f18015601057800160205750005b00'), [])
})

test('coverage classifier keeps known untraceable source-map lines from manifest out of production totals', () => {
	const cases = [
		{
			sourcePath: '/tmp/solidity/contracts/statoblast/openOracle/OpenOracle.sol',
			source: ['contract OpenOracle {', '    function dispute() external {', '        tokenHolder[disputer][token2] += oldAmount2 - token2Needed;', '    }', '}'],
		},
		{
			sourcePath: '/tmp/solidity/contracts/statoblast/EscalationGameSettlement.sol',
			source: ['contract EscalationGameSettlement {', '    function withdrawDeposit(', '        uint256 claimIndex,', '        BinaryOutcomes.BinaryOutcome selectedOutcome', '    ) public {', "        require(selectedOutcome != BinaryOutcomes.BinaryOutcome.None, 'No outcome');", '    }', '}'],
		},
	]

	for (const { sourcePath, source } of cases) {
		assert.deepStrictEqual(getSolidityCoverableLineNumbersForTest(sourcePath, source.join('\n')), [], `${sourcePath} should exclude manifest-covered source-map gaps`)
	}
})
