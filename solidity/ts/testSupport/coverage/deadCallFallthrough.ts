const CALL_OPCODES = new Set([0xf1, 0xf2, 0xf4, 0xfa])
const JUMPDEST = 0x5b
const JUMPI = 0x57
const ISZERO = 0x15
const POP = 0x50
const PUSH0 = 0x5f
const PUSH1 = 0x60
const PUSH32 = 0x7f
const DUP1 = 0x80
const DUP16 = 0x8f
const SWAP1 = 0x90
const SWAP16 = 0x9f
// The pattern is a handful of instructions; longer straight-line windows are left alone.
const MAX_WINDOW_INSTRUCTIONS = 16

type StackValue = 'success' | 'failure' | 'unknown'

const negatedValue: Record<StackValue, StackValue> = { success: 'failure', failure: 'success', unknown: 'unknown' }

const pushArgumentLength = (opcode: number): number => (opcode >= PUSH1 && opcode <= PUSH32 ? opcode - PUSH1 + 1 : 0)

/**
 * After an external call the optimizer emits `if iszero(success) revert` and then a second jump taken when the call
 * succeeded. The instructions that fall through the second jump can never run, yet the source map assigns them to the
 * calling statement, which would make that statement look executable but unexecuted. This follows the call's success
 * flag through stack shuffles in the straight-line code after each call and returns the program counters of such dead
 * fall-through instructions, up to the next jump destination. Any instruction it does not model ends the search, so it
 * never marks reachable code.
 */
export const findDeadCallFallthroughPcs = (bytecode: Buffer): ReadonlySet<number> => {
	const dead = new Set<number>()
	for (let pc = 0; pc < bytecode.length; pc += 1 + pushArgumentLength(bytecode[pc] ?? 0)) {
		if (!CALL_OPCODES.has(bytecode[pc] ?? -1)) continue
		const stack: StackValue[] = ['success']
		const at = (depth: number): StackValue => stack[stack.length - 1 - depth] ?? 'unknown'
		const ensureDepth = (depth: number) => {
			while (stack.length <= depth) stack.unshift('unknown')
		}
		let failureHandled = false
		let cursor = pc + 1
		for (let step = 0; step < MAX_WINDOW_INSTRUCTIONS && cursor < bytecode.length; step++) {
			const opcode = bytecode[cursor]
			if (opcode === undefined) break
			const next = cursor + 1 + pushArgumentLength(opcode)
			if (opcode === PUSH0 || (opcode >= PUSH1 && opcode <= PUSH32)) stack.push('unknown')
			else if (opcode >= DUP1 && opcode <= DUP16) stack.push(at(opcode - DUP1))
			else if (opcode >= SWAP1 && opcode <= SWAP16) {
				const depth = opcode - SWAP1 + 1
				ensureDepth(depth)
				const top = stack.length - 1
				const other = top - depth
				const topValue = stack[top] ?? 'unknown'
				stack[top] = stack[other] ?? 'unknown'
				stack[other] = topValue
			} else if (opcode === POP) stack.pop()
			else if (opcode === ISZERO) {
				const value = stack.pop() ?? 'unknown'
				stack.push(negatedValue[value])
			} else if (opcode === JUMPI) {
				stack.pop()
				const condition = stack.pop() ?? 'unknown'
				if (condition === 'failure') {
					failureHandled = true
				} else if (condition === 'success' && failureHandled) {
					for (let deadPc = next; deadPc < bytecode.length && bytecode[deadPc] !== JUMPDEST; deadPc += 1 + pushArgumentLength(bytecode[deadPc] ?? 0)) dead.add(deadPc)
					break
				} else break
			} else break
			cursor = next
		}
	}
	return dead
}
