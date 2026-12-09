import { encodeAbiParameters, encodeDeployData, getCreate2Address, keccak256, type Abi, type Address } from '@zoltar/core-shared/evm/ethereum'

type PairArtifact = Readonly<{ abi: Abi; evm: Readonly<{ bytecode: Readonly<{ object: string }> }> }>

/**
 * The address a factory's `createPair` deploys a question ledger's pair to with CREATE2: the salt is the ABI-encoded
 * ledger, and the init code is the pair's creation code with its constructor arguments.
 */
export function pairAddress(pairArtifact: PairArtifact, { factory, questionLedger, feeBps, predeploymentShareSink }: { factory: Address; questionLedger: Address; feeBps: bigint; predeploymentShareSink: Address }): Address {
	const salt = keccak256(encodeAbiParameters([{ type: 'address' }], [questionLedger]))
	const bytecode = encodeDeployData({ abi: pairArtifact.abi, bytecode: `0x${pairArtifact.evm.bytecode.object}`, args: [questionLedger, feeBps, predeploymentShareSink] })
	return getCreate2Address({ from: factory, salt, bytecode })
}
