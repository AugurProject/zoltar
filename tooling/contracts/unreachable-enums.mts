import { type AnalyzedSource, child, expressionKey, type Report, type SolcNode, text, typeDescription, walk, walkWithParents } from './unreachable-ast.mts'
import type { ConstantLookup } from './unreachable-control-flow.mts'
import { isSideEffectFree, unparenthesized } from './unreachable-facts.mts'
import { integerOrEnum, possibleValues, type StateAnalysis, stateOperand } from './unreachable-state.mts'

/** The value an else-if chain tests and the values one link accepts: `x == A`, `A == x`, and `||` of those. */
type Link = { subject: SolcNode; key: string; values: Set<bigint> }

function parseLink(condition: SolcNode | undefined, analysis: StateAnalysis, constantValue: ConstantLookup): Link | undefined {
	if (condition === undefined) return undefined
	const node = unparenthesized(condition)
	const operator = node.nodeType === 'BinaryOperation' ? text(node, 'operator') : undefined
	const left = child(node, 'leftExpression')
	const right = child(node, 'rightExpression')
	if (left === undefined || right === undefined) return undefined
	if (operator === '||') {
		const first = parseLink(left, analysis, constantValue)
		const second = parseLink(right, analysis, constantValue)
		return first === undefined || second === undefined || first.key !== second.key ? undefined : { ...first, values: new Set([...first.values, ...second.values]) }
	}
	if (operator !== '==') return undefined
	for (const [subject, other] of [
		[left, right],
		[right, left],
	] as const) {
		const value = integerOrEnum(other, constantValue, analysis.enumValues)
		const inner = unparenthesized(subject)
		if (value !== undefined && integerOrEnum(inner, constantValue, analysis.enumValues) === undefined && isSideEffectFree(inner)) return { subject: inner, key: expressionKey(inner), values: new Set([value]) }
	}
	return undefined
}

function enumIdOf(node: SolcNode): number | undefined {
	const match = /^t_enum\$_.*?_\$(\d+)/.exec(typeDescription(node, 'typeIdentifier') ?? '')?.[1]
	return match === undefined ? undefined : Number(match)
}

/** Every value the subject can hold: what state can be assigned or reach, or else every member of its enum type. */
function universe(subject: SolcNode, analysis: StateAnalysis, reachable: ReadonlyMap<number, readonly bigint[]>): readonly bigint[] | undefined {
	const state = stateOperand(subject, analysis)
	const values = state === undefined ? undefined : (reachable.get(state) ?? possibleValues(state, analysis))
	if (values !== undefined) return values
	const enumId = enumIdOf(subject)
	const names = enumId === undefined ? undefined : analysis.enumNames.get(enumId)
	return names?.map((_, index) => BigInt(index))
}

function render(values: Iterable<bigint>, subject: SolcNode, analysis: StateAnalysis): string {
	const enumId = enumIdOf(subject)
	const names = enumId === undefined ? undefined : analysis.enumNames.get(enumId)
	return [...values]
		.sort((left, right) => (left < right ? -1 : 1))
		.map(value => names?.[Number(value)] ?? value.toString())
		.join(', ')
}

export type EnumChainContext = { sources: readonly AnalyzedSource[]; shouldReport: (file: string) => boolean; report: Report; constantValue: ConstantLookup }

/**
 * Reports else-if chains that test one value against constants until every value it can hold is handled: the link that
 * handles the last remaining values is always true when reached, so the final `else` can never run. A chain over state
 * counts only the values the state can hold; one over an enum counts its members, which ABI decoding enforces.
 */
export function reportExhaustedEnumChains({ sources, shouldReport, report, constantValue }: EnumChainContext, analysis: StateAnalysis, reachable: ReadonlyMap<number, readonly bigint[]>): void {
	for (const { file, ast } of sources) {
		if (!shouldReport(file)) continue
		const continuations = new Set<SolcNode>()
		walkWithParents(ast, (node, parent) => {
			if (node.nodeType === 'IfStatement' && parent?.nodeType === 'IfStatement' && child(parent, 'falseBody') === node) continuations.add(node)
		})
		walk(ast, head => {
			if (head.nodeType !== 'IfStatement' || continuations.has(head)) return true
			const first = parseLink(child(head, 'condition'), analysis, constantValue)
			const values = first === undefined ? undefined : universe(first.subject, analysis, reachable)
			if (first === undefined || values === undefined) return true
			const remaining = new Set(values)
			for (let link: SolcNode | undefined = head; link?.nodeType === 'IfStatement'; link = child(link, 'falseBody')) {
				const parsed = parseLink(child(link, 'condition'), analysis, constantValue)
				if (parsed === undefined || parsed.key !== first.key) break
				if (link !== head && remaining.size === 0) {
					report(link, 'exhausted-enum', `branch can never execute: the conditions before it handle every value the tested expression can hold (${render(values, first.subject, analysis)})`)
					break
				}
				if (link !== head && [...remaining].every(value => parsed.values.has(value))) {
					const handled = render(remaining, first.subject, analysis)
					const condition = child(link, 'condition') ?? link
					report(condition, 'exhausted-enum', `condition is always true when reached: the branches before it leave only ${handled}`)
					const rest = child(link, 'falseBody')
					if (rest !== undefined) report(rest, 'exhausted-enum', `branch can never execute: the conditions before it handle every value the tested expression can hold (${render(values, first.subject, analysis)})`)
					break
				}
				for (const value of parsed.values) remaining.delete(value)
			}
			return true
		})
	}
}
