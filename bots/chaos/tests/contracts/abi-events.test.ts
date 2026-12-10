import { describe, expect, test } from 'bun:test'
import * as abis from '@zoltar/bot-shared/contracts/abi'
import { parseAbiItem, toEventSelector, type Abi } from '@zoltar/core-shared/evm/ethereum'
import { abiEventDeclaration, abiEventSignature, abiEventTopic } from '../../src/contracts/abi-events.ts'

const isAbi = (value: unknown): value is Abi => Array.isArray(value)
const generatedAbis: readonly Abi[] = Object.values(abis).flatMap((value): Abi[] => (isAbi(value) ? [value] : []))

describe('generated ABI event helpers', () => {
	test('derive every generated event exactly as the ABI encoder does', () => {
		let checked = 0
		for (const abi of generatedAbis) {
			const events = abi.filter(item => item.type === 'event')
			for (const event of events) {
				const name = event.name
				if (name === undefined) throw new Error('Generated event without a name')
				// Overloaded events are ambiguous by name, so the helpers refuse them.
				if (events.filter(other => other.name === name).length !== 1) {
					expect(() => abiEventTopic(abi, name)).toThrow('Expected exactly one')
					continue
				}
				const selector = toEventSelector(event)
				expect(abiEventTopic(abi, name)).toBe(selector)
				expect(abiEventSignature(abi, name).startsWith(`${name}(`)).toBe(true)
				const parsed = parseAbiItem(abiEventDeclaration(abi, name))
				if (parsed.type !== 'event') throw new Error('Declaration did not parse as an event')
				expect(toEventSelector(parsed)).toBe(selector)
				checked += 1
			}
		}
		expect(checked).toBeGreaterThan(0)
	})

	test('escalation deposits use the six-field DepositOnOutcome event', () => {
		expect(abiEventSignature(abis.escalationGameAbi, 'DepositOnOutcome')).toBe('DepositOnOutcome(address,uint8,uint256,uint256,uint256,uint256)')
	})

	test('a missing event fails loudly', () => {
		expect(() => abiEventTopic(abis.escalationGameAbi, 'NoSuchEvent')).toThrow('Expected exactly one NoSuchEvent event')
	})
})
