import type { ChainBackend } from '../wallet/chainBackend.js'
import { createInjectedBackend } from '../wallet/chainBackend.js'
import { getErrorMessage } from './errors.js'
import { clearSessionLocalEntities } from './localEntityStore.js'
import { formatSavedStateGenesisMismatchDetail } from '../copy/simulation.js'
import { getGenesisNetworkProfile, getPublicNetworkProfile, getPublicNetworkProfileForChainId, getDefaultNetworkProfile, resetRuntimeNetworkProfile, setRuntimeNetworkProfile, type NetworkProfile } from '../wallet/networkProfile.js'
import { readGenesisOutcomeFromLocation } from '../navigation/genesisNavigation.js'
import type { SimulationController } from '../simulation/controller.js'
import { getSavedSimulationStateEnvelope } from '../simulation/savedStates.js'
import { createSimulationBackend } from '../simulation/tevmBackend.js'
import { getRegisteredSimulationScenarios, type SimulationScenario } from '../simulation/scenarios.js'
import { SIMULATION_WALLET_QUERY_PARAM, parseSimulationWalletMode } from '../simulation/simulationWallet.js'

type LocationLike = {
	hash?: string
	hostname: string
	search: string
}

const defaultInjectedBackend = createInjectedBackend()

let activeBackend: ChainBackend | undefined
let activeSimulationController: SimulationController | undefined
let initializeActiveEnvironmentGeneration = 0
let activeEnvironmentGeneration = 0

export const SIMULATION_QUERY_PARAM = 'simulate'
export const SIMULATION_QUERY_VALUE = '1'
const NETWORK_QUERY_PARAM = 'network'

type InitializeActiveEnvironmentDependencies = {
	appId?: 'zoltar' | 'statoblast' | 'trading' | 'openoracle'
	createInjectedBackend?: typeof createInjectedBackend
	createSimulationBackend?: typeof createSimulationBackend
}

const defaultInitializeActiveEnvironmentDependencies = {
	createInjectedBackend,
	createSimulationBackend,
}

function readLocationParams(location: LocationLike) {
	const params = new URLSearchParams(location.search)
	const hash = location.hash ?? ''
	const queryIndex = hash.indexOf('?')
	if (queryIndex === -1) return params

	for (const [key, value] of new URLSearchParams(hash.slice(queryIndex))) {
		params.set(key, value)
	}

	return params
}

function shouldUseSimulationLocation(location: LocationLike) {
	const params = readLocationParams(location)
	// Simulation mode is intentionally available as a public URL opt-in on any hostname,
	// including production deployments. It boots a browser-local chain instead of
	// granting privileged access to production state.
	return params.get(SIMULATION_QUERY_PARAM) === SIMULATION_QUERY_VALUE
}

export function shouldFollowWalletNetwork(location: LocationLike = window.location) {
	return !shouldUseSimulationLocation(location) && !readLocationParams(location).has(NETWORK_QUERY_PARAM)
}

export function simulationLocationKey(location: LocationLike = window.location) {
	return shouldUseSimulationLocation(location) ? JSON.stringify([getSimulationScenario(location), getSimulationStateId(location), getSimulationWalletMode(location)]) : ''
}

function getSimulationScenario(location: LocationLike): SimulationScenario {
	const raw = readLocationParams(location).get('simScenario') ?? undefined
	if (raw === undefined) return 'baseline'
	return getRegisteredSimulationScenarios().includes(raw) ? raw : 'baseline'
}

function getSimulationWalletMode(location: LocationLike) {
	return parseSimulationWalletMode(readLocationParams(location).get(SIMULATION_WALLET_QUERY_PARAM))
}

const SIMULATION_BLOCK_POLL_QUERY_PARAM = 'simBlockPollMs'

/**
 * A simulation can shorten its fallback block poll, so a check that must outlast one poll does not wait the
 * default interval. Ignored outside simulation, and bounded so a typo cannot make the page poll in a busy loop.
 */
export function getSimulationBlockPollIntervalMilliseconds(location: LocationLike = window.location) {
	if (!shouldUseSimulationLocation(location)) return undefined
	const raw = readLocationParams(location).get(SIMULATION_BLOCK_POLL_QUERY_PARAM)
	if (raw === null || !/^[0-9]+$/.test(raw)) return undefined
	const milliseconds = Number(raw)
	return milliseconds >= 100 && milliseconds <= 60_000 ? milliseconds : undefined
}

export function getSimulationStateId(location: LocationLike) {
	const params = readLocationParams(location)
	const stateId = params.get('simState')
	return stateId === null || stateId.trim() === '' ? undefined : stateId
}

type InitializeActiveEnvironmentOptions = {
	shouldCommit?: () => boolean
}

export async function initializeActiveEnvironment(location: LocationLike = window.location, dependencies: InitializeActiveEnvironmentDependencies = defaultInitializeActiveEnvironmentDependencies, options: InitializeActiveEnvironmentOptions = {}) {
	initializeActiveEnvironmentGeneration += 1
	const requestGeneration = initializeActiveEnvironmentGeneration
	const previousSimulationController = activeSimulationController
	const genesisOutcome = readGenesisOutcomeFromLocation({ hash: location.hash ?? '', search: location.search })
	const selectGenesis = (profile: NetworkProfile) => (genesisOutcome === undefined ? profile : getGenesisNetworkProfile(profile, genesisOutcome))

	if (!shouldUseSimulationLocation(location)) {
		const createBackend = dependencies.createInjectedBackend ?? createInjectedBackend
		const requestedNetwork = readLocationParams(location).get(NETWORK_QUERY_PARAM)
		let profile = requestedNetwork === null ? undefined : selectGenesis(getPublicNetworkProfile(requestedNetwork))
		let injectedBackend = createBackend({ profile: profile ?? selectGenesis(getDefaultNetworkProfile()) })
		if (profile === undefined) {
			try {
				const discoveredProfile = getPublicNetworkProfileForChainId(await injectedBackend.getChainId())
				profile = discoveredProfile === undefined ? undefined : selectGenesis(discoveredProfile)
			} catch (error) {
				void error
				// A missing, locked, or unavailable wallet leaves the configured public default in place.
			}
			if (profile !== undefined && profile !== injectedBackend.profile) injectedBackend = createBackend({ profile })
		}
		if (options.shouldCommit?.() === false || requestGeneration !== initializeActiveEnvironmentGeneration) return getActiveBackend()
		activeBackend = injectedBackend
		activeEnvironmentGeneration += 1
		setRuntimeNetworkProfile(injectedBackend.profile)
		activeSimulationController = undefined
		if (previousSimulationController !== undefined) {
			try {
				await previousSimulationController.dispose()
			} catch (error) {
				console.error('[simulation] failed to dispose previous environment', error)
			}
		}
		return getActiveBackend()
	}

	const savedStateId = getSimulationStateId(location)
	let initialBootstrapWarning: string | undefined
	let savedState
	if (savedStateId !== undefined) {
		try {
			savedState = getSavedSimulationStateEnvelope(savedStateId)
			if (savedState !== undefined && (savedState.genesisOutcome ?? 'yes') !== (genesisOutcome ?? 'yes')) {
				initialBootstrapWarning = formatSavedStateGenesisMismatchDetail(savedState.name, savedState.genesisOutcome ?? 'yes')
				savedState = undefined
			}
		} catch (error) {
			initialBootstrapWarning = `Saved simulation state "${savedStateId}" could not be loaded. ${getErrorMessage(error, 'The saved state is invalid')} Falling back to the baseline scenario.`
		}
		if (savedState === undefined && initialBootstrapWarning === undefined) {
			initialBootstrapWarning = `Saved simulation state "${savedStateId}" could not be loaded. Falling back to the baseline scenario.`
		}
	}
	const createSimulationBackendImpl = dependencies.createSimulationBackend ?? createSimulationBackend
	const simulationAppId = dependencies.appId ?? 'zoltar'
	const walletMode = getSimulationWalletMode(location)
	const simulationBackend =
		savedStateId !== undefined && savedState !== undefined
			? await createSimulationBackendImpl({
					appId: simulationAppId,
					...(genesisOutcome === undefined ? {} : { genesisOutcome }),
					savedState,
					savedStateId,
					walletMode,
				})
			: await createSimulationBackendImpl({
					appId: simulationAppId,
					...(genesisOutcome === undefined ? {} : { genesisOutcome }),
					...(initialBootstrapWarning === undefined ? {} : { initialBootstrapWarning }),
					scenario: savedStateId === undefined ? getSimulationScenario(location) : 'baseline',
					walletMode,
				})
	if (requestGeneration !== initializeActiveEnvironmentGeneration) {
		try {
			await simulationBackend.dispose()
		} catch (error) {
			console.error('[simulation] failed to dispose stale replacement environment', error)
		}
		return getActiveBackend()
	}
	activeBackend = simulationBackend
	activeEnvironmentGeneration += 1
	setRuntimeNetworkProfile(simulationBackend.profile)
	activeSimulationController = simulationBackend
	// A new simulation chain shares no entities with the one it replaces, even for the same genesis root.
	clearSessionLocalEntities()
	if (previousSimulationController !== undefined && previousSimulationController !== simulationBackend) {
		try {
			await previousSimulationController.dispose()
		} catch (error) {
			console.error('[simulation] failed to dispose previous environment', error)
		}
	}
	if (activeBackend !== simulationBackend || activeSimulationController !== simulationBackend) return getActiveBackend()
	void simulationBackend.bootstrap().catch(error => {
		console.error('[simulation] bootstrap failed', error)
	})
	return simulationBackend
}

export function getActiveBackend() {
	return activeBackend ?? defaultInjectedBackend
}

export function createActiveEnvironmentGuard() {
	const generation = activeEnvironmentGeneration
	return {
		isCurrent: () => generation === activeEnvironmentGeneration,
	}
}

export function getActiveNetworkProfile(): NetworkProfile {
	return getActiveBackend().profile
}

export function getActiveSimulationController() {
	return activeSimulationController
}

function setActiveEnvironmentForTesting(backend: ChainBackend, simulationController?: SimulationController) {
	activeBackend = backend
	activeEnvironmentGeneration += 1
	activeSimulationController = simulationController
	setRuntimeNetworkProfile(backend.profile)
}

export function installActiveEnvironmentForTesting(backend: ChainBackend, simulationController?: SimulationController) {
	setActiveEnvironmentForTesting(backend, simulationController)
	return () => {
		resetActiveEnvironmentForTesting()
	}
}

export function resetActiveEnvironmentForTesting() {
	initializeActiveEnvironmentGeneration += 1
	activeEnvironmentGeneration += 1
	activeBackend = undefined
	activeSimulationController = undefined
	resetRuntimeNetworkProfile()
}
