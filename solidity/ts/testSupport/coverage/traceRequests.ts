import { isObjectRecord } from '@zoltar/core-shared/validation/guards'

export type RpcRequest = (args: { method: string; params?: unknown[] | undefined }) => Promise<unknown>

export type RpcTransactionReceiptData = {
	readonly to?: string
	readonly contractAddress?: string
}

export type RpcTransactionRequest = {
	readonly to?: string
	readonly data?: string
}

export const parseTraceSteps = (traceResponse: unknown): unknown[] => {
	if (!isObjectRecord(traceResponse)) return []
	const structLogs = traceResponse['structLogs']
	return Array.isArray(structLogs) ? structLogs : []
}

function isIgnorableTraceRequestError(error: unknown) {
	if (typeof error !== 'object' || error === null) return false

	const errorCode = 'code' in error ? error.code : undefined
	if (errorCode === -32601 || errorCode === -32000) return true

	const errorMessage = 'message' in error && typeof error.message === 'string' ? error.message.toLowerCase() : undefined
	if (errorMessage === undefined) return false
	return errorMessage.includes('debug_tracetransaction') || errorMessage.includes('method not found') || errorMessage.includes('resource not found') || errorMessage.includes('transaction not found')
}

const structLogTracerConfig = { disableStack: false, disableMemory: true, disableStorage: true }
// Struct logs omit memory, so nested initcode is recovered from the call tracer only when a trace creates contracts.
export const callTracerConfig = { tracer: 'callTracer' }

export const requestTrace = async (request: RpcRequest, transactionHash: string, tracerConfig: Record<string, unknown> = structLogTracerConfig): Promise<unknown> => {
	try {
		return await request({
			method: 'debug_traceTransaction',
			params: [transactionHash, tracerConfig],
		})
	} catch (error) {
		if (!isIgnorableTraceRequestError(error)) throw error
		return undefined
	}
}

export const requestTraceCall = async (options: { readonly request: RpcRequest; readonly transaction: RpcTransactionRequest; readonly blockNumberOrHash?: unknown; readonly stateOverrides?: unknown; readonly blockOverrides?: unknown }, tracerConfig: Record<string, unknown> = structLogTracerConfig): Promise<unknown> => {
	try {
		const traceCallConfig: Record<string, unknown> = { ...tracerConfig }
		if (options.stateOverrides !== undefined) traceCallConfig['stateOverrides'] = options.stateOverrides
		if (options.blockOverrides !== undefined) traceCallConfig['blockOverrides'] = options.blockOverrides
		return await options.request({
			method: 'debug_traceCall',
			params: [options.transaction, options.blockNumberOrHash ?? 'latest', traceCallConfig],
		})
	} catch (error) {
		if (!isIgnorableTraceRequestError(error)) throw error
		return undefined
	}
}
