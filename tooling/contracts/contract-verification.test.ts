import { expect, spyOn, test } from 'bun:test'
import { promises as fs } from 'node:fs'
import { mkdtemp, rm } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import * as path from 'node:path'
import { repositoryRoot } from '../repo/root.mts'
import { buildVerificationPlan, getExplorerTargets, getSourcifyTarget, parseDeploymentManifest, verifyContractsWithExplorer, verifyContractsWithSourcify, type DeploymentManifest, type ExplorerFetch, type ExplorerTarget, type StandardJsonInputs, type VerificationJob } from './contract-verification.mts'
import { buildStandardJsonInputs, createArtifactLookup, main, parseVerificationRequest } from './verify-contracts.mts'
import { getDeploymentManifestFileName, getDeploymentManifestId } from './deployment-manifests.mts'

async function loadRealManifest(networkId: 'mainnet' | 'sepolia', genesisOutcome: 'yes' | 'no' = 'yes'): Promise<DeploymentManifest> {
	const rawManifest: unknown = JSON.parse(await fs.readFile(path.join(repositoryRoot, 'docs', getDeploymentManifestFileName(getDeploymentManifestId(networkId, genesisOutcome))), 'utf8'))
	return parseDeploymentManifest(rawManifest, networkId, genesisOutcome)
}

async function loadRealArtifactLookup() {
	return createArtifactLookup(JSON.parse(await fs.readFile(path.join(repositoryRoot, 'solidity', 'artifacts', 'Contracts.json'), 'utf8')))
}

test('every manifest deployment step is either verifiable or explicitly skipped, and every init code reproduces its manifest address', async () => {
	const artifactLookup = await loadRealArtifactLookup()
	for (const networkId of ['mainnet', 'sepolia'] as const) {
		for (const genesisOutcome of ['yes', 'no'] as const) {
			const manifest = await loadRealManifest(networkId, genesisOutcome)
			const plan = buildVerificationPlan(manifest, artifactLookup)
			expect(plan.skipped.map(step => step.id)).toEqual(['proxyDeployer'])
			expect(plan.jobs.map(job => job.id)).toEqual(manifest.deploymentSteps.map(step => step.id).filter(id => id !== 'proxyDeployer'))
		}
	}
})

test('verification authenticates the directly deployed escalation game factory without constructor arguments', async () => {
	const artifactLookup = await loadRealArtifactLookup()
	const manifest = await loadRealManifest('sepolia')
	const factoryStep = manifest.deploymentSteps.find(step => step.id === 'escalationGameFactory')
	if (factoryStep === undefined) throw new Error('Missing escalation game factory deployment')
	const factory = buildVerificationPlan(manifest, artifactLookup).jobs.find(job => job.id === 'escalationGameFactory')
	expect(factory).toEqual({
		address: factoryStep.address,
		compilerProfile: 'main',
		constructorArguments: '',
		contractIdentifier: 'contracts/statoblast/factories/EscalationGameFactory.sol:EscalationGameFactory',
		id: 'escalationGameFactory',
		label: factoryStep.label,
	})
})

test.each([
	{ error: 'its deployment step deploys', name: 'a derived address that contradicts its deployment step', tamper: (manifest: DeploymentManifest) => manifest.derivedContracts.map(contract => (contract.id === 'escalationGameFactory' ? { ...contract, address: manifest.network.wethAddress } : contract)) },
	{ error: 'is not a deployment step', name: 'an unknown derived contract', tamper: (manifest: DeploymentManifest) => [...manifest.derivedContracts, { address: manifest.network.wethAddress, id: 'newDerivedModule', label: 'New' }] },
])('verification rejects $name instead of omitting it', async ({ error, tamper }) => {
	const artifactLookup = await loadRealArtifactLookup()
	const manifest = await loadRealManifest('sepolia')
	expect(() => buildVerificationPlan({ ...manifest, derivedContracts: tamper(manifest) }, artifactLookup)).toThrow(error)
})

test('manifest parsing rejects a different genesis outcome', async () => {
	const manifest = await loadRealManifest('sepolia', 'no')
	expect(() => parseDeploymentManifest(manifest, 'sepolia', 'yes')).toThrow('Expected yes genesis outcome, received no')
})

test('verification does not require a deployment for the internal scalar library', async () => {
	const artifactLookup = await loadRealArtifactLookup()
	for (const networkId of ['mainnet', 'sepolia'] as const) {
		const manifest = await loadRealManifest(networkId)
		const plan = buildVerificationPlan({ ...manifest, deploymentSteps: manifest.deploymentSteps.filter(step => step.id !== 'scalarOutcomes') }, artifactLookup)
		expect(plan.jobs.some(job => job.id === 'scalarOutcomes')).toBe(false)
		expect(plan.jobs.some(job => job.id === 'zoltarQuestionData')).toBe(true)
	}
})

test('verification jobs carry the deployed constructor arguments and compiler profiles', async () => {
	const artifactLookup = await loadRealArtifactLookup()
	const manifest = await loadRealManifest('sepolia')
	const plan = buildVerificationPlan(manifest, artifactLookup)
	const jobById = new Map(plan.jobs.map(job => [job.id, job]))
	const zoltar = jobById.get('zoltar')
	expect(zoltar?.constructorArguments).toContain(manifest.network.genesisRepTokenAddress.slice(2).toLowerCase())
	const shareTokenFactory = jobById.get('shareTokenFactory')
	const zoltarStep = manifest.deploymentSteps.find(step => step.id === 'zoltar')
	expect(shareTokenFactory?.constructorArguments).toBe(`000000000000000000000000${zoltarStep?.address.slice(2).toLowerCase() ?? ''}`)
	const openOracle = jobById.get('openOracle')
	expect(openOracle?.compilerProfile).toBe('openOracle')
	expect(openOracle?.contractIdentifier).toBe('src/OpenOracleSlim.sol:OpenOracle')
	const multicall3 = jobById.get('multicall3')
	expect(multicall3?.constructorArguments).toBe('')
})

test.each([
	{
		name: 'a manifest address that does not match the computed init code fails the plan',
		error: 'instead of the manifest address',
		tamper: (manifest: DeploymentManifest) => manifest.deploymentSteps.map(step => (step.id === 'zoltar' ? { ...step, address: manifest.network.wethAddress } : step)),
	},
	{
		name: 'tampered manifest constructor arguments fail the CREATE2 validation',
		error: 'instead of the manifest address',
		tamper: (manifest: DeploymentManifest) => manifest.deploymentSteps.map(step => (step.id === 'shareTokenFactory' ? { ...step, constructorArguments: `${'00'.repeat(12)}${manifest.network.wethAddress.slice(2).toLowerCase()}` } : step)),
	},
	{
		name: 'a verifiable step without recorded constructor arguments demands manifest regeneration',
		error: 'has no constructorArguments',
		tamper: (manifest: DeploymentManifest) => manifest.deploymentSteps.map(step => (step.id === 'zoltar' ? { address: step.address, id: step.id, label: step.label } : step)),
	},
	{
		name: 'an unknown deployment step demands a verification definition',
		error: 'has no contract-verification definition',
		tamper: (manifest: DeploymentManifest) => manifest.deploymentSteps.map(step => (step.id === 'multicall3' ? { ...step, id: 'newProtocolModule' } : step)),
	},
])('$name', async ({ error, tamper }) => {
	const artifactLookup = await loadRealArtifactLookup()
	const manifest = await loadRealManifest('sepolia')
	expect(() => buildVerificationPlan({ ...manifest, deploymentSteps: tamper(manifest) }, artifactLookup)).toThrow(error)
})

test('the compile module tolerates verification CLI arguments when imported instead of executed', async () => {
	const testRoot = await mkdtemp(path.join(tmpdir(), 'zoltar-compile-import-test-'))
	const importerPath = path.join(testRoot, 'import-compile.mts')
	await fs.writeFile(importerPath, `await import(${JSON.stringify(path.join(repositoryRoot, 'solidity', 'ts', 'compile.ts'))})\nconsole.log('compile-module-imported')\n`)
	try {
		const child = Bun.spawn([process.execPath, importerPath, '--chain-id=11155111'], { stderr: 'pipe', stdout: 'pipe' })
		const [exitCode, stdout, stderr] = await Promise.all([child.exited, new Response(child.stdout).text(), new Response(child.stderr).text()])
		expect(stderr).not.toContain('Unknown contract project')
		expect(stdout).toContain('compile-module-imported')
		expect(exitCode).toBe(0)
	} finally {
		await rm(testRoot, { force: true, recursive: true })
	}
})

test('requested chain ids default to mainnet and sepolia', () => {
	expect(parseVerificationRequest([])).toEqual({ kind: 'verify', chainIds: [1, 11155111] })
	expect(parseVerificationRequest(['--chain-id=11155111'])).toEqual({ kind: 'verify', chainIds: [11155111] })
	expect(() => parseVerificationRequest(['--chain-id=0x1'])).toThrow('canonical positive decimal integer')
})

test('verification arguments never widen help or a space-separated chain id to both networks', () => {
	expect(parseVerificationRequest(['--help'])).toEqual({ kind: 'help' })
	expect(parseVerificationRequest(['-h'])).toEqual({ kind: 'help' })
	expect(parseVerificationRequest(['--chain-id', '11155111'])).toEqual({ kind: 'verify', chainIds: [11155111] })
	expect(() => parseVerificationRequest(['--chain-id'])).toThrow('requires a chain ID value')
	expect(() => parseVerificationRequest(['11155111'])).toThrow('Unknown argument 11155111')
	expect(() => parseVerificationRequest(['--chainid=1'])).toThrow('Unknown argument --chainid=1')
})

test('verification help submits nothing', async () => {
	const log = spyOn(console, 'log').mockImplementation(() => undefined)
	const fetchFn: ExplorerFetch = async () => {
		throw new Error('help must not contact an explorer')
	}
	try {
		expect(await main(['--help'], {}, { fetchFn, sleep: async () => undefined })).toBe(0)
		expect(log.mock.calls.map(call => String(call[0])).join('\n')).toContain('--chain-id')
	} finally {
		log.mockRestore()
	}
})

test('explorer targets cover Etherscan and Blockscout for known chains only', () => {
	const mainnetTargets = getExplorerTargets(1, { ETHERSCAN_API_KEY: 'key' })
	expect(mainnetTargets.map(target => target.name)).toEqual(['Etherscan', 'Blockscout'])
	expect(mainnetTargets[0]?.baseParameters['chainid']).toBe('1')
	expect(mainnetTargets[0]?.apiKey).toBe('key')
	expect(mainnetTargets[1]?.apiUrl).toBe('https://eth.blockscout.com/api')
	const sepoliaTargets = getExplorerTargets(11_155_111, {})
	expect(sepoliaTargets[0]?.apiKey).toBeUndefined()
	// GitHub Actions supplies an empty string when the secret is not configured.
	expect(getExplorerTargets(11_155_111, { ETHERSCAN_API_KEY: '' })[0]?.apiKey).toBeUndefined()
	expect(sepoliaTargets[1]?.apiUrl).toBe('https://eth-sepolia.blockscout.com/api')
	expect(getExplorerTargets(17_000, {})).toEqual([])
})

const testTarget: ExplorerTarget = {
	apiKey: 'test-key',
	apiUrl: 'https://api.example.invalid/api',
	baseParameters: { chainid: '11155111' },
	name: 'TestScan',
	requiresApiKey: true,
}

const testJob: VerificationJob = {
	address: '0xfAa07F49C2d97DCD49b7a2c1Ce34E0735896b626',
	compilerProfile: 'main',
	constructorArguments: 'abcd',
	contractIdentifier: 'contracts/Zoltar.sol:Zoltar',
	id: 'zoltar',
	label: 'Zoltar',
}

const testInputs: StandardJsonInputs = {
	main: { compilerVersion: 'v0.8.39+commit.ce47f2c8', inputJson: '{"language":"Solidity"}' },
	settlementBook: { compilerVersion: 'v0.8.39', inputJson: '{"language":"Solidity"}' },
	openOracle: { compilerVersion: 'v0.8.28+commit.7893614a', inputJson: '{"language":"Solidity"}' },
}

type RecordedCall = { bodyParameters: URLSearchParams; parameters: URLSearchParams; queryParameters: URLSearchParams; type: 'GET' | 'POST' }

function createExplorerFetchStub(respond: (action: string, call: RecordedCall) => { result: unknown; status: string }): { calls: RecordedCall[]; fetchFn: ExplorerFetch } {
	const calls: RecordedCall[] = []
	const fetchFn: ExplorerFetch = async (requestUrl, init) => {
		const queryParameters = new URL(requestUrl).searchParams
		const bodyParameters = new URLSearchParams(init?.body)
		const parameters = new URLSearchParams([...queryParameters, ...bodyParameters])
		const call: RecordedCall = { bodyParameters, parameters, queryParameters, type: init?.method === 'POST' ? 'POST' : 'GET' }
		calls.push(call)
		const action = parameters.get('action') ?? ''
		const body = respond(action, call)
		return { json: async () => body, ok: true, status: 200 }
	}
	return { calls, fetchFn }
}

const immediateSleep = async () => {}

test('dual-root verification visits each chain address once per target and preserves both roots constructor arguments', async () => {
	const artifactLookup = await loadRealArtifactLookup()
	const submitted = new Map<string, string[]>()
	const lookedUp = new Map<string, string[]>()
	const expected = new Map<number, Map<string, VerificationJob>>()
	for (const networkId of ['mainnet', 'sepolia'] as const) {
		const jobs = new Map<string, VerificationJob>()
		for (const outcome of ['yes', 'no'] as const) {
			const manifest = await loadRealManifest(networkId, outcome)
			expected.set(manifest.network.chainId, jobs)
			for (const job of buildVerificationPlan(manifest, artifactLookup).jobs) jobs.set(job.address.toLowerCase(), job)
		}
		expect([...jobs.values()].filter(job => job.id === 'zoltar')).toHaveLength(2)
	}
	const record = (calls: Map<string, string[]>, key: string, address: string) => calls.set(key, [...(calls.get(key) ?? []), address.toLowerCase()])
	const fetchFn: ExplorerFetch = async (requestUrl, init) => {
		const url = new URL(requestUrl)
		if (url.hostname.includes('sourcify')) {
			const segments = url.pathname.split('/')
			if (segments.includes('contract') || init?.method === 'POST') {
				const chainId = segments.at(-2) ?? ''
				const address = segments.at(-1) ?? ''
				record(init?.method === 'POST' ? submitted : lookedUp, `${chainId}:Sourcify`, address)
				return { json: async () => ({ verificationId: address }), ok: init?.method === 'POST', status: init?.method === 'POST' ? 202 : 404 }
			}
			return { json: async () => ({ contract: { match: 'exact_match' }, isJobCompleted: true }), ok: true, status: 200 }
		}
		const parameters = new URLSearchParams([...url.searchParams, ...new URLSearchParams(init?.body)])
		const chainId = url.hostname.includes('sepolia') ? 11_155_111 : Number(parameters.get('chainid') ?? 1)
		const target = url.hostname.includes('blockscout') ? 'Blockscout' : 'Etherscan'
		const action = parameters.get('action')
		if (action === 'getsourcecode') record(lookedUp, `${chainId}:${target}`, parameters.get('address') ?? '')
		if (action === 'verifysourcecode') {
			const address = parameters.get('contractaddress') ?? ''
			record(submitted, `${chainId}:${target}`, address)
			const job = expected.get(chainId)?.get(address.toLowerCase())
			if (job === undefined) throw new Error(`Unexpected verification submission for chain ${chainId}: ${address}`)
			expect(parameters.get('constructorArguements')).toBe(job.constructorArguments)
		}
		if (action === 'getsourcecode') return { json: async () => ({ result: [{ SourceCode: '' }], status: '1' }), ok: true, status: 200 }
		return { json: async () => ({ result: action === 'verifysourcecode' ? 'test-guid' : 'Pass - Verified', status: '1' }), ok: true, status: 200 }
	}
	const log = spyOn(console, 'log').mockImplementation(() => {})
	try {
		expect(await main([], { ETHERSCAN_API_KEY: 'test-key' }, { fetchFn, sleep: immediateSleep })).toBe(0)
	} finally {
		log.mockRestore()
	}
	expect(submitted.size).toBe(6)
	expect(lookedUp.size).toBe(6)
	for (const [chainId, jobs] of expected) {
		for (const target of ['Etherscan', 'Blockscout', 'Sourcify']) {
			const addresses = [...jobs.keys()].sort()
			expect(submitted.get(`${chainId}:${target}`)?.sort()).toEqual(addresses)
			expect(lookedUp.get(`${chainId}:${target}`)?.sort()).toEqual(addresses)
		}
	}
})

const runExplorer = async (fetchFn: ExplorerFetch, options: { jobs?: readonly VerificationJob[]; onSleep?: (delay: number) => void; target?: ExplorerTarget } = {}) => {
	const delays: number[] = []
	const outcomes = await verifyContractsWithExplorer({
		fetchFn,
		inputs: testInputs,
		jobs: options.jobs ?? [testJob],
		log: () => {},
		sleep: async delay => {
			delays.push(delay)
			options.onSleep?.(delay)
		},
		target: options.target ?? testTarget,
	})
	return { delays, outcomes }
}

const alreadyVerifiedResponse = () => ({ ok: true, status: 200, json: async () => ({ result: [{ SourceCode: 'verified source' }], status: '1' }) })

const rateLimitedResponse = (headers?: Headers) => (headers === undefined ? { ok: false, status: 429, json: async () => ({}) } : { ok: false, status: 429, headers, json: async () => ({}) })

const runSourcify = (fetchFn: ExplorerFetch) => verifyContractsWithSourcify({ fetchFn, inputs: testInputs, jobs: [testJob], log: () => {}, sleep: immediateSleep, target: sourcifySepolia })

for (const chainId of [1, 11_155_111]) {
	test(`Etherscan V2 routes verification requests for chain ${chainId} through URL query parameters`, async () => {
		const target = getExplorerTargets(chainId, { ETHERSCAN_API_KEY: 'test-key' }).find(candidate => candidate.name === 'Etherscan')
		if (target === undefined) throw new Error('Missing Etherscan target')
		const { calls, fetchFn } = createExplorerFetchStub((action, call) => {
			if (call.queryParameters.get('chainid') !== chainId.toString()) return { result: 'Missing or unsupported chainid parameter (required for v2 api)', status: '0' }
			if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
			if (action === 'verifysourcecode') return { result: 'test-guid', status: '1' }
			return { result: 'Pass - Verified', status: '1' }
		})
		expect((await runExplorer(fetchFn, { target })).outcomes).toEqual([{ detail: 'Pass - Verified', id: 'zoltar', status: 'verified' }])
		expect(calls).toHaveLength(3)
		for (const call of calls) {
			expect(call.queryParameters.get('chainid')).toBe(chainId.toString())
			expect(call.queryParameters.get('apikey')).toBe('test-key')
			expect(call.queryParameters.get('module')).toBe('contract')
			expect(call.queryParameters.get('action')).toBe(call.parameters.get('action'))
		}
		const submission = calls.find(call => call.type === 'POST')
		expect(submission?.bodyParameters.get('sourceCode')).toBe(testInputs.main.inputJson)
		expect(submission?.queryParameters.has('sourceCode')).toBe(false)
	})
}

test('Blockscout verification preserves the standard JSON form payload', async () => {
	const target = getExplorerTargets(11_155_111, {}).find(candidate => candidate.name === 'Blockscout')
	if (target === undefined) throw new Error('Missing Blockscout target')
	const { calls, fetchFn } = createExplorerFetchStub(action => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
		return { result: action === 'verifysourcecode' ? 'test-guid' : 'Pass - Verified', status: '1' }
	})
	const { outcomes } = await runExplorer(fetchFn, { target })
	expect(outcomes[0]?.status).toBe('verified')
	const submission = calls.find(call => call.type === 'POST')
	expect(submission?.queryParameters.get('action')).toBe('verifysourcecode')
	expect(submission?.bodyParameters.get('sourceCode')).toBe(testInputs.main.inputJson)
	expect(submission?.bodyParameters.get('contractaddress')).toBe(testJob.address)
	expect(submission?.bodyParameters.get('constructorArguements')).toBe(testJob.constructorArguments)
	expect(submission?.parameters.has('apikey')).toBe(false)
	expect(submission?.parameters.has('chainid')).toBe(false)
})

test('verification submits standard JSON and polls until the explorer reports a pass', async () => {
	let pollCount = 0
	const { calls, fetchFn } = createExplorerFetchStub(action => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
		if (action === 'verifysourcecode') return { result: 'test-guid', status: '1' }
		pollCount += 1
		return pollCount === 1 ? { result: 'Pending in queue', status: '0' } : { result: 'Pass - Verified', status: '1' }
	})
	const outcomes = (await runExplorer(fetchFn)).outcomes
	expect(outcomes).toEqual([{ detail: 'Pass - Verified', id: 'zoltar', status: 'verified' }])
	const submission = calls.find(call => call.parameters.get('action') === 'verifysourcecode')
	expect(submission?.type).toBe('POST')
	expect(submission?.parameters.get('chainid')).toBe('11155111')
	expect(submission?.parameters.get('apikey')).toBe('test-key')
	expect(submission?.parameters.get('codeformat')).toBe('solidity-standard-json-input')
	expect(submission?.parameters.get('contractaddress')).toBe(testJob.address)
	expect(submission?.parameters.get('contractname')).toBe('contracts/Zoltar.sol:Zoltar')
	expect(submission?.parameters.get('compilerversion')).toBe('v0.8.39+commit.ce47f2c8')
	expect(submission?.parameters.get('constructorArguements')).toBe('abcd')
	expect(submission?.parameters.get('sourceCode')).toBe(testInputs.main.inputJson)
	const statusPoll = calls.find(call => call.parameters.get('action') === 'checkverifystatus')
	expect(statusPoll?.parameters.get('guid')).toBe('test-guid')
})

test('already verified contracts are detected before submission', async () => {
	const { calls, fetchFn } = createExplorerFetchStub(() => ({ result: [{ SourceCode: '{"language":"Solidity"}' }], status: '1' }))
	const outcomes = (await runExplorer(fetchFn)).outcomes
	expect(outcomes).toEqual([{ id: 'zoltar', status: 'already-verified' }])
	expect(calls.every(call => call.parameters.get('action') === 'getsourcecode')).toBe(true)
})

test('an undeployed contract is reported without failing verification', async () => {
	const { fetchFn } = createExplorerFetchStub(action => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
		return { result: `Unable to locate ContractCode at ${testJob.address}`, status: '0' }
	})
	const outcomes = (await runExplorer(fetchFn)).outcomes
	expect(outcomes[0]?.status).toBe('not-deployed')
})

test('a submission the explorer already accepted counts as verified', async () => {
	const { fetchFn } = createExplorerFetchStub(action => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
		return { result: 'Contract source code already verified', status: '0' }
	})
	const outcomes = (await runExplorer(fetchFn)).outcomes
	expect(outcomes[0]?.status).toBe('already-verified')
})

test('an explorer verification failure is reported per contract', async () => {
	const { fetchFn } = createExplorerFetchStub(action => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
		if (action === 'verifysourcecode') return { result: 'test-guid', status: '1' }
		return { result: 'Fail - Unable to verify', status: '0' }
	})
	const outcomes = (await runExplorer(fetchFn)).outcomes
	expect(outcomes).toEqual([{ detail: 'Fail - Unable to verify', id: 'zoltar', status: 'failed' }])
})

test('explorer transport errors mark the contract as failed instead of aborting the run', async () => {
	const failingFetch: ExplorerFetch = async () => ({ json: async () => ({}), ok: false, status: 502 })
	const outcomes = (await runExplorer(failingFetch)).outcomes
	expect(outcomes[0]?.status).toBe('failed')
	expect(outcomes[0]?.detail).toContain('HTTP 502')
})

for (const limitedAction of ['getsourcecode', 'verifysourcecode', 'checkverifystatus']) {
	test(`explorer retries HTTP 429 during ${limitedAction} without losing the submission`, async () => {
		const attempts = new Map<string, number>()
		const { calls, fetchFn: successfulFetch } = createExplorerFetchStub(action => {
			if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
			if (action === 'verifysourcecode') return { result: 'preserved-guid', status: '1' }
			return { result: 'Pass - Verified', status: '1' }
		})
		const fetchFn: ExplorerFetch = async (requestUrl, init) => {
			const action = new URLSearchParams([...new URL(requestUrl).searchParams, ...new URLSearchParams(init?.body)]).get('action') ?? ''
			const attempt = (attempts.get(action) ?? 0) + 1
			attempts.set(action, attempt)
			if (action === limitedAction && attempt === 1)
				return {
					ok: false,
					status: 429,
					json: async () => {
						throw new Error('429 body need not be JSON')
					},
				}
			return successfulFetch(requestUrl, init)
		}
		const { delays, outcomes } = await runExplorer(fetchFn)
		expect(outcomes[0]?.status).toBe('verified')
		expect(attempts.get(limitedAction)).toBe(2)
		expect(delays.includes(1_652)).toBe(true)
		expect(calls.filter(call => call.type === 'POST')).toHaveLength(1)
		expect(calls.at(-1)?.parameters.get('guid')).toBe('preserved-guid')
	})
}

test('explorer paces every request including already-verified lookups and status checks', async () => {
	let elapsed = 0
	const requestTimes: number[] = []
	const { fetchFn: successfulFetch } = createExplorerFetchStub((action, call) => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: call.parameters.get('address') === testJob.address ? 'verified source' : '' }], status: '1' }
		return { result: action === 'verifysourcecode' ? 'test-guid' : 'Pass - Verified', status: '1' }
	})
	const fetchFn: ExplorerFetch = async (requestUrl, init) => {
		requestTimes.push(elapsed)
		return successfulFetch(requestUrl, init)
	}
	const { outcomes } = await runExplorer(fetchFn, {
		jobs: [testJob, { ...testJob, id: 'second', address: '0x0000000000000000000000000000000000000001' }],
		onSleep: delay => {
			elapsed += delay
		},
	})
	expect(outcomes.map(outcome => outcome.status)).toEqual(['already-verified', 'verified'])
	expect(requestTimes).toHaveLength(4)
	for (let index = 1; index < requestTimes.length; index += 1) expect((requestTimes[index] ?? 0) - (requestTimes[index - 1] ?? 0)).toBeGreaterThanOrEqual(1_000)
})

test('explorer retries each request ten times over five minutes and later contracts still run', async () => {
	let attempts = 0
	const fetchFn: ExplorerFetch = async () => {
		attempts += 1
		return rateLimitedResponse()
	}
	const { delays, outcomes } = await runExplorer(fetchFn, { jobs: [testJob, { ...testJob, id: 'second' }] })
	expect(attempts).toBe(22)
	expect(outcomes.map(outcome => outcome.status)).toEqual(['failed', 'failed'])
	expect(outcomes.every(outcome => outcome.detail?.includes('HTTP 429') === true)).toBe(true)
	expect(delays).toHaveLength(21)
	for (const waits of [delays.slice(0, 10), delays.slice(11)]) {
		expect(waits.reduce((sum, delay) => sum + delay, 0)).toBe(300_000)
		for (let index = 1; index < waits.length; index += 1) expect((waits[index] ?? 0) / (waits[index - 1] ?? 1)).toBeCloseTo(1.6, 2)
	}
})

test('explorer can recover on the tenth retry', async () => {
	let attempts = 0
	const { delays, outcomes } = await runExplorer(async () => {
		attempts += 1
		return attempts <= 10 ? rateLimitedResponse() : alreadyVerifiedResponse()
	})
	expect(outcomes[0]?.status).toBe('already-verified')
	expect(attempts).toBe(11)
	expect(delays.reduce((sum, delay) => sum + delay, 0)).toBe(300_000)
})

for (const cooldownSeconds of [100, 120, 300]) {
	test(`explorer waits beyond the fallback budget with ${cooldownSeconds}s server cooldowns`, async () => {
		let attempts = 0
		const { delays, outcomes } = await runExplorer(async () => {
			attempts += 1
			return rateLimitedResponse(new Headers({ 'Retry-After': cooldownSeconds.toString() }))
		})
		const expectedRetries = 10
		expect(attempts).toBe(expectedRetries + 1)
		expect(delays).toEqual(Array.from({ length: expectedRetries }, () => cooldownSeconds * 1_000))
		expect(outcomes[0]?.status).toBe('failed')
		expect(outcomes[0]?.detail).toContain('300s retry wait budget')
	})
}

for (const [label, header, minimumDelay, maximumDelay] of [
	['short seconds', '1', 1_000, 1_000],
	['zero seconds', '0', 0, 0],
	['seconds', '10', 10_000, 10_000],
	['five-minute boundary', '300', 300_000, 300_000],
	['HTTP date', 'future-date', 28_000, 30_000],
	['invalid header', 'invalid', 1_652, 1_652],
	['past date', 'Wed, 01 Jan 2020 00:00:00 GMT', 1_652, 1_652],
] as const) {
	test(`explorer handles Retry-After ${label}`, async () => {
		let attempts = 0
		let cancelled = false
		const fetchFn: ExplorerFetch = async () => {
			attempts += 1
			if (attempts === 1)
				return {
					...rateLimitedResponse(new Headers({ 'Retry-After': header === 'future-date' ? new Date(Date.now() + 30_000).toUTCString() : header })),
					body: {
						cancel: async () => {
							cancelled = true
						},
					},
				}
			return alreadyVerifiedResponse()
		}
		const { delays, outcomes } = await runExplorer(fetchFn)
		expect(outcomes[0]?.status).toBe('already-verified')
		expect(attempts).toBe(2)
		expect(cancelled).toBe(true)
		expect(delays).toHaveLength(1)
		expect(delays[0]).toBeGreaterThanOrEqual(minimumDelay)
		expect(delays[0]).toBeLessThanOrEqual(maximumDelay)
	})
}

test('explorer uses each Retry-After value instead of the growing fallback backoff', async () => {
	const headers = ['10', '1', undefined, '2']
	let attempts = 0
	const { delays, outcomes } = await runExplorer(async () => {
		const header = headers[attempts]
		attempts += 1
		return attempts <= headers.length ? rateLimitedResponse(new Headers(header === undefined ? {} : { 'Retry-After': header })) : alreadyVerifiedResponse()
	})
	expect(outcomes[0]?.status).toBe('already-verified')
	expect(attempts).toBe(5)
	expect(delays).toEqual([10_000, 1_000, 4_229, 2_000])
})

const expectSingleCooldownThenVerified = async (headers: Headers, explorer: string, expectedDelays: readonly number[]) => {
	let attempts = 0
	const { delays, outcomes } = await runExplorer(
		async () => {
			attempts += 1
			return attempts === 1 ? rateLimitedResponse(headers) : alreadyVerifiedResponse()
		},
		{ target: { ...testTarget, name: explorer } },
	)
	expect(outcomes[0]?.status).toBe('already-verified')
	expect(attempts).toBe(2)
	expect(delays).toEqual([...expectedDelays])
}

for (const [label, reset, retryAfter, explorer, expectedDelay] of [
	['milliseconds', '10000', undefined, 'Blockscout', 10_000],
	['short delay', '500', undefined, 'Blockscout', 500],
	['zero', '0', undefined, 'Blockscout', 0],
	['boundary', '300000', undefined, 'Blockscout', 300_000],
	['invalid', 'invalid', undefined, 'Blockscout', 1_652],
	['disabled', '-1', undefined, 'Blockscout', 1_652],
	['empty', '', undefined, 'Blockscout', 1_652],
	['fractional', '1.5', undefined, 'Blockscout', 1_652],
	['Retry-After precedence', '10000', '2', 'Blockscout', 2_000],
	['invalid Retry-After fallback', '10000', 'invalid', 'Blockscout', 10_000],
	['other explorer', '10000', undefined, 'Etherscan', 1_652],
] as const) {
	test(`Blockscout reset header handles ${label}`, async () => {
		const headers = new Headers({ 'x-ratelimit-reset': reset })
		if (retryAfter !== undefined) headers.set('Retry-After', retryAfter)
		await expectSingleCooldownThenVerified(headers, explorer, [expectedDelay])
	})
}

for (const [header, value, expectedDelays] of [
	['x-ratelimit-reset', '1341588', [1_341_588]],
	['Retry-After', '1342', [1_342_000]],
	['x-ratelimit-reset', '2147483648', [2_147_483_647, 1]],
] as const) {
	test(`explorer waits the full ${header} cooldown of ${value} beyond the fallback budget`, async () => {
		await expectSingleCooldownThenVerified(new Headers({ [header]: value }), 'Blockscout', expectedDelays)
	})
}

test('explorer preserves the final retry cooldown before contacting the provider for the next contract', async () => {
	let attempts = 0
	let elapsed = 0
	const requestTimes: number[] = []
	const fetchFn: ExplorerFetch = async () => {
		attempts += 1
		requestTimes.push(elapsed)
		if (attempts <= 11) return rateLimitedResponse(new Headers({ 'Retry-After': attempts === 11 ? '250' : '1' }))
		return alreadyVerifiedResponse()
	}
	const { outcomes } = await runExplorer(fetchFn, {
		jobs: [testJob, { ...testJob, id: 'second' }],
		onSleep: delay => {
			elapsed += delay
		},
	})
	expect(outcomes.map(outcome => outcome.status)).toEqual(['failed', 'already-verified'])
	expect(attempts).toBe(12)
	expect((requestTimes[11] ?? 0) - (requestTimes[10] ?? 0)).toBeGreaterThanOrEqual(250_000)
})

test('sourcify targets exist for mainnet and sepolia only', () => {
	expect(getSourcifyTarget(1)?.apiUrl).toBe('https://sourcify.dev/server')
	expect(getSourcifyTarget(11_155_111)?.chainId).toBe(11_155_111)
	expect(getSourcifyTarget(17_000)).toBeUndefined()
})

type SourcifyRoute = (url: string, body: string | undefined) => { payload: unknown; status: number }

function createSourcifyFetchStub(route: SourcifyRoute): { calls: { body: string | undefined; url: string }[]; fetchFn: ExplorerFetch } {
	const calls: { body: string | undefined; url: string }[] = []
	const fetchFn: ExplorerFetch = async (requestUrl, init) => {
		calls.push({ body: init?.body, url: requestUrl })
		const { payload, status } = route(requestUrl, init?.body)
		return { json: async () => payload, ok: status >= 200 && status < 300, status }
	}
	return { calls, fetchFn }
}

const sourcifySepolia = { apiUrl: 'https://sourcify.example.invalid/server', chainId: 11_155_111, name: 'Sourcify' }

test('sourcify verification submits the standard JSON object and polls the job until it matches', async () => {
	let pollCount = 0
	const { calls, fetchFn } = createSourcifyFetchStub(url => {
		if (url.includes('/v2/contract/')) return { payload: { customCode: 'not_verified', errorId: '1', message: 'Contract is not verified' }, status: 404 }
		if (url.endsWith(`/v2/verify/11155111/${testJob.address}`)) return { payload: { verificationId: 'sourcify-job-1' }, status: 202 }
		pollCount += 1
		return pollCount === 1 ? { payload: { isJobCompleted: false, verificationId: 'sourcify-job-1' }, status: 200 } : { payload: { contract: { match: 'exact_match' }, isJobCompleted: true }, status: 200 }
	})
	const outcomes = await runSourcify(fetchFn)
	expect(outcomes).toEqual([{ detail: 'exact_match', id: 'zoltar', status: 'verified' }])
	const submission = calls.find(call => call.body !== undefined)
	expect(submission?.url).toBe(`https://sourcify.example.invalid/server/v2/verify/11155111/${testJob.address}`)
	expect(JSON.parse(submission?.body ?? '{}')).toEqual({ compilerVersion: '0.8.39+commit.ce47f2c8', contractIdentifier: 'contracts/Zoltar.sol:Zoltar', stdJsonInput: { language: 'Solidity' } })
})

test('sourcify verification skips contracts it already lists as matched', async () => {
	const { calls, fetchFn } = createSourcifyFetchStub(() => ({ payload: { address: testJob.address, match: 'match' }, status: 200 }))
	const outcomes = await runSourcify(fetchFn)
	expect(outcomes).toEqual([{ id: 'zoltar', status: 'already-verified' }])
	expect(calls).toHaveLength(1)
})

test('sourcify verification treats a conflict response as already verified', async () => {
	const { fetchFn } = createSourcifyFetchStub(url => {
		if (url.includes('/v2/contract/')) return { payload: { customCode: 'not_verified', errorId: '1', message: 'Contract is not verified' }, status: 404 }
		return { payload: { customCode: 'already_verified', errorId: '2', message: 'Contract is already verified' }, status: 409 }
	})
	const outcomes = await runSourcify(fetchFn)
	expect(outcomes[0]?.status).toBe('already-verified')
})

test('sourcify verification classifies undeployed contracts and bytecode mismatches', async () => {
	const notDeployed = createSourcifyFetchStub(url => {
		if (url.includes('/v2/contract/')) return { payload: {}, status: 404 }
		return { payload: { customCode: 'contract_not_deployed', errorId: '3', message: `Contract ${testJob.address} is not deployed` }, status: 400 }
	})
	const notDeployedOutcomes = await runSourcify(notDeployed.fetchFn)
	expect(notDeployedOutcomes[0]?.status).toBe('not-deployed')
	const noMatch = createSourcifyFetchStub(url => {
		if (url.includes('/v2/contract/')) return { payload: {}, status: 404 }
		if (url.includes('/v2/verify/11155111/')) return { payload: { verificationId: 'sourcify-job-2' }, status: 202 }
		return { payload: { error: { customCode: 'no_match', errorId: '4', message: "The onchain and recompiled bytecodes don't match." }, isJobCompleted: true }, status: 200 }
	})
	const noMatchOutcomes = await runSourcify(noMatch.fetchFn)
	expect(noMatchOutcomes[0]?.status).toBe('failed')
	expect(noMatchOutcomes[0]?.detail).toContain('no_match')
})


test('settlement verification selects the isolated profile and excludes unrelated sources', async () => {
	const inputs = await buildStandardJsonInputs()
	const input: unknown = JSON.parse(inputs.settlementBook.inputJson)
	if (typeof input !== 'object' || input === null || !('sources' in input) || typeof input.sources !== 'object' || input.sources === null) throw new Error('Missing verification sources')
	expect('contracts/Zoltar.sol' in input.sources).toBe(false)
	expect('contracts/statoblast/securityPool/settlement/SecurityPoolSettlementState.sol' in input.sources).toBe(true)
	const manifest = await loadRealManifest('sepolia')
	const plan = buildVerificationPlan(manifest, await loadRealArtifactLookup())
	const book = plan.jobs.find(job => job.id === 'securityPoolSettlementBookImplementation')
	if (book === undefined) throw new Error('Missing settlement verification job')
	expect(book.compilerProfile).toBe('settlementBook')
	const { calls, fetchFn } = createExplorerFetchStub(action => {
		if (action === 'getsourcecode') return { result: [{ SourceCode: '' }], status: '1' }
		return { result: action === 'verifysourcecode' ? 'test-guid' : 'Pass - Verified', status: '1' }
	})
	const outcomes = await verifyContractsWithExplorer({ fetchFn, inputs, jobs: [book], log: () => {}, sleep: immediateSleep, target: testTarget })
	expect(outcomes[0]?.status).toBe('verified')
	const submission = calls.find(call => call.type === 'POST')
	expect(submission?.bodyParameters.get('sourceCode')).toBe(inputs.settlementBook.inputJson)
	expect(submission?.bodyParameters.get('compilerversion')).toBe(inputs.settlementBook.compilerVersion)
})
