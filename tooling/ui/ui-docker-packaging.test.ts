import { describe, expect, test } from 'bun:test'
import { cp, mkdir, mkdtemp, readFile, rm, symlink } from 'node:fs/promises'
import { tmpdir } from 'node:os'
import { pathToFileURL } from 'node:url'
import { repositoryRoot } from '../repo/root.mts'
import { basename, dirname, join, posix, relative, resolve } from 'node:path'
import { dockerInstructions, parseDockerfile, requireDockerStage, shellCommandSegments } from '../testing/packaging-parsers.ts'
import ts from 'typescript'
import { kuboImageFromDockerfile, localPublishSteps } from '../repo/publish-ui-local.mts'
import { appSharedPackages, sharedPackageClosure } from '../repo/sharedPackages.ts'
import { isUiAppId, UI_APP_IDS } from './appIds.mts'

const dockerfile = join(repositoryRoot, 'ui', 'Dockerfile')
const dockerignore = join(repositoryRoot, '.dockerignore')
const workflowDefinitionPath = (name: string) => join(repositoryRoot, '.github', 'workflows', name)
const ipfsDeployWorkflow = workflowDefinitionPath('ipfs-deploy.yml')
const versionDeployWorkflow = workflowDefinitionPath('version-deploy.yml')
const publisherEntrypoint = join(repositoryRoot, 'tooling', 'ui', 'docker-publisher-entrypoint.sh')
const rootPackage = join(repositoryRoot, 'package.json')
const staticServer = join(repositoryRoot, 'tooling', 'ui', 'dockerServe.mts')

describe('UI Docker packaging', () => {
	test('copies feature stylesheets before each dependent production build', async () => {
		const copiesByStage = new Map<string, string[]>()
		for (const stage of parseDockerfile(await readFile(dockerfile, 'utf8'))) {
			const copies = [...(copiesByStage.get(stage.base) ?? [])]
			if (stage.name !== undefined) copiesByStage.set(stage.name, copies)
			for (const instruction of stage.instructions) {
				if (instruction.keyword === 'COPY') copies.push(instruction.value)
				if (instruction.keyword !== 'RUN') continue
				const app = /production\.mts (\S+)/u.exec(instruction.value)?.[1]
				if (app === undefined) continue
				expect(isUiAppId(app)).toBe(true)
				// The Statoblast-based apps consume the shared oracle stylesheet.
				const packages = ['zoltarShared']
				if (app === 'statoblast' || app === 'trading' || app === 'openoracle') packages.push('statoblastShared')
				if (app === 'trading') packages.push('trading')
				for (const sharedPackage of packages) {
					expect(copies).toContain(`./ui/${sharedPackage}/css/ /source/ui/${sharedPackage}/css/`)
					expect(await Bun.file(join(repositoryRoot, 'ui', sharedPackage, 'css', sharedPackage === 'trading' ? 'app.css' : 'index.css')).exists()).toBe(true)
				}
			}
		}
	})

	test('copies inherited shared TypeScript configuration before every shared build', async () => {
		const stageFiles = new Map<string, Map<string, string>>()
		for (const stage of parseDockerfile(await readFile(dockerfile, 'utf8'))) {
			const files = new Map(stageFiles.get(stage.base))
			if (stage.name !== undefined) stageFiles.set(stage.name, files)
			for (const instruction of stage.instructions) {
				if (instruction.keyword === 'COPY' && !instruction.value.includes('--from=')) {
					const parts = instruction.value.split(/\s+/u).filter(part => !part.startsWith('--'))
					const destination = parts.at(-1)
					if (destination === undefined) throw new Error('COPY destination missing')
					for (const source of parts.slice(0, -1)) {
						if (!basename(source).startsWith('tsconfig') || !source.endsWith('.json')) continue
						const target = destination.endsWith('/') ? posix.join(destination, basename(source)) : destination
						files.set(target, await readFile(join(repositoryRoot, source), 'utf8'))
					}
				}
				if (instruction.keyword !== 'RUN') continue
				const app = /build-shared\.mts (\S+)/u.exec(instruction.value)?.[1]
				if (app === undefined) continue
				if (!isUiAppId(app)) throw new Error(`Unknown application in shared-build command: ${app}`)
				for (const entry of sharedPackageClosure(appSharedPackages[app])) {
					const errors: ts.Diagnostic[] = []
					const parsed = ts.getParsedCommandLineOfConfigFile(
						`/source/${entry.path}/tsconfig.json`,
						{},
						{
							fileExists: path => files.has(path),
							readFile: path => files.get(path),
							readDirectory: () => [],
							getCurrentDirectory: () => '/source',
							useCaseSensitiveFileNames: true,
							onUnRecoverableConfigFileDiagnostic: error => errors.push(error),
						},
					)
					// Source files are intentionally absent; only configuration inheritance is under test.
					expect([...errors, ...(parsed?.errors ?? [])].filter(error => error.code !== 18003).map(error => ts.flattenDiagnosticMessageText(error.messageText, '\n'))).toEqual([])
					expect(parsed?.options.target).toBe(ts.ScriptTarget.ESNext)
					expect(parsed?.options.moduleResolution).toBe(ts.ModuleResolutionKind.Bundler)
					expect(parsed?.options.strict).toBe(true)
				}
			}
		}
	})

	test('only copies tracked build inputs and invokes existing UI build scripts', async () => {
		const source = await readFile(dockerfile, 'utf8')
		const stages = parseDockerfile(source)
		const copies = stages.flatMap(stage => dockerInstructions(stage, 'COPY'))
		const runSegments = stages.flatMap(stage => dockerInstructions(stage, 'RUN')).flatMap(shellCommandSegments)
		for (const match of source.matchAll(/^COPY\s+(?!.*--from=)(?:--[^ ]+\s+)*(\.\/\S+)\s+\S+$/gm)) {
			const copiedPath = match[1]
			if (copiedPath === undefined || copiedPath.includes('*')) continue
			const repositoryPath = join(dirname(dockerfile), '..', copiedPath)
			expect(Bun.file(repositoryPath).size > 0 || (await Bun.file(repositoryPath).exists())).toBe(true)
		}
		expect(copies.some(copy => copy.includes('ui/coreShared/tsconfig.vendor.json'))).toBe(false)
		expect(runSegments).not.toContain('bun run vendor')
		expect(runSegments).toEqual(expect.arrayContaining(['bun ./tooling/ui/vendor.mts zoltar', 'bun ./tooling/ui/vendor.mts statoblast']))
		expect(runSegments.filter(command => command.includes('bun install') || command.includes('install-frozen.mts'))).toEqual(['bun install --frozen-lockfile'])
		expect(runSegments.some(command => /cd \/source\/ui\/\w+ && bun install/u.test(command))).toBe(false)
		expect(relative(join(dirname(dockerfile), '..'), join(dirname(staticServer)))).toBe('tooling/ui')
	})

	test('copies complete TypeScript configuration inheritance chains before build commands', async () => {
		const stages = parseDockerfile(await readFile(dockerfile, 'utf8'))
		const filesByStage = new Map<string, Map<string, string>>()
		for (const stage of stages) {
			const copiedFiles = new Map(filesByStage.get(stage.base))
			const validateConfig = async (containerPath: string, ancestors = new Set<string>()): Promise<void> => {
				if (ancestors.has(containerPath)) throw new Error(`Cyclic TypeScript configuration: ${containerPath}`)
				const sourcePath = copiedFiles.get(containerPath)
				if (sourcePath === undefined) throw new Error(`${stage.name}: TypeScript configuration was not copied before RUN: ${containerPath}`)
				const config: unknown = JSON.parse(await readFile(sourcePath, 'utf8'))
				if (typeof config !== 'object' || config === null || !('extends' in config)) return
				const bases: readonly unknown[] = Array.isArray(config.extends) ? config.extends : [config.extends]
				for (const base of bases) {
					if (typeof base !== 'string' || !base.startsWith('.')) throw new Error(`Unsupported TypeScript config base in ${containerPath}`)
					await validateConfig(resolve(dirname(containerPath), base), new Set([...ancestors, containerPath]))
				}
			}
			for (const instruction of stage.instructions) {
				if (instruction.keyword === 'COPY' && !instruction.value.includes('--from=')) {
					const parts = instruction.value.split(' ').filter(part => !part.startsWith('--'))
					const destination = parts.pop()
					if (destination === undefined) throw new Error('COPY destination is missing')
					for (const source of parts.filter(part => part.endsWith('.json'))) {
						const target = destination.endsWith('/') || parts.length > 1 ? join(destination, basename(source)) : destination
						copiedFiles.set(resolve('/source', target), resolve(repositoryRoot, source))
					}
				}
				if (instruction.keyword === 'RUN') {
					for (const copiedPath of copiedFiles.keys()) {
						if (basename(copiedPath).startsWith('tsconfig')) await validateConfig(copiedPath)
					}
				}
			}
			if (stage.name !== undefined) filesByStage.set(stage.name, copiedFiles)
		}
	})

	test('builds local runtime images from only the selected application dependency stage', async () => {
		const stages = parseDockerfile(await readFile(dockerfile, 'utf8'))
		const common = requireDockerStage(stages, 'common-builder')
		expect(dockerInstructions(common, 'RUN').flatMap(shellCommandSegments)).toEqual(expect.arrayContaining(['mkdir -p /source/ui/coreShared/ts', 'bun ./tooling/contracts/build-app-contracts.mts zoltar']))
		const upstreamCopies = dockerInstructions(common, 'COPY')
		for (const forbidden of ['./shared/', './shared/statoblast/ts/', './shared/openOracle/ts/', './shared/trading/ts/', './ui/statoblastShared/ts/']) expect(upstreamCopies.some(copy => copy.startsWith(`${forbidden} `))).toBe(false)
		const contractsCopy = common.instructions.findIndex(instruction => instruction.keyword === 'COPY' && instruction.value === './solidity/contracts/ /source/solidity/contracts/')
		const contractsBuild = common.instructions.findIndex(instruction => instruction.keyword === 'RUN' && shellCommandSegments(instruction.value).includes('bun ./tooling/contracts/build-app-contracts.mts zoltar'))
		expect(contractsCopy).toBeGreaterThanOrEqual(0)
		expect(contractsCopy).toBeLessThan(contractsBuild)
		expect(requireDockerStage(stages, 'zoltar-builder').base).toBe('common-builder')
		expect(requireDockerStage(stages, 'statoblast-dependencies').base).toBe('common-builder')
		for (const app of ['statoblast', 'trading', 'openoracle']) expect(requireDockerStage(stages, `${app}-builder`).base).toBe('statoblast-dependencies')

		for (const appId of UI_APP_IDS) {
			const builder = requireDockerStage(stages, `${appId}-builder`)
			const runtime = requireDockerStage(stages, `local-runtime-${appId}`)
			expect(dockerInstructions(runtime, 'COPY').some(copy => copy.includes(`--from=${appId}-builder`) && copy.endsWith(`/source/ui/${appId}/dist/ /app/ui/${appId}/`))).toBe(true)
			expect(dockerInstructions(runtime, 'COPY').some(copy => copy.endsWith('./tooling/ui/appIds.mts /app/tooling/ui/appIds.mts'))).toBe(true)
			if (appId === 'trading') {
				const instructions = builder.instructions
				expect(instructions.findIndex(instruction => instruction.keyword === 'COPY' && instruction.value === './ui/trading/ts/ /source/ui/trading/ts/')).toBeLessThan(
					instructions.findIndex(instruction => instruction.keyword === 'RUN' && shellCommandSegments(instruction.value).includes('bun ./tooling/ui/vendor.mts trading')),
				)
			}
		}
	})

	test('serves Zoltar and Statoblast on their dedicated container ports', async () => {
		const stages = parseDockerfile(await readFile(dockerfile, 'utf8'))
		for (const [appId, port] of [
			['zoltar', 8012],
			['statoblast', 8011],
		] as const) {
			const stage = requireDockerStage(stages, `local-runtime-${appId}`)
			expect(dockerInstructions(stage, 'EXPOSE')).toContain(port.toString())
			expect(dockerInstructions(stage, 'ENV')).toContain(`PORT=${port}`)
			expect(dockerInstructions(stage, 'HEALTHCHECK').some(value => value.includes(`process.env.PORT || '${port.toString()}'`))).toBe(true)
		}
	})

	test('every runtime health check probes the PORT the server listens on', async () => {
		const stages = parseDockerfile(await readFile(dockerfile, 'utf8'))
		const server = Bun.serve({ hostname: '127.0.0.1', port: 0, fetch: () => new Response('ok') })
		try {
			const port = server.port
			if (port === undefined) throw new Error('Health check stand-in server has no port')
			for (const appId of UI_APP_IDS) {
				const healthcheck = dockerInstructions(requireDockerStage(stages, `local-runtime-${appId}`), 'HEALTHCHECK')[0]
				const commandStart = healthcheck?.indexOf('CMD ') ?? -1
				if (healthcheck === undefined || commandStart < 0) throw new Error(`local-runtime-${appId} has no HEALTHCHECK CMD`)
				const command: unknown = JSON.parse(healthcheck.slice(commandStart + 'CMD '.length))
				if (!Array.isArray(command) || command[0] !== 'bun' || command[1] !== '-e' || typeof command[2] !== 'string') throw new Error(`local-runtime-${appId} HEALTHCHECK must run bun -e <probe>`)
				const probe = Bun.spawn([process.execPath, '-e', command[2]], { env: { ...process.env, PORT: port.toString() }, stderr: 'ignore', stdout: 'ignore' })
				expect(await probe.exited).toBe(0)
			}
		} finally {
			await server.stop(true)
		}
	})

	test('loads the compiler using only the image compiler source copies', async () => {
		const workspace = await mkdtemp(join(tmpdir(), 'ui-image-compiler-'))
		try {
			const common = requireDockerStage(parseDockerfile(await readFile(dockerfile, 'utf8')), 'common-builder')
			for (const copy of dockerInstructions(common, 'COPY').filter(value => value.startsWith('./solidity/ts/'))) {
				const paths = copy.split(/\s+/u)
				const destination = paths.pop()
				if (destination === undefined) throw new Error('Missing compiler COPY destination')
				const target = join(workspace, destination.replace('/source/', ''))
				await mkdir(target, { recursive: true })
				for (const source of paths) await cp(join(repositoryRoot, source), join(target, basename(source)), { recursive: true })
			}
			for (const directory of ['node_modules', 'solidity/node_modules']) await symlink(join(repositoryRoot, directory), join(workspace, directory), 'dir')
			const compiler = pathToFileURL(join(workspace, 'solidity/ts/compile.ts')).href
			const child = Bun.spawn([process.execPath, '-e', `await import(${JSON.stringify(compiler)})`], { cwd: workspace, stdout: 'pipe', stderr: 'pipe' })
			const [status, output, errors] = await Promise.all([child.exited, new Response(child.stdout).text(), new Response(child.stderr).text()])
			expect(status, `${output}\n${errors}`).toBe(0)
		} finally {
			await rm(workspace, { recursive: true, force: true })
		}
	})

	test('copies every deployment manifest required by the production build', async () => {
		const common = requireDockerStage(parseDockerfile(await readFile(dockerfile, 'utf8')), 'common-builder')
		expect(dockerInstructions(common, 'COPY')).toEqual(
			expect.arrayContaining([
				'./docs/mainnet-deployment-addresses.json /source/docs/mainnet-deployment-addresses.json',
				'./docs/sepolia-deployment-addresses.json /source/docs/sepolia-deployment-addresses.json',
				'./docs/mainnet-no-deployment-addresses.json /source/docs/mainnet-no-deployment-addresses.json',
				'./docs/sepolia-no-deployment-addresses.json /source/docs/sepolia-no-deployment-addresses.json',
			]),
		)
	})

	test('excludes every split-package generated tree from the Docker source context', async () => {
		const source = await readFile(dockerignore, 'utf8')
		for (const generatedPath of ['ui/*/dist', 'ui/*/js', 'ui/*/vendor', 'ui/*/ts/abis.ts', 'ui/*/ts/contractArtifact.ts']) {
			expect(source.split('\n')).toContain(generatedPath)
		}
		expect(source).not.toMatch(/^ui\/(?:dist|js|vendor)$/m)
		expect(source).not.toMatch(/^ui\/ts\//m)
	})

	test('uses a tracked Unix publisher entrypoint instead of a line-ending-sensitive heredoc', async () => {
		const source = await readFile(dockerfile, 'utf8')
		const publisher = requireDockerStage(parseDockerfile(source), 'publisher')
		expect(dockerInstructions(publisher, 'COPY')).toContain('--chmod=755 ./tooling/ui/docker-publisher-entrypoint.sh /entrypoint.sh')
		expect(dockerInstructions(publisher, 'COPY').some(copy => copy.includes("<<'EOF'"))).toBe(false)
		for (const entrypoint of [publisherEntrypoint]) {
			const entrypointSource = await readFile(entrypoint, 'utf8')
			expect(entrypointSource).toStartWith('#!/bin/sh\n')
			expect(entrypointSource).not.toContain('\r')
			const syntaxCheck = Bun.spawn(['sh', '-n', entrypoint], { stderr: 'pipe' })
			expect(await syntaxCheck.exited).toBe(0)
		}
	})

	test('keeps local serving and host IPFS publishing as separate commands', async () => {
		const packageSource = await readFile(rootPackage, 'utf8')
		const publishRunCommand = 'docker run --rm --add-host=host.docker.internal:host-gateway zoltar-ui-publisher'
		expect(packageSource).toContain(`"ui:publish:ipfs": "docker build --target publisher -f ui/Dockerfile . -t zoltar-ui-publisher && ${publishRunCommand}"`)
		expect(packageSource).not.toContain('"ui:docker"')
		const dockerSource = await readFile(dockerfile, 'utf8')
		expect(dockerSource).toContain('AS local-runtime-zoltar')
		expect(dockerSource).toContain('FROM debian:12.6-slim@sha256:39868a6f452462b70cf720a8daff250c63e7342970e749059c105bf7c1e8eeaf AS publisher')
		expect(dockerSource.indexOf('AS local-runtime-zoltar')).toBeLessThan(dockerSource.indexOf('AS publisher'))
		expect(dockerSource).toContain('CMD [ "bun", "/app/tooling/ui/dockerServe.mts" ]')
		expect(await readFile(publisherEntrypoint, 'utf8')).toContain('exec /bin/sh /publish.sh')
		const server = await readFile(staticServer, 'utf8')
		expect(server).toContain('http://localhost:${port}/')
		expect(server).not.toContain('ipfs')
	})

	test('keeps the default release image on the final IPFS publisher target', async () => {
		const workflows = await Promise.all([ipfsDeployWorkflow, versionDeployWorkflow].map(path => readFile(path, 'utf8')))
		expect(workflows.every(workflow => workflow.includes('file: ui/Dockerfile'))).toBe(true)
		expect(workflows.every(workflow => workflow.includes('target: publisher'))).toBe(true)
		expect(workflows.some(workflow => workflow.includes('cat /ipfs_hash_${APP}.txt'))).toBe(true)
		const dockerSource = await readFile(dockerfile, 'utf8')
		expect(dockerSource.lastIndexOf('AS publisher')).toBeGreaterThan(dockerSource.lastIndexOf('AS local-runtime'))
		expect(dockerSource.lastIndexOf('ENTRYPOINT [ "/entrypoint.sh" ]')).toBeGreaterThan(dockerSource.lastIndexOf('CMD [ "bun", "/app/tooling/ui/dockerServe.mts" ]'))
		const stages = dockerSource.split('\n').filter(line => line.startsWith('FROM '))
		expect(stages.at(-1)).toContain(' AS publisher')
	})

	test('release hashes each app with the same CID options as local publication', async () => {
		const stages = parseDockerfile(await readFile(dockerfile, 'utf8'))
		const publisher = requireDockerStage(stages, 'publisher')
		const hashCommand = dockerInstructions(publisher, 'RUN').find(command => command.includes('--only-hash'))
		expect(hashCommand).toContain('for app in zoltar statoblast trading openoracle; do')
		expect(hashCommand).toContain('ipfs add --cid-version 1 --pin=true --quieter --only-hash --recursive "/export/$app"')
		expect(hashCommand).toContain('> "/ipfs_hash_${app}.txt"')
		expect(dockerInstructions(publisher, 'COPY')).toContain('--chmod=755 ./tooling/ui/docker-local-publisher-entrypoint.sh /publish.sh')
	})

	test('local and release publishers use the same complete export tree', async () => {
		const stages = parseDockerfile(await readFile(dockerfile, 'utf8'))
		const exports = dockerInstructions(requireDockerStage(stages, 'ipfs-export'), 'COPY')
		for (const app of UI_APP_IDS) {
			expect(exports).toContain(`--from=builder /source/ui/${app}/dist/index.html /export/${app}/index.html`)
		}
		for (const name of ['publisher', 'local-publisher']) {
			expect(dockerInstructions(requireDockerStage(stages, name), 'COPY')).toContain('--from=ipfs-export /export/ /export/')
		}
		const local = requireDockerStage(stages, 'local-publisher')
		expect(local.base).toBe('ipfs-kubo')
		expect(dockerInstructions(local, 'HEALTHCHECK')).toEqual(['NONE'])
		expect(dockerInstructions(local, 'ENTRYPOINT')).toEqual(['[ "/bin/sh", "/publish.sh" ]'])
		expect(dockerInstructions(local, 'COPY')).toContain('--chmod=755 ./tooling/ui/docker-local-publisher-entrypoint.sh /publish.sh')
	})

	test('local publishing checks the existing host node before building and only runs clients', async () => {
		const source = await readFile(dockerfile, 'utf8')
		const stages = parseDockerfile(source)
		const kubo = requireDockerStage(stages, 'ipfs-kubo')
		requireDockerStage(stages, 'local-publisher')
		const steps = localPublishSteps(kuboImageFromDockerfile(source), '/dns4/host.docker.internal/tcp/5001')
		expect(steps.map(step => step.command.slice(0, 2).join(' '))).toEqual(['docker info', 'docker run', 'docker build', 'docker run'])
		const [dockerCheck, nodeCheck, build, publish] = steps
		if (dockerCheck === undefined || nodeCheck === undefined || build === undefined || publish === undefined) throw new Error('local publishing must run four Docker steps')
		expect(dockerCheck.quiet).toBe(true)
		expect(nodeCheck.quiet).toBe(true)
		expect(nodeCheck.command).toContain(kubo.base)
		expect(nodeCheck.command.slice(-4)).toEqual(['--api', '/dns4/host.docker.internal/tcp/5001', '--timeout=10s', 'id'])
		expect(build.command).toEqual(['docker', 'build', '--target', 'local-publisher', '-f', 'ui/Dockerfile', '.', '-t', 'zoltar-local-ipfs-publisher'])
		expect(publish.command.at(-1)).toBe('zoltar-local-ipfs-publisher')
		expect(publish.command).toContain('IPFS_API=/dns4/host.docker.internal/tcp/5001')
		expect(publish.command).not.toContain('-p')
		expect(publish.command).not.toContain('-d')
	})

	test('publish.bat only delegates to the cross-platform local publisher', async () => {
		const rootScripts: unknown = JSON.parse(await readFile(rootPackage, 'utf8'))
		expect(rootScripts).toMatchObject({ scripts: { 'ui:publish:local': 'bun ./tooling/repo/publish-ui-local.mts' } })
		const source = (await readFile(join(repositoryRoot, 'publish.bat'), 'utf8')).replaceAll('\r\n', '\n')
		expect(source).toContain('pushd "%~dp0" || exit /b 1')
		expect(source).toContain('call bun run ui:publish:local\nif errorlevel 1 goto failed')
		expect(source).toContain('exit /b 1')
		expect(source.split('\n').filter(line => /^\s*docker\b/u.test(line))).toEqual([])
	})
})
