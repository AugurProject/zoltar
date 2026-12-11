import { capitalPoolStateFixture, capitalOwnerStateFixture } from '../../../../../../tooling/testing/capitalLensFixture.js'
import { addressCloneBindings, boundCloneRuntimeCode, capitalCloneBindings, feeStreamsCloneBindings, repairAuctionCloneBindings, SECURITY_POOL_BINDING_WORDS } from '@zoltar/statoblast-shared/statoblast/securityPool'
import { createPublicClient, encodeAbiParameters, http, getAddress, parseAbiParameters, type Address, type Hex } from '@zoltar/core-shared/evm/ethereum'
import { createMockReadClient, createBlockWithTimestamp, createMulticallStub, getContractFunctionName } from '@zoltar/ui-core-shared/tests/testUtils/protocolTestSupport.js'
import { createFakeBackend } from '@zoltar/ui-core-shared/tests/testUtils/fakeBackend.js'
import { installActiveEnvironmentForTesting } from '@zoltar/ui-core-shared/lib/activeEnvironment.js'
import { getRuntimeNetworkProfile, type NetworkProfile } from '@zoltar/ui-core-shared/wallet/networkProfile.js'
import { getInfraContractAddresses, getSecurityPoolImplementationAddress } from '@zoltar/ui-statoblast-shared/protocol/deploymentHelpers.js'
import { statoblast_securityPool_admission_SecurityPoolHorizonAdmissionPolicy_SecurityPoolHorizonAdmissionPolicy as horizonArtifact } from '@zoltar/ui-statoblast-shared/contractArtifact.js'
import { capitalSnapshot, owner, securityPool, capital, token, index } from './capitalFixture.js'
/** Per-pool module clones. Their shared implementations are the canonical infrastructure addresses. */
export const modules = {
	fees: getAddress('0x0000000000000000000000000000000000000061'),
	engine: getAddress('0x0000000000000000000000000000000000000062'),
	book: getAddress('0x0000000000000000000000000000000000000063'),
	reporters: getAddress('0x0000000000000000000000000000000000000064'),
	fork: getAddress('0x0000000000000000000000000000000000000066'),
}
const infrastructures = new WeakMap<NetworkProfile, ReturnType<typeof getInfraContractAddresses>>()
/** The runtime of a repair auction clone that the fixture's fork coordinator created for `terms`. */
/** The pool's minimum commitment defaults to the fixture snapshot's. */
export function auctionCloneCode(terms: { universeId: bigint; closesAt: bigint; inventoryAttoRep: bigint; shortfallAttoEth: bigint; minimumCommitmentAttoEth?: bigint }) {
	const defaults = capitalSnapshot()
	return boundCloneRuntimeCode(
		fixtureInfrastructure().securityPoolRepairAuctionImplementation,
		repairAuctionCloneBindings({ forkAuthority: modules.fork, securityPool, capitalLedger: capital, collateralToken: defaults.collateralToken, minimumCommitmentAttoEth: defaults.economics.minimumCommitmentAttoEth, securityMultiplierBps: defaults.securityMultiplierBps, ...terms }),
	)
}
/** Deriving deployment addresses hashes large init codes, so the fixture derives them once per network profile. */
export function fixtureInfrastructure() {
	const profile = getRuntimeNetworkProfile()
	const cached = infrastructures.get(profile)
	if (cached !== undefined) return cached
	const derived = getInfraContractAddresses(profile)
	infrastructures.set(profile, derived)
	return derived
}
/** Fork windows belong to the pool's fork coordinator, not to Zoltar. */
export function expectForkCoordinatorDeadlineRead(request: { address: Address; functionName: string }) {
	if ((request.functionName === 'getForkChoiceDeadline' || request.functionName === 'getForkRecapitalizationDeadline') && getAddress(request.address) !== modules.fork) throw new Error(`Expected ${request.functionName} from the fork coordinator, got ${request.address}`)
}
export function capitalClient(initial = capitalSnapshot()) {
	let snapshot = initial
	const overrides: Record<string, unknown> = {}
	const scopedOverrides = new Map<string, unknown>()
	const reads: { address: Address; name: string; args: readonly unknown[] | undefined; blockNumber: bigint | undefined }[] = []
	const multicallBlocks: (bigint | undefined)[] = []
	// Calls to these addresses fail in a multicall that allows failures, as calls to a non-security-pool would.
	const failingMulticallAddresses = new Set<Address>()
	// Explicit code overrides; every pool module otherwise gets the canonical clone runtime for the current snapshot.
	const codes = new Map<Address, Hex>([[token, `0x${horizonArtifact.evm.deployedBytecode.object}`]])
	const capitalCode = (universeId: bigint, economics: { minimumCommitmentAttoEth?: bigint } = {}) => {
		const infra = fixtureInfrastructure()
		return boundCloneRuntimeCode(
			infra.securityPoolCapitalLedgerImplementation,
			capitalCloneBindings({
				universeId,
				repToken: token,
				securityPool,
				zoltar: infra.zoltar,
				securityMultiplierBps: snapshot.securityMultiplierBps,
				minimumCommitmentAttoEth: economics.minimumCommitmentAttoEth ?? snapshot.economics.minimumCommitmentAttoEth,
				lifecycleDelegate: infra.securityPoolCapitalLifecycleDelegate,
				repairAuctionDelegate: infra.securityPoolCapitalRepairAuctionDelegate,
				settlementAuthority: modules.engine,
				forkAuthority: modules.fork,
			}),
		)
	}
	const moduleCode = (address: Address): Hex | undefined => {
		const infra = fixtureInfrastructure()
		const words = (types: string, values: readonly unknown[]) => encodeAbiParameters(parseAbiParameters(types), values)
		switch (address) {
			// The pool is a clone of the canonical implementation; its bound configuration words are not checked here.
			case securityPool:
				return boundCloneRuntimeCode(getSecurityPoolImplementationAddress(), `0x${'00'.repeat(32 * SECURITY_POOL_BINDING_WORDS)}`)
			case capital:
				return capitalCode(snapshot.universeId)
			case index:
				return boundCloneRuntimeCode(infra.securityPoolCommitmentIndexImplementation, addressCloneBindings(capital))
			case modules.fees:
				return boundCloneRuntimeCode(infra.securityPoolCapitalFeeStreamsImplementation, feeStreamsCloneBindings({ capitalLedger: capital, purchaseFeePeriod: snapshot.economics.purchaseFeePeriod, resolutionFeePeriod: snapshot.economics.resolutionFeePeriod }))
			case modules.engine:
				return boundCloneRuntimeCode(infra.securityPoolSettlementImplementation, words('address, address', [securityPool, snapshot.collateralToken]))
			case modules.book:
				return boundCloneRuntimeCode(infra.securityPoolSettlementBookImplementation, words('address, uint256', [modules.engine, snapshot.economics.minimumOutcomeRate]))
			case modules.reporters:
				return boundCloneRuntimeCode(infra.securityPoolReporterLedgerImplementation, words('address, address', [securityPool, infra.zoltar]))
			case modules.fork:
				return boundCloneRuntimeCode(infra.securityPoolForkCoordinatorImplementation, words('address, address, uint248', [securityPool, infra.zoltar, snapshot.originUniverseId]))
			default:
				return undefined
		}
	}
	const client = createPublicClient({ transport: http('https://example.test') }).extend(() => ({
		getChainId: async () => snapshot.chainId,
		multicall: createMulticallStub(async request =>
			request.contracts.map(contract => {
				const name = getContractFunctionName(contract)
				if (!(name in overrides)) throw new Error(`Unexpected capital multicall ${name}`)
				multicallBlocks.push(request.blockNumber)
				// With failures allowed, the client reports each call the node ran as its own success or failure entry.
				if (request.allowFailure !== true) return overrides[name]
				return failingMulticallAddresses.has(getAddress(contract.address)) ? { status: 'failure', error: new Error('execution reverted') } : { status: 'success', result: overrides[name] }
			}),
		),
		getCode: async ({ address }: { address: Address }) => codes.get(address) ?? moduleCode(address),
		getBalance: async () => snapshot.walletAttoEth,
		getBlock: async () => ({ ...createBlockWithTimestamp(snapshot.timestamp), number: snapshot.blockNumber, hash: snapshot.blockHash }),
		...createMockReadClient(async request => {
			reads.push({ address: request.address, name: request.functionName, args: request.args, blockNumber: request.blockNumber })
			expectForkCoordinatorDeadlineRead(request)
			const scopedKey = `${request.address}:${request.functionName}`
			if (scopedOverrides.has(scopedKey)) {
				// A function override answers from the call arguments.
				const scoped = scopedOverrides.get(scopedKey)
				return typeof scoped === 'function' ? Reflect.apply(scoped, undefined, [request.args]) : scoped
			}
			// Deriving deployment addresses hashes large init codes; unrelated reads need no derivation.
			const infrastructure = ['zoltar', 'factory', 'repairAuctionImplementation', 'lifecycleDelegate', 'repairAuctionDelegate'].includes(request.functionName) ? fixtureInfrastructure() : undefined
			const values: Record<string, unknown> = {
				collateralToken: snapshot.collateralToken,
				originUniverseId: snapshot.originUniverseId,
				universeId: snapshot.universeId,
				capitalLedger: capital,
				zoltar: infrastructure?.zoltar,
				factory: infrastructure?.securityPoolFactory,
				isSecurityPool: true,
				settlement: modules.engine,
				commitmentIndex: index,
				repToken: token,
				getRepToken: token,
				ledger: modules.book,
				lifecycleDelegate: infrastructure?.securityPoolCapitalLifecycleDelegate,
				repairAuctionDelegate: infrastructure?.securityPoolCapitalRepairAuctionDelegate,
				repairAuctionImplementation: infrastructure?.securityPoolRepairAuctionImplementation,
				forkAuthority: modules.fork,
				minimumOutcomeExchangeRate: snapshot.economics.minimumOutcomeRate,
				...snapshot.economics,
				acceptedPrice: snapshot.acceptedPrice,
				conservativePrice: snapshot.conservativePrice,
				liquidationPrice: snapshot.liquidationPrice,
				ownerConservativePrice: snapshot.ownerConservativePrice,
				priceFeed: snapshot.priceFeed,
				acceptedExposureLimitAttoEth: snapshot.oracleExposureLimitAttoEth,
				securityMultiplierBps: snapshot.securityMultiplierBps,
				statoblastSecurityMultiplierBps: snapshot.securityMultiplierBps,
				priceValidUntil: snapshot.priceValidUntil,
				isPriceValid: snapshot.priceValid,
				demandAttoEth: snapshot.demandAttoEth,
				availableMintCapacity: snapshot.availableMintCapacityAttoEth,
				totalFreeAttoRep: snapshot.totalFreeAttoRep,
				frozen: snapshot.frozen,
				importing: snapshot.importing,
				exported: snapshot.exported,
				ownerAccount: snapshot.ownerAccount,
				lens: capital,
				ownerCollateral: [snapshot.ownerPrincipalAttoRep, snapshot.ownerCommitmentAttoEth, snapshot.withdrawableAttoRep],
				unclaimedRepairAuctionBids: snapshot.unclaimedRepairAuctionBids,
				totals: [snapshot.totalPledgedAttoRep, snapshot.totalCommitmentAttoEth, snapshot.healthyCommitmentAttoEth],
				currentBatch: snapshot.currentBatch,
				nextBatch: snapshot.nextBatch,
				getForkTime: snapshot.forkTime,
				getForkChoiceDeadline: snapshot.forkChoiceDeadline,
				getForkRecapitalizationDeadline: snapshot.forkRecapitalizationDeadline,
				questionAdmissionPolicy: token,
				questionData: getInfraContractAddresses().zoltarQuestionData,
				maximumQuestionHorizonSeconds: 30n * 86400n,
				reporters: modules.reporters,
				forkController: modules.fork,
				feeStreams: modules.fees,
				questionCount: snapshot.questionCount,
				balanceOf: request.address === snapshot.collateralToken ? snapshot.walletCollateral : snapshot.walletAttoRep,
				allowance: request.address === snapshot.collateralToken ? snapshot.collateralAllowance : snapshot.allowanceAttoRep,
				securityPoolCount: 0n,
				getOutcomeLabels: ['Yes', 'No'],
				getForkThresholdAttoRep: 4n * 10n ** 18n,
				getUniverseTheoreticalSupplyAttoRep: 1_000_000n * 10n ** 18n,
				...overrides,
			}
			if (request.functionName === 'poolState') return overrides['poolState'] ?? capitalPoolStateFixture({ ...values, securityPool })
			if (request.functionName === 'ownerState') {
				if ('ownerState' in overrides) return overrides['ownerState']
				// Scoped ledger reads describe credited state; unscoped overrides also model checkpoint simulations.
				const ownerKey = `${capital}:ownerAccount`
				const scopedOwner = scopedOverrides.get(ownerKey)
				let account = values['ownerAccount']
				if (scopedOverrides.has(ownerKey)) account = typeof scopedOwner === 'function' ? Reflect.apply(scopedOwner, undefined, [[request.args?.[1]]]) : scopedOwner
				const position = snapshot.positions.find(position => position.id === snapshot.ownerAccount.positionId)
				const preview = position?.retirementPreview
				const statuses = ['not-retiring', 'imports-open', 'demand-exceeds-healthy', 'earlier-requests', 'insufficient-spare', 'ready']
				return capitalOwnerStateFixture({
					...values,
					ownerAccount: account,
					accountOf: position === undefined ? undefined : [position.owner, position.batch, position.rep, position.commitment, position.maxHealthyPrice, position.releasedRep, position.feesAttoEth, position.remainingCommitment],
					liquidationStarted: position?.liquidationStarted ?? 0n,
					liquidationElapsed: position?.liquidationElapsed ?? 0n,
					liquidationPenaltyPaid: position?.liquidationPenaltyPaid ?? 0n,
					previewRetirement: preview === undefined ? [0n, snapshot.currentBatch, 0n, 0n, 0n, 0n, 0n] : [BigInt(statuses.indexOf(preview.status)), preview.effectiveCurrentBatch, preview.healthyCommitment, preview.spareCommitment, preview.queuedAheadCommitment, preview.commitmentReduction, preview.releasedRep],
				})
			}
			if (request.functionName === 'securityPool') {
				if (request.address === modules.book) return modules.engine
				return securityPool
			}
			if (request.functionName === 'accountOf' || request.functionName === 'liquidationStarted' || request.functionName === 'liquidationPenaltyPaid' || request.functionName === 'liquidationElapsed') {
				const position = snapshot.positions.find(position => position.id === request.args?.[0])
				if (position === undefined) throw new Error('Unknown position')
				if (request.functionName === 'accountOf') return [position.owner, position.batch, position.rep, position.commitment, position.maxHealthyPrice, position.releasedRep, position.feesAttoEth, position.remainingCommitment]
				return request.functionName === 'liquidationPenaltyPaid' ? (position.liquidationPenaltyPaid ?? 0n) : position.liquidationStarted
			}
			if (request.functionName === 'previewRetirement') {
				const preview = snapshot.positions.find(position => position.id === request.args?.[0])?.retirementPreview
				const statuses = ['not-retiring', 'imports-open', 'demand-exceeds-healthy', 'earlier-requests', 'insufficient-spare', 'ready']
				return preview === undefined ? [0n, snapshot.currentBatch, 0n, 0n, 0n, 0n, 0n] : [BigInt(statuses.indexOf(preview.status)), preview.effectiveCurrentBatch, preview.healthyCommitment, preview.spareCommitment, preview.queuedAheadCommitment, preview.commitmentReduction, preview.releasedRep]
			}
			if (request.functionName === 'getQuestions') {
				if ('getQuestions' in overrides) return overrides['getQuestions']
				const start = request.args?.[0]
				const count = request.args?.[1]
				if (typeof start !== 'bigint' || typeof count !== 'bigint') throw new Error('Missing page bounds')
				const remaining = snapshot.questionCount - start
				return Array.from({ length: Number(remaining < count ? remaining : count) }, (_, i) => start + BigInt(i) + 1n)
			}
			if (!(request.functionName in values)) throw new Error(`Unexpected capital read ${request.functionName}`)
			return values[request.functionName]
		}),
	}))
	const backend = { ...createFakeBackend({ accountAddress: owner }), createReadClient: () => client }
	return {
		client,
		backend,
		reads,
		codes,
		multicallBlocks,
		setRead: (name: string, value: unknown, address?: Address) => {
			if (address === undefined) overrides[name] = value
			else scopedOverrides.set(`${address}:${name}`, value)
		},
		failMulticallAt: (address: Address) => {
			failingMulticallAddresses.add(getAddress(address))
		},
		/** The canonical capital ledger clone runtime of this pool in `universeId`, bound to the pool's minimum commitment. */
		capitalCode,
		setSnapshot: (next: typeof snapshot) => {
			snapshot = next
		},
		install: () => installActiveEnvironmentForTesting(backend),
	}
}
