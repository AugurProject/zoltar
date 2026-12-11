import { expect, test } from 'bun:test'
import type { UnreachableFinding } from './unreachable-ast.mts'
import { applyBaseline, githubAnnotations, sarifReport } from './unreachable-output.mts'

const finding = (line: number, message = 'never used'): UnreachableFinding => ({ file: 'solidity/contracts/A.sol', line, column: 2, kind: 'unused-function', message })

test('a baseline accepts each listed finding once, by file, kind, and message, and lists entries that no longer occur', () => {
	const baseline = [
		{ file: 'solidity/contracts/A.sol', kind: 'unused-function', message: 'never used' },
		{ file: 'solidity/contracts/A.sol', kind: 'unused-function', message: 'fixed since' },
	]
	// A moved line still matches; a second identical finding is new.
	const { fresh, stale } = applyBaseline([finding(40), finding(41), finding(42, 'other')], baseline)
	expect(fresh.map(entry => [entry.line, entry.message])).toEqual([
		[41, 'never used'],
		[42, 'other'],
	])
	expect(stale).toEqual([{ file: 'solidity/contracts/A.sol', kind: 'unused-function', message: 'fixed since' }])
})

test('baseline matching ignores numbers in messages, such as the line an earlier statement moved to', () => {
	const baseline = [{ file: 'solidity/contracts/A.sol', kind: 'unused-function', message: 'condition is always true here: line 12 already established it' }]
	expect(applyBaseline([finding(30, 'condition is always true here: line 14 already established it')], baseline)).toEqual({ fresh: [], stale: [] })
})

test('GitHub annotations escape workflow command syntax', () => {
	expect(githubAnnotations([{ ...finding(7, 'a: b, 100%\nnext'), file: 'a,b.sol' }])).toEqual(['::error file=a%2Cb.sol,line=7,col=2,title=unreachable Solidity%3A unused-function::a: b, 100%25%0Anext'])
})

test('SARIF output lists one rule per kind and one located result per finding', () => {
	const log: unknown = JSON.parse(sarifReport([finding(3), finding(5)]))
	expect(log).toMatchObject({
		version: '2.1.0',
		runs: [
			{
				tool: { driver: { rules: [{ id: 'unused-function' }] } },
				results: [
					{ ruleId: 'unused-function', message: { text: 'never used' }, locations: [{ physicalLocation: { artifactLocation: { uri: 'solidity/contracts/A.sol' }, region: { startLine: 3, startColumn: 2 } } }] },
					{ ruleId: 'unused-function', locations: [{ physicalLocation: { region: { startLine: 5 } } }] },
				],
			},
		],
	})
})
