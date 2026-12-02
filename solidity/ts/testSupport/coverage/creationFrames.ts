import { isObjectRecord } from '@zoltar/core-shared/validation/guards'

export type CreationFrame = { readonly key: string; readonly entered: boolean }

export const isCreationOp = (op: unknown): boolean => typeof op === 'string' && (op.toUpperCase() === 'CREATE' || op.toUpperCase() === 'CREATE2')

// Creation frames have no code address while their initcode runs, so they are keyed by their order in the trace.
export const creationFrameKey = (index: number): string => `creation:${index.toString()}`
export const rootCreationFrameKey = 'creation:root'
export const isCreationFrameKey = (codeAddress: string | undefined): boolean => codeAddress?.startsWith('creation:') === true

// Pre-order traversal of a callTracer tree matches the order in which CREATE and CREATE2 opcodes appear in struct logs.
const collectCallTracerCreationInputs = (frame: unknown, inputs: string[]): void => {
	if (!isObjectRecord(frame)) return
	const calls = frame['calls']
	if (!Array.isArray(calls)) return
	for (const child of calls) {
		if (!isObjectRecord(child)) continue
		if (isCreationOp(child['type'])) inputs.push(typeof child['input'] === 'string' ? child['input'] : '')
		collectCallTracerCreationInputs(child, inputs)
	}
}

export const parseCallTracerCreationInputs = (callTrace: unknown): readonly string[] => {
	const inputs: string[] = []
	collectCallTracerCreationInputs(callTrace, inputs)
	return inputs
}

/**
 * Pairs each nested creation frame with its initcode. A tracer may omit creations that fail before entering
 * their initcode, so the inputs are aligned either with every CREATE opcode or with the frames that executed;
 * any other shape is ambiguous and leaves the frames unattributed rather than guessing.
 */
export const alignCreationInputs = (creationFrames: readonly CreationFrame[], inputs: readonly string[]): Map<string, string> => {
	const result = new Map<string, string>()
	const enteredFrames = creationFrames.filter(frame => frame.entered)
	let alignedFrames: readonly CreationFrame[]
	if (inputs.length === creationFrames.length) alignedFrames = creationFrames
	else if (inputs.length === enteredFrames.length) alignedFrames = enteredFrames
	else return result
	for (const [index, frame] of alignedFrames.entries()) {
		const input = inputs[index]
		if (input !== undefined && input !== '' && frame.entered) result.set(frame.key, input)
	}
	return result
}
