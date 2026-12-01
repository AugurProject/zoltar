import { render } from 'preact'
import { act } from 'preact/test-utils'
/// <reference types="bun-types" />

import { zeroAddress } from '@zoltar/core-shared/evm/ethereum'
import type { LoadableValueState } from '@zoltar/ui-core-shared/lib/loadState.js'
import { installDomTestLifecycle } from '@zoltar/ui-core-shared/tests/testUtils/domTestLifecycle.js'
import { fireEvent, within } from '@zoltar/ui-core-shared/tests/testUtils/queries.js'
import { renderIntoDocument } from '@zoltar/ui-core-shared/tests/testUtils/renderIntoDocument.js'
import { installTestRouting } from '@zoltar/ui-core-shared/tests/testUtils/testRouting.js'
import type { ZoltarUniverseSummary } from '@zoltar/ui-core-shared/types/contracts.js'
import type { ZoltarView } from '@zoltar/ui-zoltar-shared/features/types.js'
import { ZoltarRoutes } from '@zoltar/ui-zoltar-shared/features/zoltarSurface/components/ZoltarRoutes.js'
import { ZoltarWorkspaceProvider, type ZoltarWorkspace } from '@zoltar/ui-zoltar-shared/features/zoltarSurface/components/ZoltarWorkspace.js'
import { describe, expect, mock, test } from 'bun:test'
import { createMarketDetails } from '@zoltar/ui-core-shared/tests/testUtils/marketFixtures.js'
import { createForkedUniverseSummary } from '@zoltar/ui-core-shared/tests/testUtils/universeFixtures.js'
import { withFakeClock } from '@zoltar/ui-core-shared/tests/testUtils/fakeClock.js'

function createUniverse(overrides: Partial<ZoltarUniverseSummary> = {}): ZoltarUniverseSummary {
	return createForkedUniverseSummary({
		childUniverses: [
			{ exists: true, forkTime: 0n, outcomeIndex: 0n, outcomeLabel: 'Yes', parentUniverseId: 1n, reputationToken: zeroAddress, universeId: 2n },
			{ exists: false, forkTime: 0n, outcomeIndex: 1n, outcomeLabel: 'No', parentUniverseId: 1n, reputationToken: zeroAddress, universeId: 3n },
		],
		lineage: [
			{ outcomeLabel: undefined, universeId: 0n },
			{ outcomeLabel: 'Alpha', universeId: 1n },
		],
		...overrides,
	})
}

/** The operation slice the Zoltar route containers read; each test overrides the universe and view. */
function createOperations(universe: ZoltarUniverseSummary | undefined, universeError: string | undefined = undefined): ZoltarWorkspace['operations'] {
	return {
		questionFeedback: undefined,
		zoltarChildUniverseFeedback: undefined,
		zoltarMigrationFeedback: undefined,
		zoltarForkFeedback: undefined,
		zoltarForkResult: undefined,
		ensureZoltarUniverse: async () => {
			if (universe === undefined) throw new Error('Missing universe fixture')
			return universe
		},
		loadZoltarUniverse: async () => universe,
		refreshZoltarUniverse: async () => universe,
		selectScalarOutcomeIndexes: () => undefined,
		zoltarUniverseLoadedId: universe?.universeId,
		zoltarUniverseResolvedId: universe?.universeId,
		zoltarUniverseMissing: false,
		loadingZoltarQuestionCount: false,
		loadZoltarQuestionCount: async () => undefined,
		loadCreatedZoltarQuestion: async () => undefined,
		loadZoltarQuestions: async () => undefined,
		zoltarQuestionCount: 0n,
		approveZoltarForkRep: async () => undefined,
		createChildUniverse: async () => undefined,
		createQuestion: async () => undefined,
		forkZoltar: async () => undefined,
		hasLoadedZoltarForkAccess: false,
		hasLoadedZoltarQuestions: false,
		loadZoltarForkAccess: async () => undefined,
		loadZoltarQuestion: async () => undefined,
		loadZoltarQuestionPage: async () => undefined,
		loadingZoltarForkAccess: false,
		loadingZoltarQuestion: false,
		loadingZoltarQuestions: false,
		loadingZoltarUniverse: false,
		migrationBalancesReadAt: undefined,
		migrateInternalRep: async () => undefined,
		questionCreating: false,
		questionError: undefined,
		questionForm: { answerUnit: '', categoricalOutcomes: [], description: '', endTime: '', marketType: 'binary', scalarIncrement: '', scalarMax: '', scalarMin: '', startTime: '', title: '' },
		questionResult: undefined,
		resetQuestion: () => undefined,
		setQuestionForm: () => undefined,
		setZoltarMigrationForm: () => undefined,
		zoltarChildUniverseError: undefined,
		zoltarChildUniversePendingOutcomeIndex: undefined,
		zoltarForkActiveAction: undefined,
		zoltarForkApproval: { error: undefined, loading: false, value: 0n },
		zoltarForkError: undefined,
		zoltarForkPending: false,
		zoltarForkQuestionId: '',
		zoltarForkRepBalanceAttoRep: 10n,
		zoltarMigrationActiveAction: undefined,
		zoltarMigrationChildRepBalancesAttoRep: {},
		zoltarMigrationChildSplitAmountsAttoRep: {},
		zoltarMigrationError: undefined,
		zoltarMigrationForm: { amount: '', outcomeIndexes: [] },
		zoltarMigrationPending: false,
		zoltarMigrationPreparedRepBalanceAttoRep: 0n,
		zoltarQuestionLookupError: undefined,
		zoltarQuestionLookupId: undefined,
		zoltarQuestionPage: { pageIndex: 0, pageSize: 10, questionCount: 0n, questions: [] },
		zoltarQuestions: [],
		zoltarQuestionsError: undefined,
		zoltarUniverse: universe,
		zoltarUniverseError: universeError,
		zoltarUniverseFreshness: { refreshing: false, updatedAt: undefined },
		zoltarQuestionsFreshness: { refreshing: false, updatedAt: undefined },
	}
}

installTestRouting()
describe('ZoltarRoutes', () => {
	let cleanupRenderedComponent: (() => Promise<void>) | undefined

	installDomTestLifecycle({
		afterTest: async () => {
			await cleanupRenderedComponent?.()
			cleanupRenderedComponent = undefined
		},
	})

	async function renderRoute(view: ZoltarView, universe: ZoltarUniverseSummary | undefined, universeState: LoadableValueState = 'ready', universeError: string | undefined = undefined, overrides: Partial<ReturnType<typeof createOperations>> = {}, chainId = '0xaa36a7') {
		const viewChanges: ZoltarView[] = []
		const retries: string[] = []
		const workspace = {
			accountState: { address: zeroAddress, chainId, ethBalanceAttoEth: 0n, wethBalanceAttoEth: 0n },
			activeUniverseId: universe?.universeId ?? 9n,
			currentTimestamp: 10n,
			environmentRefreshKey: 0,
			isConnectingWallet: false,
			onConnectWallet: () => undefined,
			onForkQuestionIdChange: () => undefined,
			onGoToGenesisUniverse: () => undefined,
			onRetryUniverse: () => retries.push('universe'),
			onSwitchNetwork: () => undefined,
			onViewChange: (nextView: ZoltarView) => viewChanges.push(nextView),
			operations: { ...createOperations(universe, universeError), ...overrides },
			universeError,
			universeState,
		}
		const tree = () => (
			<ZoltarWorkspaceProvider workspace={workspace}>
				<ZoltarRoutes view={view} />
			</ZoltarWorkspaceProvider>
		)
		const rendered = await renderIntoDocument(tree())
		cleanupRenderedComponent = rendered.cleanup
		return {
			queries: within(document.body),
			retries,
			viewChanges,
			update: async (next: Partial<ReturnType<typeof createOperations>>) => {
				workspace.operations = { ...workspace.operations, ...next }
				await act(() => {
					render(tree(), rendered.container)
				})
			},
		}
	}

	// The lookup is debounced by 300 ms. A fake clock keeps the "not yet" checks exact on a loaded runner,
	// where a real 100 ms + 200 ms sleep could overrun the debounce and fire the lookup early.
	test('debounces valid fork questions while typing and ignores invalid input', async () => {
		await withFakeClock(async clock => {
			const loadZoltarQuestion = mock(async () => undefined)
			const id = `0x${'12'.repeat(32)}`
			const screen = await renderRoute('fork', createUniverse({ childUniverses: [], hasForked: false }), 'ready', undefined, { zoltarForkQuestionId: '0xinvalid', loadZoltarQuestion })
			await clock.advance(350)
			expect(loadZoltarQuestion).not.toHaveBeenCalled()
			expect(screen.queries.queryByText('Question not found')).toBeNull()
			expect(document.body.textContent).not.toContain('retrieving…')
			await screen.update({ zoltarForkQuestionId: id })
			await clock.advance(100)
			expect(loadZoltarQuestion).not.toHaveBeenCalled()
			await screen.update({ zoltarForkQuestionId: `0x${'13'.repeat(32)}` })
			await clock.advance(299)
			expect(loadZoltarQuestion).not.toHaveBeenCalled()
			await clock.advance(1)
			expect(loadZoltarQuestion).toHaveBeenCalledTimes(1)
			expect(loadZoltarQuestion).toHaveBeenCalledWith(`0x${'13'.repeat(32)}`)
		})
	})

	for (const id of [`0x${'a'.repeat(63)}`, '0x1a', `0x${'b'.repeat(64)}`])
		test(`looks up valid unpadded question ${id} after the delay`, async () => {
			await withFakeClock(async clock => {
				const loadZoltarQuestion = mock(async () => undefined)
				const screen = await renderRoute('fork', createUniverse({ childUniverses: [], hasForked: false }), 'ready', undefined, { zoltarForkQuestionId: id, loadZoltarQuestion })
				expect(loadZoltarQuestion).not.toHaveBeenCalled()
				expect(screen.queries.queryByText('Question not found')).toBeNull()
				await clock.advance(300)
				expect(loadZoltarQuestion).toHaveBeenCalledTimes(1)
				expect(loadZoltarQuestion).toHaveBeenCalledWith(id)
				await clock.advance(350)
				expect(loadZoltarQuestion).toHaveBeenCalledTimes(1)
			})
		})

	test('shows the wrong-network state in the REP tile for a connected wrong-network wallet', async () => {
		const { queries } = await renderRoute('overview', createUniverse({ hasForked: false }), 'ready', undefined, {}, '0x1')
		expect(queries.queryByText('Wallet not connected') === null).toBe(true)
		expect(queries.getByText('Wrong network')).toBeTruthy()
	})

	test('offers Fork and a migration preview in an unforked universe', async () => {
		const { queries, viewChanges } = await renderRoute('universes', createUniverse({ childUniverses: [], hasForked: false, relatedUniversesLoaded: false }))
		expect(queries.getByRole('heading', { name: 'Universes' })).toBeTruthy()
		fireEvent.click(queries.getByRole('button', { name: 'Preview REP migration' }))
		expect(viewChanges).toEqual(['migrate'])
		fireEvent.click(queries.getByRole('button', { name: 'Fork universe' }))
		expect(viewChanges).toEqual(['migrate', 'fork'])
		expect(queries.queryByRole('textbox', { name: 'Open universe by ID' })).toBeNull()
		expect(document.querySelector('.migration-wizard')).toBeNull()
	})

	test('keeps the bounded Universes layout when migration left a full summary cached', async () => {
		const full = createUniverse({ outcomeLabel: 'Alpha', relatedUniversesLoaded: true, zoltarAddress: zeroAddress, forkQuestionDetails: createMarketDetails({ title: 'Cached fork question' }) })
		const screen = await renderRoute('universes', full)
		expect(document.querySelector('.universe-outcome-heading')).toBeTruthy()
		expect(document.querySelector('.entity-card-list')).toBeNull()
		expect(document.querySelector('.loaded-question-preview')).toBeNull()
		expect(document.querySelector('.universe-lineage')).toBeNull()
		expect(document.querySelector('.decision-heading h3')?.textContent).toBe('Alpha')
		const content = document.querySelector('.universe-browser')?.textContent
		await screen.update({ zoltarUniverse: { ...full, childUniverses: [], lineage: undefined, forkQuestionDetails: undefined, relatedUniversesLoaded: false } })
		expect(document.querySelector('.universe-browser')?.textContent).toBe(content)
	})

	test('shows Migrate, not Fork, in the Universes browser of a forked universe', async () => {
		const { queries, viewChanges } = await renderRoute('universes', createUniverse({ childUniverses: [], relatedUniversesLoaded: false }))
		expect(queries.queryByRole('button', { name: 'Fork universe' })).toBeNull()
		fireEvent.click(queries.getByRole('button', { name: 'Migrate REP' }))
		expect(viewChanges).toEqual(['migrate'])
		expect(queries.queryByText('Yes')).toBeNull()
		expect(document.querySelector('.migration-wizard')).toBeNull()
	})

	test('mounts the fork workflow on the Fork route of an unforked universe', async () => {
		const { queries } = await renderRoute('fork', createUniverse({ childUniverses: [], hasForked: false }))
		expect(queries.getByRole('button', { name: 'Fork universe' })).toBeTruthy()
		expect(queries.getByRole('button', { name: 'Approve REP' })).toBeTruthy()
	})

	test('mounts the migration workflow on the Migrate route of a forked universe', async () => {
		const { queries } = await renderRoute('migrate', createUniverse())
		expect(queries.getByRole('heading', { name: 'Select outcomes' })).toBeTruthy()
		expect(queries.getByRole('button', { name: 'Deploy No universe' })).toBeTruthy()
		expect(queries.getByRole('button', { name: 'Continue' }).hasAttribute('disabled')).toBe(true)
		expect(document.querySelectorAll('.migration-wizard-steps button')).toHaveLength(4)
	})

	test('shows and clears REP approval errors on the Migrate route', async () => {
		const screen = await renderRoute('migrate', createUniverse())
		const message = 'Wallet account changed. Please try again.'
		await screen.update({ zoltarForkError: message })
		expect(screen.queries.getByRole('alert').textContent).toContain(message)
		expect(document.querySelector('.migration-wizard')).toBeTruthy()
		await screen.update({ zoltarForkError: undefined })
		expect(screen.queries.queryByText(message)).toBeNull()
	})

	test('reports a forked universe as done on the Fork route and leads to migration', async () => {
		const { queries, viewChanges } = await renderRoute('fork', createUniverse())
		expect(queries.getByText('Universe forked')).toBeTruthy()
		expect(document.querySelector('.empty-state-detail')?.textContent).toMatch(/^Forked .+\. A universe forks only once\. Migrate REP into the child universes you back\.$/)
		expect(document.body.textContent).not.toContain('cannot fork again')
		fireEvent.click(queries.getByRole('button', { name: 'Migrate REP' }))
		expect(viewChanges).toEqual(['migrate'])
	})

	test('retries missing migration details in place when the retained overview read fails', async () => {
		const reads: Array<{ clearCurrentState?: boolean } | undefined> = []
		const { queries } = await renderRoute('migrate', createUniverse({ childUniverses: [], relatedUniversesLoaded: false }), 'ready', 'Failed to load Zoltar universe. Reason: RPC unavailable.', {
			loadZoltarUniverse: async options => {
				reads.push(options)
				return undefined
			},
		})
		expect(document.querySelector('.migration-wizard')).toBeNull()
		expect(queries.getByText('Failed to load Zoltar universe. Reason: RPC unavailable.')).toBeTruthy()
		await act(() => {
			queries.getByRole('button', { name: 'Retry' }).click()
		})
		expect(reads).toEqual([{ clearCurrentState: false }])
	})

	test('shows a disabled migration preview before a fork', async () => {
		const { queries } = await renderRoute('migrate', createUniverse({ childUniverses: [], hasForked: false }))
		expect(document.querySelector('.migration-wizard')).toBeTruthy()
		expect(queries.getByText('This universe must fork before REP can be migrated.')).toBeTruthy()
		expect(queries.getByRole('button', { name: 'Continue' }).hasAttribute('disabled')).toBe(true)
		for (const button of document.querySelectorAll<HTMLButtonElement>('.migration-wizard-steps button')) expect(button.disabled).toBe(true)
	})

	test('shows an explicit not-found state with a Genesis link for a missing universe', async () => {
		for (const view of ['universes', 'fork', 'migrate'] as const) {
			const { queries } = await renderRoute(view, undefined, 'missing')
			expect(queries.getByText('Universe not found')).toBeTruthy()
			expect(queries.getByRole('link', { name: 'Go to root universe' }).getAttribute('href')).toContain('universe=0')
			expect(queries.queryByText('Questions')).toBeNull()
			await cleanupRenderedComponent?.()
			cleanupRenderedComponent = undefined
		}
	})

	test('reports only the missing universe and the way back to Genesis on the Overview', async () => {
		const { queries } = await renderRoute('overview', undefined, 'missing')
		expect(queries.getByText('Not found')).toBeTruthy()
		expect(queries.queryByText('Not forked')).toBeNull()
		expect(queries.queryByText('Wallet REP')).toBeNull()
		expect(queries.queryByText('Migration')).toBeNull()
		expect(queries.getByRole('button', { name: 'Go to root universe' })).toBeTruthy()
	})

	test('offers a retry instead of an endless loading state when the universe read failed', async () => {
		const { queries, retries } = await renderRoute('universes', undefined, 'unknown', 'RPC unavailable')
		expect(queries.getByText('Universe details could not be loaded.')).toBeTruthy()
		expect(queries.queryByText('RPC unavailable')).toBeNull()
		expect(queries.queryByText('Loading universe details…')).toBeNull()
		fireEvent.click(queries.getByRole('button', { name: 'Retry' }))
		expect(retries).toEqual(['universe'])
		await cleanupRenderedComponent?.()
		cleanupRenderedComponent = undefined

		const overview = await renderRoute('overview', undefined, 'unknown', 'RPC unavailable')
		expect(overview.queries.getByText('Unavailable')).toBeTruthy()
		fireEvent.click(overview.queries.getByRole('button', { name: 'Retry' }))
		expect(overview.retries).toEqual(['universe'])
	})

	test('shows an unreadable REP balance as unavailable instead of loading', async () => {
		const universe = createUniverse()
		const viewChanges: ZoltarView[] = []
		const workspace = {
			accountState: { address: zeroAddress, chainId: '0xaa36a7', ethBalanceAttoEth: 0n, wethBalanceAttoEth: 0n },
			activeUniverseId: universe.universeId,
			currentTimestamp: 10n,
			environmentRefreshKey: 0,
			isConnectingWallet: false,
			onConnectWallet: () => undefined,
			onForkQuestionIdChange: () => undefined,
			onGoToGenesisUniverse: () => undefined,
			onRetryUniverse: () => undefined,
			onSwitchNetwork: () => undefined,
			onViewChange: (nextView: ZoltarView) => viewChanges.push(nextView),
			operations: { ...createOperations(universe), zoltarForkRepBalanceAttoRep: undefined },
			universeError: undefined,
			universeState: 'ready' as const,
		}
		cleanupRenderedComponent = (
			await renderIntoDocument(
				<ZoltarWorkspaceProvider workspace={workspace}>
					<ZoltarRoutes view='overview' />
				</ZoltarWorkspaceProvider>,
			)
		).cleanup
		// The overview names the balance the same way as the fork and migrate pages.
		const repField = within(document.body).getByText('Wallet REP').parentElement
		expect(repField?.textContent).toContain('Unavailable')
		expect(repField?.querySelector('.loading-text, [aria-busy="true"]')).toBeNull()
	})

	test('keeps the global question list available for a missing universe', async () => {
		const { queries } = await renderRoute('questions', undefined, 'missing')
		expect(queries.queryByText('Universe not found')).toBeNull()
		expect(queries.getByRole('heading', { name: 'Browse questions' })).toBeTruthy()
	})

	test('leads the Overview with the user status and exactly one next step', async () => {
		const { queries, viewChanges } = await renderRoute('overview', createUniverse())
		expect(queries.getByRole('heading', { name: 'Overview' })).toBeTruthy()
		expect(queries.getByText('Alpha')).toBeTruthy()
		expect(queries.getByText('Migrate your REP into the child universes you back.')).toBeTruthy()
		expect(queries.getByText('Open, no deadline')).toBeTruthy()
		const nextStep = document.body.querySelector('.zoltar-next-step')
		if (!(nextStep instanceof HTMLElement)) throw new Error('Expected the next step')
		const actions = within(nextStep).getAllByRole('button')
		expect(actions).toHaveLength(1)
		fireEvent.click(within(nextStep).getByRole('button', { name: 'Migrate REP' }))
		expect(viewChanges).toEqual(['migrate'])
		expect(document.body.querySelectorAll('.zoltar-model-steps li')).toHaveLength(3)
	})
})
