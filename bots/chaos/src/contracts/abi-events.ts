import { keccak256, toHex, type Abi, type AbiParameter, type Hash } from '@zoltar/bot-shared/ethereum'

/** The inputs of the one `name` event of a generated contract ABI; a removed or overloaded event fails as the module loads. */
function abiEventInputs(abi: Abi, name: string): readonly AbiParameter[] {
	const events = abi.filter(item => item.type === 'event' && item.name === name)
	const [event] = events
	if (event === undefined || events.length !== 1 || event.inputs === undefined) throw new Error(`Expected exactly one ${name} event in the generated ABI`)
	return event.inputs
}

/** The canonical ABI type of a parameter, expanding tuples into their component types. */
function canonicalType(parameter: AbiParameter): string {
	if (!parameter.type.startsWith('tuple')) return parameter.type
	return `(${(parameter.components ?? []).map(canonicalType).join(',')})${parameter.type.slice('tuple'.length)}`
}

/** The canonical signature of `name`, such as `Transfer(address,address,uint256)`, read from the generated ABI. */
export function abiEventSignature(abi: Abi, name: string): string {
	return `${name}(${abiEventInputs(abi, name).map(canonicalType).join(',')})`
}

/** The human-readable declaration of `name` from the generated ABI, accepted by `parseAbiItem`. */
export function abiEventDeclaration(abi: Abi, name: string): string {
	const inputs = abiEventInputs(abi, name).map(input => `${canonicalType(input)}${input.indexed === true ? ' indexed' : ''}${input.name === undefined || input.name === '' ? '' : ` ${input.name}`}`)
	return `event ${name}(${inputs.join(', ')})`
}

/** The topic0 of `name`, read from the generated ABI. */
export function abiEventTopic(abi: Abi, name: string): Hash {
	return keccak256(toHex(abiEventSignature(abi, name)))
}
