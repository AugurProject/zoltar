import { test, beforeEach, describe, expect } from 'bun:test'
import { formatStorageSlot } from '../testSupport/storage'
import type { AnvilWindowEthereum } from '../testSupport/simulator/AnvilWindowEthereum'
import { useIsolatedAnvilNode } from '../testSupport/simulator/useIsolatedAnvilNode'
import { REPUTATION_TOKEN_THEORETICAL_SUPPLY_SLOT } from '@zoltar/zoltar-shared/constants'
import { DEFAULT_PROTOCOL_CONFIG } from '@zoltar/core-shared/deployment/protocolConfig'
import { createWriteClient, type WriteClient, writeContractAndWait } from '../testSupport/simulator/utils/clients'
import { DAY, GENESIS_REPUTATION_TOKEN, TEST_ADDRESSES, GENESIS_UNIVERSE, MAX_UINT256 } from '../testSupport/simulator/utils/constants'
import { approveToken, setupTestAccounts, overrideGenesisTheoreticalSupply, getERC20Balance, getChildUniverseId, contractExists, sortStringArrayByKeccak } from '../testSupport/simulator/utils/utilities'
import assert from '../testSupport/simulator/utils/assert'
import { addressString } from '../testSupport/simulator/utils/bigint'
import { decodeEventLog, encodeDeployData, parseAbi, getAddress, hexToBytes, isHex, type Address } from '@zoltar/core-shared/evm/ethereum'
import {
	addRepToMigrationBalance,
	ensureChild,
	ensureZoltarDeployed,
	forkUniverse,
	getMigrationRepBalanceAttoRep,
	getRepTokenAddress,
	getTotalTheoreticalSupply,
	getUniverseData,
	getUniverseTheoreticalSupplyAttoRep,
	getZoltarAddress,
	getZoltarForkBurnDivisor,
	getZoltarForkThreshold,
	getZoltarForkThresholdDivisor,
	isZoltarDeployed,
	splitMigrationRep,
	getZoltarNonDecisionThreshold,
} from '../testSupport/simulator/utils/contracts/zoltar'
import { createQuestion, getAnswerOptionName, makeQuestion } from '../testSupport/simulator/utils/contracts/zoltarQuestionData'
import { getQuestionId } from '@zoltar/zoltar-shared/questions/questionId'
import { ensureDefined, strictEqualTypeSafe } from '../testSupport/simulator/utils/testUtils'
import { ReputationToken_ReputationToken, test_RepV2GenesisMock_RepV2GenesisMock, test_statoblast_FalseReturningERC20_FalseReturningERC20, Zoltar_Zoltar } from '../types/contractArtifact'
import { formatScalarOutcomeLabel, getScalarOutcomeIndex } from '@zoltar/zoltar-shared/questions/scalarOutcome'
import { PERMIT_TYPES, signTypedDataV4, tokenDomain } from '../testSupport/simulator/utils/typedDataSignatures'

// Forker deposit fraction: the deposit is 5% of total supply (1/20).
const FORKER_DEPOSIT_FRACTION = 20n
const SCALAR_RESERVED_BITS_MASK = ((1n << 15n) - 1n) << 240n

function withScalarReservedBits(answer: bigint, reservedBits = 1n) {
	return answer | ((reservedBits << 240n) & SCALAR_RESERVED_BITS_MASK)
}

async function signPermit(ethereum: AnvilWindowEthereum, owner: Address, token: Address, tokenName: string, spender: Address, value: bigint, nonce: bigint, deadline: bigint, chainId = 1) {
	return await signTypedDataV4(ethereum, owner, {
		domain: tokenDomain(token, tokenName, chainId),
		primaryType: 'Permit',
		types: PERMIT_TYPES,
		message: { owner, spender, value: value.toString(), nonce: nonce.toString(), deadline: deadline.toString() },
	})
}

describe('Contract Test Suite', () => {
	const { getAnvilWindowEthereum } = useIsolatedAnvilNode()
	let mockWindow: AnvilWindowEthereum
	let client: WriteClient

	beforeEach(async () => {
		mockWindow = getAnvilWindowEthereum()
		client = createWriteClient(mockWindow, TEST_ADDRESSES[0])
		await setupTestAccounts(mockWindow)
		await ensureZoltarDeployed(client)
	})

	test('#1395 forkUniverse rejects an unknown universe before and after genesis forks', async () => {
		const unknown = 123456n
		assert.strictEqual(BigInt((await getUniverseData(client, unknown)).reputationToken), 0n)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		const question = makeQuestion('Unknown universe fork')
		await createQuestion(client, question, ['Yes', 'No'])
		const questionId = getQuestionId(question, ['Yes', 'No'])
		await assert.rejects(forkUniverse(client, unknown, questionId), /Unknown universe/)
		await forkUniverse(client, 0n, questionId)
		await assert.rejects(forkUniverse(client, unknown, questionId), /Unknown universe/)
		await ensureChild(client, 0n, 1n)
		await assert.rejects(forkUniverse(client, unknown, questionId), /Unknown universe/)
		assert.strictEqual(BigInt((await getUniverseData(client, unknown)).reputationToken), 0n, 'a rejected fork must not create the universe')
		assert.strictEqual((await getUniverseData(client, unknown)).forkTime, 0n, 'a rejected fork must not record a fork time')
	})

	test('canDeployContract', async () => {
		const isDeployed = await isZoltarDeployed(client)
		assert.ok(isDeployed, 'Not Deployed!')

		const genesisUniverseData = await getUniverseData(client, 0n)
		assert.strictEqual(BigInt(genesisUniverseData.reputationToken), GENESIS_REPUTATION_TOKEN, 'Genesis universe not recognized or not initialized properly')
		const seededBalances = await Promise.all(TEST_ADDRESSES.map(address => getERC20Balance(client, addressString(GENESIS_REPUTATION_TOKEN), addressString(address))))
		const seededBalanceTotal = seededBalances.reduce((total, balance) => total + balance, 0n)
		const actualSupply = await client.readContract({
			abi: ReputationToken_ReputationToken.abi,
			address: addressString(GENESIS_REPUTATION_TOKEN),
			functionName: 'totalSupply',
			args: [],
		})
		const theoreticalSupply = await getTotalTheoreticalSupply(client, addressString(GENESIS_REPUTATION_TOKEN))
		assert.strictEqual(seededBalanceTotal, actualSupply, 'seeded REP balances should equal actual supply')
		assert.strictEqual(actualSupply, theoreticalSupply, 'seeded REP actual and theoretical supply should match')
		assert.ok(theoreticalSupply <= 11_000_000n * 10n ** 18n, 'seeded REP supply should remain within the protocol cap')
	})

	test('exposes configured fork economics', async () => {
		assert.strictEqual(await getZoltarForkBurnDivisor(client), DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor, 'fork burn divisor mismatch')
		assert.strictEqual(await getZoltarForkThresholdDivisor(client), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, 'fork threshold divisor mismatch')
	})

	test('rounds every nonzero universe supply up to a positive fork threshold without overflow', async () => {
		const question = makeQuestion('Canonical child supply authority #1533')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, question, outcomes)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(question, outcomes))
		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		const child = getChildUniverseId(GENESIS_UNIVERSE, 1n)
		const universeSupplySlot = formatStorageSlot(REPUTATION_TOKEN_THEORETICAL_SUPPLY_SLOT)
		const divisor = DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor
		const boundarySupplies = [0n, 1n, divisor - 1n, divisor, divisor + 1n, MAX_UINT256 - (MAX_UINT256 % divisor)]
		let state = 0x5eedn
		const generatedSupplies = Array.from({ length: 32 }, () => {
			state = (state * 6364136223846793005n + 1442695040888963407n) & MAX_UINT256
			return state
		})
		for (const supply of [...boundarySupplies, ...generatedSupplies]) {
			await mockWindow.addStateOverrides({
				[getRepTokenAddress(child)]: { stateDiff: { [universeSupplySlot]: supply } },
			})
			const expected = supply === 0n ? 0n : supply / divisor + (supply % divisor === 0n ? 0n : 1n)
			assert.strictEqual(await getZoltarForkThreshold(client, child), expected, `ceiling threshold mismatch for supply ${supply.toString()}`)
		}
	})

	test('fork initiation charges the configured admission haircut', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('child theoretical maximum supply')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)

		const parentSupplyBeforeFork = await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE)
		const forkThresholdAttoRep = parentSupplyBeforeFork / DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor
		const forkHaircut = forkThresholdAttoRep / DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(questionData, outcomes))
		assert.strictEqual(await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address), forkThresholdAttoRep - forkHaircut, 'fork initiator migration credit should exclude the admission haircut')

		const outcomeIndex = 1n
		await ensureChild(client, GENESIS_UNIVERSE, outcomeIndex)
		const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)
		const expectedMaximumSupply = parentSupplyBeforeFork - forkHaircut
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, childUniverseId), expectedMaximumSupply, 'child theoretical maximum should exclude the fork admission haircut')
		assert.strictEqual(await getTotalTheoreticalSupply(client, getRepTokenAddress(childUniverseId)), expectedMaximumSupply, 'child REP token maximum should match the child universe theoretical supply')
	})

	test('#1713 a direct fork enforces its reviewed REP ceiling with ample allowance', async () => {
		const token = addressString(GENESIS_REPUTATION_TOKEN)
		await overrideGenesisTheoreticalSupply(mockWindow, client, token, 1_000n)
		const question = makeQuestion('bounded direct fork')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, question, outcomes)
		await approveToken(client, token, getZoltarAddress())
		const ceiling = await getZoltarForkThreshold(client, GENESIS_UNIVERSE)
		await overrideGenesisTheoreticalSupply(mockWindow, client, token, 2_000n)
		const abi = parseAbi(['function forkUniverse(uint248 universeId,uint256 questionId,uint256 maximumThresholdAttoRep)'])
		const submit = (maximum: bigint) => writeContractAndWait(client, () => client.writeContract({ abi, address: getZoltarAddress(), functionName: 'forkUniverse', args: [GENESIS_UNIVERSE, getQuestionId(question, outcomes), maximum] }))
		const balanceBefore = await getERC20Balance(client, token, client.account.address)
		await assert.rejects(submit(ceiling), /Fork threshold exceeds maximum/)
		assert.strictEqual(await getERC20Balance(client, token, client.account.address), balanceBefore)
		assert.strictEqual((await getUniverseData(client, GENESIS_UNIVERSE)).forkTime, 0n)
		const liveThreshold = await getZoltarForkThreshold(client, GENESIS_UNIVERSE)
		await submit(liveThreshold)
		assert.strictEqual(await getERC20Balance(client, token, client.account.address), balanceBefore - liveThreshold)
	})

	test('#1629 constructor rejects missing question-data code', async () => {
		const data = encodeDeployData({
			abi: Zoltar_Zoltar.abi,
			bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
			args: [addressString(TEST_ADDRESSES[1]), addressString(GENESIS_REPUTATION_TOKEN), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
		})
		await assert.rejects(
			writeContractAndWait(client, () => client.sendTransaction({ data })),
			/Question data address must contain code/,
		)
	})

	test('constructor rejects an invalid fork threshold divisor', async () => {
		const zoltarQuestionDataAddress = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'zoltarQuestionData',
			address: getZoltarAddress(),
			args: [],
		})
		const invalidThresholdDeployment = encodeDeployData({
			abi: Zoltar_Zoltar.abi,
			bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
			args: [zoltarQuestionDataAddress, addressString(GENESIS_REPUTATION_TOKEN), 1n, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
		})

		await assert.rejects(
			writeContractAndWait(client, () => client.sendTransaction({ data: invalidThresholdDeployment })),
			/Zoltar fork threshold divisor must be greater than one/,
		)
	})

	test('constructor accepts the mainnet REPv2 theoretical-supply selector without authorization extensions', async () => {
		const theoreticalSupply = 11_000_000n * 10n ** 18n
		const repDeployment = encodeDeployData({
			abi: test_RepV2GenesisMock_RepV2GenesisMock.abi,
			bytecode: `0x${test_RepV2GenesisMock_RepV2GenesisMock.evm.bytecode.object}`,
			args: [theoreticalSupply],
		})
		const repReceipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: repDeployment }) })
		const repAddress = repReceipt.contractAddress
		if (repAddress === undefined || repAddress === null) throw new Error('REPv2-compatible genesis deployment address missing')

		const functionNames = new Set<string>(test_RepV2GenesisMock_RepV2GenesisMock.abi.flatMap(item => (item.type === 'function' ? [item.name] : [])))
		assert.ok(functionNames.has('getTotalTheoreticalSupply'), 'fixture must expose the mainnet REPv2 theoretical-supply selector')
		for (const unsupportedFunction of ['permit', 'nonces', 'receiveWithAuthorization', 'transferWithAuthorization']) {
			assert.ok(!functionNames.has(unsupportedFunction), `fixture must not expose ${unsupportedFunction}`)
		}

		const zoltarQuestionDataAddress = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'zoltarQuestionData',
			address: getZoltarAddress(),
			args: [],
		})
		const zoltarDeployment = encodeDeployData({
			abi: Zoltar_Zoltar.abi,
			bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
			args: [zoltarQuestionDataAddress, repAddress, DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
		})
		const zoltarReceipt = await client.waitForTransactionReceipt({ hash: await client.sendTransaction({ data: zoltarDeployment }) })
		const zoltarAddress = zoltarReceipt.contractAddress
		if (zoltarAddress === undefined || zoltarAddress === null) throw new Error('Zoltar deployment address missing')

		assert.strictEqual(await client.readContract({ abi: Zoltar_Zoltar.abi, address: zoltarAddress, functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [0n] }), theoreticalSupply, 'genesis universe must use mainnet REPv2 theoretical supply')
	})

	test('constructor rejects an invalid fork burn divisor', async () => {
		const zoltarQuestionDataAddress = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'zoltarQuestionData',
			address: getZoltarAddress(),
			args: [],
		})
		for (const invalidBurnDivisor of [1n, 2n, 3n, 4n]) {
			const invalidBurnDeployment = encodeDeployData({
				abi: Zoltar_Zoltar.abi,
				bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
				args: [zoltarQuestionDataAddress, addressString(GENESIS_REPUTATION_TOKEN), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, invalidBurnDivisor],
			})

			await assert.rejects(
				writeContractAndWait(client, () => client.sendTransaction({ data: invalidBurnDeployment })),
				/Zoltar fork burn divisor must be at least five/,
			)
		}
	})

	test('forkUniverse rejects false-returning genesis REP transfers', async () => {
		const falseReturningGenesisRep = hexToBytes(`0x${test_statoblast_FalseReturningERC20_FalseReturningERC20.evm.deployedBytecode.object}`)
		if (falseReturningGenesisRep === undefined) throw new Error('false returning token bytecode missing')
		const questionData = makeQuestion('false-returning genesis rep fork test')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		await mockWindow.addStateOverrides({
			[addressString(GENESIS_REPUTATION_TOKEN)]: {
				code: falseReturningGenesisRep,
			},
		})

		await assert.rejects(forkUniverse(client, GENESIS_UNIVERSE, questionId), /SafeERC20Ops token returned false from ERC20 call/)
	})

	test.each([
		{ name: 'missing genesis REP token code', supply: undefined, override: { code: hexToBytes('0x') }, expected: /Genesis REP token address must contain code/ },
		{ name: 'zero genesis REP theoretical supply', override: undefined, supply: 0n, expected: /Genesis REP missing supply: theoretical supply must be non-zero/ },
		{ name: 'genesis REP theoretical supply above the protocol maximum', override: undefined, supply: 11_000_000n * 10n ** 18n + 1n, expected: /Genesis REP exceeds maximum supply/ },
	])('constructor rejects $name', async ({ override, supply, expected }) => {
		const zoltarQuestionDataAddress = await client.readContract({ abi: Zoltar_Zoltar.abi, functionName: 'zoltarQuestionData', address: getZoltarAddress(), args: [] })
		const deployment = encodeDeployData({
			abi: Zoltar_Zoltar.abi,
			bytecode: `0x${Zoltar_Zoltar.evm.bytecode.object}`,
			args: [zoltarQuestionDataAddress, addressString(GENESIS_REPUTATION_TOKEN), DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor, DEFAULT_PROTOCOL_CONFIG.forkBurnDivisor],
		})

		if (supply !== undefined) await overrideGenesisTheoreticalSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), supply)
		else if (override !== undefined) await mockWindow.addStateOverrides({ [addressString(GENESIS_REPUTATION_TOKEN)]: override })

		await assert.rejects(
			writeContractAndWait(client, () => client.sendTransaction({ data: deployment })),
			expected,
		)
	})

	test('forkUniverse rejects uninitialized universes without mutating fork state', async () => {
		const missingUniverseId = 999_999n
		const questionData = makeQuestion('missing universe fork test')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		await assert.rejects(forkUniverse(client, missingUniverseId, questionId), /Unknown universe/)

		const universeData = await getUniverseData(client, missingUniverseId)
		assert.strictEqual(universeData.forkTime, 0n, 'missing universe should remain unforked')
	})

	test('forkUniverse rejects zero tracked supply after a valid full-supply burn', async () => {
		const questionData = makeQuestion('fork storage guard coverage')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		const universeTheoreticalSupplyAttoRep = await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE)
		let totalBurned = 0n
		for (const testAddress of TEST_ADDRESSES) {
			const burner = createWriteClient(mockWindow, testAddress)
			const balance = await getERC20Balance(burner, addressString(GENESIS_REPUTATION_TOKEN), burner.account.address)
			if (balance === 0n) continue
			await approveToken(burner, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
			await writeContractAndWait(burner, () =>
				burner.writeContract({
					abi: Zoltar_Zoltar.abi,
					address: getZoltarAddress(),
					functionName: 'burnRep',
					args: [GENESIS_UNIVERSE, balance],
				}),
			)
			totalBurned += balance
		}
		assert.strictEqual(totalBurned, universeTheoreticalSupplyAttoRep, 'funded test accounts should hold the complete tracked REP supply')
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE), 0n, 'full-supply burn should reach the public zero-supply state')
		await assert.rejects(forkUniverse(client, GENESIS_UNIVERSE, questionId), /Fork threshold must be non-zero/)
	})

	test('pre-fork migration and REP burn guards expose their specific reasons', async () => {
		const zoltar = getZoltarAddress()

		await assert.rejects(
			writeContractAndWait(client, () =>
				client.writeContract({
					abi: Zoltar_Zoltar.abi,
					address: zoltar,
					functionName: 'burnRep',
					args: [GENESIS_UNIVERSE, 0n],
				}),
			),
			/Burn amount zero/,
		)
		await assert.rejects(
			writeContractAndWait(client, () =>
				client.writeContract({
					abi: Zoltar_Zoltar.abi,
					address: zoltar,
					functionName: 'burnRep',
					args: [999_999n, 1n],
				}),
			),
			// No REP token is deployed for this universe, so the burn call reverts without a reason.
			/execution reverted/,
		)
		await assert.rejects(ensureChild(client, GENESIS_UNIVERSE, 1n), /Universe has not forked, so child universes are unavailable/)
		await assert.rejects(addRepToMigrationBalance(client, GENESIS_UNIVERSE, 1n), /Universe has not forked, so migration balance cannot be added/)
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, 1n, [1n]), /Universe has not forked, so migration REP cannot be split/)

		// A burn above the theoretical supply fails the supply read once burned REP exceeds the external supply.
		const genesisRep = addressString(GENESIS_REPUTATION_TOKEN)
		await overrideGenesisTheoreticalSupply(mockWindow, client, genesisRep, 1_000n)
		await approveToken(client, genesisRep, zoltar)
		const reducedSupplyAttoRep = await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE)
		await assert.rejects(
			writeContractAndWait(client, () =>
				client.writeContract({
					abi: Zoltar_Zoltar.abi,
					address: zoltar,
					functionName: 'burnRep',
					args: [GENESIS_UNIVERSE, reducedSupplyAttoRep + 1n],
				}),
			),
			/Genesis supply below burned REP/,
		)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE), reducedSupplyAttoRep)
	})

	test('late genesis migration cannot exceed the frozen theoretical supply', async () => {
		const genesisRep = addressString(GENESIS_REPUTATION_TOKEN)
		await overrideGenesisTheoreticalSupply(mockWindow, client, genesisRep, 1_000n)
		const question = makeQuestion('late genesis migration guard')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, question, outcomes)
		await approveToken(client, genesisRep, getZoltarAddress())
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(question, outcomes))
		const supply = await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE)
		const credit = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		const walletBalance = await getERC20Balance(client, genesisRep, client.account.address)

		await assert.rejects(addRepToMigrationBalance(client, GENESIS_UNIVERSE, supply + 1n), /arithmetic underflow or overflow/)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE), supply)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address), credit)
		assert.strictEqual(await getERC20Balance(client, genesisRep, client.account.address), walletBalance)
	})

	test('fork and child deployment reject repeated lifecycle actions', async () => {
		const questionData = makeQuestion('repeat lifecycle guard coverage')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		await assert.rejects(forkUniverse(client, GENESIS_UNIVERSE, questionId), /Universe already forked/)
		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		const repeatReceipt = await client.waitForTransactionReceipt({ hash: await ensureChild(client, GENESIS_UNIVERSE, 1n) })
		assert.strictEqual(repeatReceipt.logs.length, 0, 'an existing child is returned without redeploying it or emitting DeployChild again')
	})

	test('canForkQuestion', async () => {
		const client2 = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const zoltar = getZoltarAddress()
		const questionText = 'test question'
		const outcomes = sortStringArrayByKeccak(['Outcome 1', 'Outcome 2', 'Outcome 3', 'Outcome 4'])

		await approveToken(client2, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		// Create the question on ZoltarQuestionData
		const questionData = makeQuestion(questionText)
		await createQuestion(client, questionData, outcomes)

		const preForkUniverseData = await getUniverseData(client, GENESIS_UNIVERSE)
		const genesisRepToken = getRepTokenAddress(GENESIS_UNIVERSE)
		const totalTheoreticalSupplyAttoRep = await getTotalTheoreticalSupply(client, genesisRepToken)
		assert.strictEqual(preForkUniverseData.forkTime, 0n, 'Universe was forked already')
		assert.strictEqual(preForkUniverseData.parentUniverseId, 0n, 'Universe had parent')
		assert.strictEqual(preForkUniverseData.forkingOutcomeIndex, 0n, 'Universe has forking outcome index')
		assert.strictEqual(preForkUniverseData.reputationToken, genesisRepToken, 'Universe reputation token mismatch')
		const priorRepbalance = await getERC20Balance(client, genesisRepToken, client.account.address)

		const questionId = getQuestionId(questionData, outcomes)

		// do fork
		const forkHash = await forkUniverse(client, GENESIS_UNIVERSE, questionId)
		const forkReceipt = await client.waitForTransactionReceipt({ hash: forkHash })
		const afterForkBalance = await getERC20Balance(client, genesisRepToken, client.account.address)
		assert.strictEqual(afterForkBalance + totalTheoreticalSupplyAttoRep / FORKER_DEPOSIT_FRACTION, priorRepbalance, 'balance mismatch')
		const universeData = await getUniverseData(client, GENESIS_UNIVERSE)
		const forkLog = forkReceipt.logs
			.filter(log => log.address.toLowerCase() === getZoltarAddress().toLowerCase())
			.map(log =>
				decodeEventLog({
					abi: Zoltar_Zoltar.abi,
					data: log.data,
					topics: log.topics,
				}),
			)
			.find(log => log.eventName === 'UniverseForked')
		if (forkLog === undefined) throw new Error('missing UniverseForked log')
		assert.ok(universeData.forkTime > 0, 'Universe was supposed to be forked')
		assert.strictEqual(universeData.parentUniverseId, 0n, 'Universe had parent')
		assert.strictEqual(universeData.forkingOutcomeIndex, 0n, 'Universe has forking outcome index')
		assert.strictEqual(universeData.reputationToken, genesisRepToken, 'Wrong rep token')
		ensureDefined(client.account, 'client.account is undefined')
		assert.strictEqual(await getERC20Balance(client, genesisRepToken, zoltar), 0n, "forker's deposit should be burned (not held)")
		assert.strictEqual(forkLog.args.forker, client.account.address, 'UniverseForked should identify the forker')
		assert.strictEqual(forkLog.args.universeId, GENESIS_UNIVERSE, 'UniverseForked should identify the forked universe')
		assert.strictEqual(forkLog.args.questionId, questionId, 'UniverseForked should identify the fork question')
		assert.strictEqual(forkLog.args.forkTime, universeData.forkTime, 'UniverseForked should expose the stored fork time')
		assert.strictEqual(forkLog.args.forkThresholdAttoRep, totalTheoreticalSupplyAttoRep / FORKER_DEPOSIT_FRACTION, 'UniverseForked should expose the fork threshold')
		assert.strictEqual(forkLog.args.migrationRepBalanceAttoRep, await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address), 'UniverseForked should expose the forker migration balance')
		assert.strictEqual(forkLog.args.universeTheoreticalSupplyAttoRep, await getUniverseTheoreticalSupplyAttoRep(client, GENESIS_UNIVERSE), 'UniverseForked should expose the new universe theoretical supply')

		// forker claim balance
		const outcomeIndexes = [0, 1, 3]
		const balance = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		await splitMigrationRep(client, GENESIS_UNIVERSE, balance, outcomeIndexes)

		assert.strictEqual(await getERC20Balance(client, genesisRepToken, zoltar), 0n, "forker's deposit should be burned")
		for (const index of outcomeIndexes) {
			const indexUniverse = getChildUniverseId(GENESIS_UNIVERSE, index)
			const repForIndex = getRepTokenAddress(indexUniverse)
			assert.ok(await contractExists(client, repForIndex), `rep token for index ${index} exists`)
			const ourBalance = await getERC20Balance(client, repForIndex, client.account.address)
			assert.strictEqual(ourBalance, await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address))
		}

		// Native migration has no deadline: it still works after a security pool's nine-week fork schedule (#1377).
		await mockWindow.setTime(universeData.forkTime + 63n * DAY + 1n)
		const splitOutcomeIndexes = [0, 1, 2]
		const priorBalances = await Promise.all(
			splitOutcomeIndexes.map(async index => {
				const indexUniverse = getChildUniverseId(GENESIS_UNIVERSE, index)
				const repForIndex = getRepTokenAddress(indexUniverse)
				return (await contractExists(client, repForIndex)) ? await getERC20Balance(client, repForIndex, client.account.address) : 0n
			}),
		)
		const priorSplitBalance = await getERC20Balance(client, genesisRepToken, client.account.address)
		await addRepToMigrationBalance(client, GENESIS_UNIVERSE, priorSplitBalance)
		await splitMigrationRep(client, GENESIS_UNIVERSE, priorSplitBalance, splitOutcomeIndexes)

		assert.strictEqual(await getERC20Balance(client, genesisRepToken, client.account.address), 0n, "splitter's rep should be gone")
		for (const [index, outcomeIndex] of splitOutcomeIndexes.entries()) {
			const indexUniverse = getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)
			const repForIndex = getRepTokenAddress(indexUniverse)
			assert.ok(await contractExists(client, repForIndex), `rep token for index ${outcomeIndex} exists`)
			const priorBalance = ensureDefined(priorBalances[index], `priorBalance at index ${index} is undefined`)
			const ourBalance = await getERC20Balance(client, repForIndex, client.account.address)
			assert.strictEqual(ourBalance, priorSplitBalance + priorBalance, 'after split balance mismatch')
		}
	})

	test('splitMigrationRep prepares the supplied REP amount and rolls preparation back when splitting fails', async () => {
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		const questionData = { title: 'Atomic REP preparation and split', description: '', startTime: 0n, endTime: 0n, numTicks: 0n, displayValueMin: 0n, displayValueMax: 0n, answerUnit: '' }
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(questionData, outcomes))
		const migrator = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		await approveToken(migrator, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		const split = async (amount: bigint, indexes: bigint[], preparationAttoRep = 0n) =>
			await writeContractAndWait(migrator, () =>
				migrator.writeContract({
					address: getZoltarAddress(),
					abi: Zoltar_Zoltar.abi,
					functionName: 'splitMigrationRep',
					args: [GENESIS_UNIVERSE, amount, indexes, preparationAttoRep],
				}),
			)
		const initialBalance = await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address)
		await split(10n, [0n], 10n)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(migrator, GENESIS_UNIVERSE, migrator.account.address), 10n)
		assert.strictEqual(await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address), initialBalance - 10n)
		await split(15n, [1n], 5n)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(migrator, GENESIS_UNIVERSE, migrator.account.address), 15n)
		assert.strictEqual(await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address), initialBalance - 15n)
		await split(15n, [2n], 5n)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(migrator, GENESIS_UNIVERSE, migrator.account.address), 20n)
		assert.strictEqual(await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address), initialBalance - 20n)
		for (const [outcomeIndex, expectedBalance] of [
			[0n, 10n],
			[1n, 15n],
			[2n, 15n],
		]) {
			if (outcomeIndex === undefined || expectedBalance === undefined) throw new Error('Missing expected outcome balance')
			assert.strictEqual(await getERC20Balance(migrator, getRepTokenAddress(getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)), migrator.account.address), expectedBalance)
		}
		await assert.rejects(split(20n, [0n], 0n), /Cannot migrate more than internal balance/)
		await assert.rejects(split(20n, [0n, 99n], 10n), /Malformed outcome index/)
		await assert.rejects(split(20n, [0n, 0n], 10n), /Cannot migrate more than internal balance/)
		await assert.rejects(split(20n, [], 20n), /Select at least one outcome universe/)
		await assert.rejects(split(0n, [0n], 20n), /Split amount must be greater than zero/)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(migrator, GENESIS_UNIVERSE, migrator.account.address), 20n)
		assert.strictEqual(await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address), initialBalance - 20n)
		await split(20n, [0n], 10n)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(migrator, GENESIS_UNIVERSE, migrator.account.address), 30n)
		await split(5n, [2n, 0n, 1n], 5n)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(migrator, GENESIS_UNIVERSE, migrator.account.address), 35n)
		assert.strictEqual(await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address), initialBalance - 35n)
		for (const outcomeIndex of [0n, 1n, 2n]) {
			assert.strictEqual(await getERC20Balance(migrator, getRepTokenAddress(getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)), migrator.account.address), outcomeIndex === 0n ? 35n : 20n)
		}
		await split(5n, [2n, 1n])
		assert.strictEqual(await getERC20Balance(migrator, addressString(GENESIS_REPUTATION_TOKEN), migrator.account.address), initialBalance - 35n)
		const childIds = [2n, 0n, 1n, 99n].map(outcomeIndex => getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex))
		const readAmounts = (ids: bigint[], owner = migrator.account.address) => migrator.readContract({ address: getZoltarAddress(), abi: Zoltar_Zoltar.abi, functionName: 'getChildMigrationRepAmountsAttoRep', args: [owner, GENESIS_UNIVERSE, ids] })
		assert.deepStrictEqual(await readAmounts(childIds), [25n, 35n, 25n, 0n])
		assert.deepStrictEqual(await readAmounts([]), [])
		assert.deepStrictEqual(await readAmounts(childIds, client.account.address), [0n, 0n, 0n, 0n])
	})

	test('splitMigrationRep preserves child balances across outcome orderings and rejects double use of the same balance', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('split migration ordering property')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No', 'Maybe', 'Later'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		const migrationBalance = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, migrationBalance, []), /Select at least one outcome universe/)
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, 0n, [0n]), /Split amount must be greater than zero/)
		const outcomeOrderings: Array<(number | bigint)[]> = [
			[0n, 1n, 3n],
			[3n, 1n, 0n],
		]
		const results: Array<{ childBalances: bigint[]; remainingMigrationBalance: bigint }> = []

		for (const outcomeIndexes of outcomeOrderings) {
			const snapshot = await mockWindow.anvilSnapshot()
			await splitMigrationRep(client, GENESIS_UNIVERSE, migrationBalance, outcomeIndexes)
			const childBalances = await Promise.all(
				outcomeIndexes.map(async outcomeIndex => {
					const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)
					const repToken = getRepTokenAddress(childUniverseId)
					return await getERC20Balance(client, repToken, client.account.address)
				}),
			)
			results.push({
				childBalances,
				remainingMigrationBalance: await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address),
			})
			await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, migrationBalance, outcomeIndexes), /Cannot migrate more than internal balance: requested child REP exceeds sender migration REP/)
			await mockWindow.anvilRevert(snapshot)
		}

		assert.deepStrictEqual(results[0], results[1], 'split migration results should not depend on outcome ordering')
	})

	test('child REP supply equals aggregate migrated balances and stays within its theoretical maximum', async () => {
		const zoltar = getZoltarAddress()
		const secondMigrator = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		await approveToken(secondMigrator, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('child REP aggregate supply coherence')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(questionData, outcomes))

		const firstMigrationCredit = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		const secondMigrationCredit = 7n * 10n ** 18n
		await addRepToMigrationBalance(secondMigrator, GENESIS_UNIVERSE, secondMigrationCredit)
		strictEqualTypeSafe(await getMigrationRepBalanceAttoRep(secondMigrator, GENESIS_UNIVERSE, secondMigrator.account.address), secondMigrationCredit, 'the second migrator should receive exactly the REP it contributes')

		const childOutcome = 1n
		const firstMint = firstMigrationCredit / 3n
		await splitMigrationRep(client, GENESIS_UNIVERSE, firstMint, [childOutcome])
		await splitMigrationRep(secondMigrator, GENESIS_UNIVERSE, secondMigrationCredit, [childOutcome])

		const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, childOutcome)
		const childRepToken = getRepTokenAddress(childUniverseId)
		const firstChildBalance = await getERC20Balance(client, childRepToken, client.account.address)
		const secondChildBalance = await getERC20Balance(client, childRepToken, secondMigrator.account.address)
		const childTotalSupply = await client.readContract({
			abi: ReputationToken_ReputationToken.abi,
			functionName: 'totalSupply',
			address: childRepToken,
			args: [],
		})
		const childTheoreticalSupply = await getUniverseTheoreticalSupplyAttoRep(client, childUniverseId)

		strictEqualTypeSafe(firstChildBalance, firstMint, 'the first migrator child balance should equal its selected migration amount')
		strictEqualTypeSafe(secondChildBalance, secondMigrationCredit, 'the second migrator child balance should equal its selected migration amount')
		strictEqualTypeSafe(childTotalSupply, firstChildBalance + secondChildBalance, 'child REP total supply should equal the aggregate balances minted into that child')
		assert.ok(childTotalSupply <= childTheoreticalSupply, 'child REP total supply must not exceed the child theoretical maximum')
		strictEqualTypeSafe(await getTotalTheoreticalSupply(client, childRepToken), childTheoreticalSupply, 'the REP token and universe should expose the same theoretical supply')

		// Burning child REP must not reopen already-spent parent migration credit.
		const burned = firstMint / 2n
		await writeContractAndWait(client, () => client.writeContract({ abi: Zoltar_Zoltar.abi, address: zoltar, functionName: 'burnRep', args: [childUniverseId, burned] }))
		await splitMigrationRep(client, GENESIS_UNIVERSE, firstMigrationCredit - firstMint, [childOutcome])
		const finalChildTotalSupply = await client.readContract({
			abi: ReputationToken_ReputationToken.abi,
			functionName: 'totalSupply',
			address: childRepToken,
			args: [],
		})
		strictEqualTypeSafe(finalChildTotalSupply, firstMigrationCredit + secondMigrationCredit - burned, 'later migration should increase supply by exactly the newly minted balance')
		assert.ok(finalChildTotalSupply <= childTheoreticalSupply - burned, 'later migration must preserve the child theoretical maximum')
		strictEqualTypeSafe(await getUniverseTheoreticalSupplyAttoRep(client, childUniverseId), childTheoreticalSupply - burned, 'minting migration REP must not change the child theoretical maximum')
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, 1n, [childOutcome]), /Cannot migrate more than internal balance/)
	})

	test('ensureChild creates a child universe without requiring migration balance', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('deploy child test')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		// Use a second account that has no migration balance to call ensureChild.
		// This verifies the property createZoltarChildUniverse in the UI relies on:
		// any caller can deploy a child universe regardless of migration balance.
		const deployer = createWriteClient(mockWindow, TEST_ADDRESSES[2])
		const deployerMigrationBalance = await getMigrationRepBalanceAttoRep(deployer, GENESIS_UNIVERSE, deployer.account.address)
		assert.strictEqual(deployerMigrationBalance, 0n, 'deployer should have no migration balance')

		const outcomeIndex = 0n
		await ensureChild(deployer, GENESIS_UNIVERSE, outcomeIndex)

		const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)
		const childRepToken = getRepTokenAddress(childUniverseId)
		assert.ok(await contractExists(deployer, childRepToken), 'child universe rep token should be deployed after ensureChild')

		const childUniverseData = await getUniverseData(deployer, childUniverseId)
		assert.strictEqual(childUniverseData.forkingOutcomeIndex, outcomeIndex, 'child universe should record the correct outcome index')
		assert.strictEqual(childUniverseData.parentUniverseId, GENESIS_UNIVERSE, 'child universe should point back to the parent')
		assert.strictEqual(childUniverseData.forkQuestionId, 0n, 'an unforked child has no fork question of its own')
		assert.strictEqual((await getUniverseData(deployer, GENESIS_UNIVERSE)).forkQuestionId, questionId, 'the question that created the child stays on the parent')
	})

	test('child REP names follow successful global deployment order without affecting predicted addresses', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		const questionData = makeQuestion('ordered child REP metadata')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(questionData, outcomes))

		const firstUniverseId = getChildUniverseId(GENESIS_UNIVERSE, 1n)
		const secondUniverseId = getChildUniverseId(GENESIS_UNIVERSE, 2n)
		const firstPredictedAddress = getRepTokenAddress(firstUniverseId)
		const secondPredictedAddress = getRepTokenAddress(secondUniverseId)
		const firstDeploymentHash = await ensureChild(client, GENESIS_UNIVERSE, 2n)
		const firstDeploymentReceipt = await client.waitForTransactionReceipt({ hash: firstDeploymentHash })
		await ensureChild(client, GENESIS_UNIVERSE, 1n)

		assert.strictEqual(getRepTokenAddress(secondUniverseId), secondPredictedAddress)
		assert.strictEqual(getRepTokenAddress(firstUniverseId), firstPredictedAddress)
		const readMetadata = async (token: Address) =>
			await Promise.all([
				client.readContract({ abi: ReputationToken_ReputationToken.abi, address: token, functionName: 'name' }),
				client.readContract({ abi: ReputationToken_ReputationToken.abi, address: token, functionName: 'symbol' }),
				client.readContract({ abi: ReputationToken_ReputationToken.abi, address: token, functionName: 'repNumber' }),
				client.readContract({ abi: ReputationToken_ReputationToken.abi, address: token, functionName: 'universeId' }),
			])
		assert.deepStrictEqual(await readMetadata(secondPredictedAddress), ['Augur Reputation 1', 'REP1', 1n, secondUniverseId])
		assert.deepStrictEqual(await readMetadata(firstPredictedAddress), ['Augur Reputation 2', 'REP2', 2n, firstUniverseId])
		const zoltarInitialization = firstDeploymentReceipt.logs
			.filter(log => log.address.toLowerCase() === zoltar.toLowerCase())
			.map(log => decodeEventLog({ abi: Zoltar_Zoltar.abi, data: log.data, topics: log.topics }))
			.find(log => log.eventName === 'DeployChild')
		const tokenInitialization = firstDeploymentReceipt.logs
			.filter(log => log.address.toLowerCase() === secondPredictedAddress.toLowerCase())
			.map(log => decodeEventLog({ abi: ReputationToken_ReputationToken.abi, data: log.data, topics: log.topics }))
			.find(log => log.eventName === 'ReputationTokenInitialized')
		if (zoltarInitialization === undefined || tokenInitialization === undefined) throw new Error('Child REP initialization events missing')
		assert.deepStrictEqual([zoltarInitialization.args.childUniverseId, zoltarInitialization.args.childReputationToken], [secondUniverseId, secondPredictedAddress])
		assert.deepStrictEqual([tokenInitialization.args.universeId, tokenInitialization.args.repNumber, tokenInitialization.args.name, tokenInitialization.args.symbol], [secondUniverseId, 1n, 'Augur Reputation 1', 'REP1'])
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: addressString(GENESIS_REPUTATION_TOKEN), functionName: 'name' }), 'Reputation')
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: addressString(GENESIS_REPUTATION_TOKEN), functionName: 'symbol' }), 'REP')
	})

	test('child REP uses its initialized name in the EIP-712 domain and keeps theoretical supply in slot 5', async () => {
		const zoltar = getAddress(getZoltarAddress())
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		const questionData = { title: 'child REP domain', description: '', startTime: 0n, endTime: 0n, numTicks: 0n, displayValueMin: 0n, displayValueMax: 0n, answerUnit: '' }
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(questionData, outcomes))
		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		await splitMigrationRep(client, GENESIS_UNIVERSE, 1n, [1n])
		const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, 1n)
		const childToken = getRepTokenAddress(childUniverseId)
		const childSupply = await getTotalTheoreticalSupply(client, childToken)
		const rawSlot = await mockWindow.request({ method: 'eth_getStorageAt', params: [childToken, formatStorageSlot(REPUTATION_TOKEN_THEORETICAL_SUPPLY_SLOT), 'latest'] })
		if (typeof rawSlot !== 'string' || !isHex(rawSlot)) throw new Error('Child REP theoretical supply slot missing')
		assert.strictEqual(BigInt(rawSlot), childSupply, 'child theoretical supply must remain in storage slot 5')

		const spender = addressString(TEST_ADDRESSES[2])
		const accounts = await mockWindow.request({ method: 'eth_accounts' })
		if (!Array.isArray(accounts) || typeof accounts[0] !== 'string') throw new Error('Anvil signer missing')
		const owner = getAddress(accounts[0])
		await writeContractAndWait(client, () => client.writeContract({ abi: ReputationToken_ReputationToken.abi, address: childToken, functionName: 'transfer', args: [owner, 1n] }))
		const signature = await signPermit(mockWindow, owner, childToken, 'Augur Reputation 1', spender, 1n, 0n, 9_000_000_000n)
		await writeContractAndWait(client, () => client.writeContract({ abi: ReputationToken_ReputationToken.abi, address: childToken, functionName: 'permit', args: [owner, spender, 1n, 9_000_000_000n, signature.v, signature.r, signature.s] }))
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: childToken, functionName: 'allowance', args: [owner, spender] }), 1n)
	})

	test('failed and duplicate child deployments do not consume REP numbers', async () => {
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		const questionData = makeQuestion('failed child numbering')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, getQuestionId(questionData, outcomes))
		await assert.rejects(ensureChild(client, GENESIS_UNIVERSE, 3n), /Malformed outcome index/)
		assert.strictEqual(await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'childReputationTokenCount' }), 0n)
		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		assert.strictEqual(await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'childReputationTokenCount' }), 1n)
	})

	test('nested children share the global REP sequence and child REP forks with zero allowance', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		const createEndedBinaryQuestion = async (title: string) => {
			const questionData = { title, description: '', startTime: 0n, endTime: 0n, numTicks: 0n, displayValueMin: 0n, displayValueMax: 0n, answerUnit: '' }
			const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
			await createQuestion(client, questionData, outcomes)
			return getQuestionId(questionData, outcomes)
		}
		await forkUniverse(client, GENESIS_UNIVERSE, await createEndedBinaryQuestion('parent fork for nested REP'))
		const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, 1n)
		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		const childRep = getRepTokenAddress(childUniverseId)
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: childRep, functionName: 'zoltar' }), zoltar, 'child REP should expose its immutable Zoltar owner')
		const childForkThreshold = (await getUniverseTheoreticalSupplyAttoRep(client, childUniverseId)) / DEFAULT_PROTOCOL_CONFIG.forkThresholdDivisor
		const prepared = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		const childRepRequired = childForkThreshold + 1n
		if (prepared < childRepRequired) await addRepToMigrationBalance(client, GENESIS_UNIVERSE, childRepRequired - prepared)
		await splitMigrationRep(client, GENESIS_UNIVERSE, childRepRequired, [1n])
		const childForkQuestionId = await createEndedBinaryQuestion('nested fork for global REP numbering')
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: childRep, functionName: 'allowance', args: [client.account.address, zoltar] }), 0n)
		// A deployed child can fork as soon as its parent has forked; Zoltar imposes no parent cooldown.
		const parentFork = await getUniverseData(client, GENESIS_UNIVERSE)
		await forkUniverse(client, childUniverseId, childForkQuestionId)
		const childFork = await getUniverseData(client, childUniverseId)
		assert.ok(childFork.forkTime > 0n, 'the child should fork immediately')
		assert.ok(childFork.forkTime < parentFork.forkTime + DAY, 'the child fork should not wait for any parent response period')
		await assert.rejects(forkUniverse(client, childUniverseId, childForkQuestionId), /Universe already forked/)
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: childRep, functionName: 'allowance', args: [client.account.address, zoltar] }), 0n, 'all rejected child permit calls must preserve zero allowance')
		await addRepToMigrationBalance(client, childUniverseId, 1n)
		const nestedUniverseId = getChildUniverseId(childUniverseId, 2n)
		await ensureChild(client, childUniverseId, 2n)
		const nestedRep = getRepTokenAddress(nestedUniverseId)
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: childRep, functionName: 'symbol' }), 'REP1')
		assert.strictEqual(await client.readContract({ abi: ReputationToken_ReputationToken.abi, address: nestedRep, functionName: 'symbol' }), 'REP2')
	})

	test('ensureChild rejects malformed child universe outcomes', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('malformed child deploy test')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		const malformedOutcomeIndex = 3n
		const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, malformedOutcomeIndex)
		const childRepToken = getRepTokenAddress(childUniverseId)
		await assert.rejects(ensureChild(client, GENESIS_UNIVERSE, malformedOutcomeIndex), /Malformed outcome index for the universe fork question/)
		assert.ok(!(await contractExists(client, childRepToken)), 'malformed child universe rep token should not be deployed')

		const migrationBalance = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, migrationBalance, [malformedOutcomeIndex]), /Malformed outcome index for the universe fork question/)
	})

	test('child universe ids remain deterministic and scalar malformed answers never deploy', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const scalarQuestionData = {
			title: 'scalar child universe determinism',
			description: '',
			startTime: 0n,
			endTime: 0n,
			numTicks: 10n,
			displayValueMin: 0n,
			displayValueMax: 10n,
			answerUnit: 'km',
		}
		await createQuestion(client, scalarQuestionData, [])
		const scalarQuestionId = getQuestionId(scalarQuestionData, [])

		await forkUniverse(client, GENESIS_UNIVERSE, scalarQuestionId)
		const validScalarOutcomeIndexes = [getScalarOutcomeIndex(scalarQuestionData, 0n), getScalarOutcomeIndex(scalarQuestionData, 5n), getScalarOutcomeIndex(scalarQuestionData, 10n)]
		const childUniverseIds = validScalarOutcomeIndexes.map(outcomeIndex => getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex))
		const repeatedChildUniverseIds = validScalarOutcomeIndexes.map(outcomeIndex => getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex))
		let firstChildSupply: bigint | undefined

		assert.deepStrictEqual(repeatedChildUniverseIds, childUniverseIds, 'child universe ids should be deterministic for each scalar answer')
		strictEqualTypeSafe(new Set(childUniverseIds).size, childUniverseIds.length, 'each scalar child universe id should map to exactly one outcome index')

		for (const outcomeIndex of validScalarOutcomeIndexes) {
			const childUniverseId = getChildUniverseId(GENESIS_UNIVERSE, outcomeIndex)
			const childRepToken = getRepTokenAddress(childUniverseId)
			const deployChildHash = await ensureChild(client, GENESIS_UNIVERSE, outcomeIndex)
			const deployChildReceipt = await client.waitForTransactionReceipt({ hash: deployChildHash })
			const childUniverseData = await getUniverseData(client, childUniverseId)
			const childSupply = await getTotalTheoreticalSupply(client, childRepToken)
			const deployChildLog = deployChildReceipt.logs
				.filter(log => log.address.toLowerCase() === getZoltarAddress().toLowerCase())
				.map(log =>
					decodeEventLog({
						abi: Zoltar_Zoltar.abi,
						data: log.data,
						topics: log.topics,
					}),
				)
				.find(log => log.eventName === 'DeployChild')
			const theoreticalSupplyLog = deployChildReceipt.logs
				.filter(log => log.address.toLowerCase() === childRepToken.toLowerCase())
				.map(log =>
					decodeEventLog({
						abi: ReputationToken_ReputationToken.abi,
						data: log.data,
						topics: log.topics,
					}),
				)
				.find(log => log.eventName === 'ReputationTokenInitialized')
			if (deployChildLog === undefined) throw new Error('missing DeployChild log')
			if (theoreticalSupplyLog === undefined) throw new Error('missing ReputationTokenInitialized log')

			strictEqualTypeSafe(childUniverseData.parentUniverseId, GENESIS_UNIVERSE, 'child universe should point back to the parent universe')
			strictEqualTypeSafe(childUniverseData.forkingOutcomeIndex, outcomeIndex, 'child universe should store the exact scalar answer index')
			assert.ok(childSupply > 0n, 'child theoretical supply should remain positive')
			assert.strictEqual(deployChildLog.args.deployer, client.account.address, 'DeployChild should identify the deployer')
			assert.strictEqual(deployChildLog.args.universeId, GENESIS_UNIVERSE, 'DeployChild should identify the parent universe')
			assert.strictEqual(deployChildLog.args.outcomeIndex, outcomeIndex, 'DeployChild should identify the outcome')
			assert.strictEqual(deployChildLog.args.childUniverseId, childUniverseId, 'DeployChild should identify the child universe')
			assert.strictEqual(deployChildLog.args.childReputationToken, childRepToken, 'DeployChild should identify the child REP token')
			assert.strictEqual(deployChildLog.args.childUniverseTheoreticalSupplyAttoRep, childSupply, 'DeployChild should expose the child theoretical supply')
			assert.strictEqual(theoreticalSupplyLog.args.totalTheoreticalSupplyAttoRep, childSupply, 'ReputationTokenInitialized should expose the stored child token supply')
			if (firstChildSupply === undefined) {
				firstChildSupply = childSupply
			} else {
				strictEqualTypeSafe(childSupply, firstChildSupply, 'scalar child theoretical supply should be stable across valid outcomes')
			}
		}

		const malformedScalarOutcomeIndex = 11n
		const malformedChildUniverseId = getChildUniverseId(GENESIS_UNIVERSE, malformedScalarOutcomeIndex)
		await assert.rejects(ensureChild(client, GENESIS_UNIVERSE, malformedScalarOutcomeIndex), /Malformed outcome index for the universe fork question/)
		assert.ok(!(await contractExists(client, getRepTokenAddress(malformedChildUniverseId))), 'malformed scalar child universe should not be deployed')

		const canonicalScalarOutcomeIndex = getScalarOutcomeIndex(scalarQuestionData, 5n)
		const aliasedScalarOutcomeIndex = withScalarReservedBits(canonicalScalarOutcomeIndex, 0x4567n)
		const aliasedChildUniverseId = getChildUniverseId(GENESIS_UNIVERSE, aliasedScalarOutcomeIndex)
		assert.ok(aliasedChildUniverseId !== getChildUniverseId(GENESIS_UNIVERSE, canonicalScalarOutcomeIndex), 'reserved-bit alias should still hash to a distinct child id before validation')
		await assert.rejects(ensureChild(client, GENESIS_UNIVERSE, aliasedScalarOutcomeIndex), /Malformed outcome index for the universe fork question/)
		assert.ok(!(await contractExists(client, getRepTokenAddress(aliasedChildUniverseId))), 'reserved-bit scalar alias should not deploy a child universe')

		const migrationBalance = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, migrationBalance, [aliasedScalarOutcomeIndex]), /Malformed outcome index for the universe fork question/)
	})

	test('getDeployedChildUniverses pages deployed child universes', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('paged child universes')
		const outcomes = sortStringArrayByKeccak(['Outcome 1', 'Outcome 2', 'Outcome 3', 'Outcome 4'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		await forkUniverse(client, GENESIS_UNIVERSE, questionId)
		const balance = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)
		await splitMigrationRep(client, GENESIS_UNIVERSE, balance, [0, 1, 3])

		const firstPage = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'getDeployedChildUniverses',
			address: getZoltarAddress(),
			args: [GENESIS_UNIVERSE, 0n, 2n],
		})
		const secondPage = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'getDeployedChildUniverses',
			address: getZoltarAddress(),
			args: [GENESIS_UNIVERSE, 2n, 2n],
		})
		const maxCountPage = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'getDeployedChildUniverses',
			address: getZoltarAddress(),
			args: [GENESIS_UNIVERSE, 1n, MAX_UINT256],
		})
		const emptyPage = await client.readContract({
			abi: Zoltar_Zoltar.abi,
			functionName: 'getDeployedChildUniverses',
			address: getZoltarAddress(),
			args: [GENESIS_UNIVERSE, 4n, 2n],
		})

		assert.deepStrictEqual(firstPage[0], [0n, 1n], 'first page should include the first two child outcomes')
		assert.deepStrictEqual(firstPage[1], [getChildUniverseId(GENESIS_UNIVERSE, 0), getChildUniverseId(GENESIS_UNIVERSE, 1)], 'first page child ids should match deployed children')
		assert.deepStrictEqual(
			firstPage[2].map((child: { parentUniverseId: bigint }) => child.parentUniverseId),
			[GENESIS_UNIVERSE, GENESIS_UNIVERSE],
			'first page child universes should point back to genesis',
		)

		assert.deepStrictEqual(secondPage[0], [3n], 'second page should include the remaining child outcome')
		assert.deepStrictEqual(secondPage[1], [getChildUniverseId(GENESIS_UNIVERSE, 3)], 'second page child id should match the deployed child')
		assert.strictEqual(secondPage[2][0]?.forkingOutcomeIndex, 3n, 'second page child universe should retain the outcome index')

		assert.deepStrictEqual(maxCountPage[0], [1n, 3n], 'max-count paging should clamp to the remaining child outcomes')
		assert.deepStrictEqual(maxCountPage[1], [getChildUniverseId(GENESIS_UNIVERSE, 1), getChildUniverseId(GENESIS_UNIVERSE, 3)], 'max-count paging should return matching child ids')
		assert.deepStrictEqual(
			maxCountPage[2].map((child: { parentUniverseId: bigint }) => child.parentUniverseId),
			[GENESIS_UNIVERSE, GENESIS_UNIVERSE],
			'max-count child universes should point back to genesis',
		)

		assert.deepStrictEqual(emptyPage[0], [], 'out of range paging should return no outcome indexes')
		assert.deepStrictEqual(emptyPage[1], [], 'out of range paging should return no child universe ids')
		assert.deepStrictEqual(emptyPage[2], [], 'out of range paging should return no child universes')
	})

	test('all child universes from a single fork inherit the same theoretical supply regardless of deployment order', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('supply symmetry')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		await forkUniverse(client, GENESIS_UNIVERSE, questionId)
		await ensureChild(client, GENESIS_UNIVERSE, 0n)
		const earlyChildSupply = await getTotalTheoreticalSupply(client, getRepTokenAddress(getChildUniverseId(GENESIS_UNIVERSE, 0)))

		const remainingRepBalance = await getERC20Balance(client, getRepTokenAddress(GENESIS_UNIVERSE), client.account.address)
		const additionalMigrationAmount = remainingRepBalance / 10n
		await addRepToMigrationBalance(client, GENESIS_UNIVERSE, additionalMigrationAmount)

		await ensureChild(client, GENESIS_UNIVERSE, 1n)
		const lateChildSupply = await getTotalTheoreticalSupply(client, getRepTokenAddress(getChildUniverseId(GENESIS_UNIVERSE, 1)))

		assert.ok(earlyChildSupply > 0n, 'early child supply should remain positive')
		assert.ok(lateChildSupply > 0n, 'late child supply should remain positive')
		assert.strictEqual(lateChildSupply, earlyChildSupply, 'child universes from the same fork should share the same theoretical supply snapshot')
	})
	test('#1353, #1464: genesis tracks external supply until the first fork and then fixes child caps', async () => {
		const initial = await getUniverseTheoreticalSupplyAttoRep(client, 0n)
		const externalSupply = initial - 1_000n
		await overrideGenesisTheoreticalSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), externalSupply)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), externalSupply)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), getZoltarAddress())
		await writeContractAndWait(client, () => client.writeContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'burnRep', args: [0n, 10n] }))
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), externalSupply - 10n)
		await overrideGenesisTheoreticalSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), externalSupply + 500n)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), externalSupply + 490n)
		const question = makeQuestion('live genesis supply, fixed child cap')
		await createQuestion(client, question, ['Yes', 'No'])
		await forkUniverse(client, 0n, getQuestionId(question, ['Yes', 'No']))
		await ensureChild(client, 0n, 0n)
		const cap = await getUniverseTheoreticalSupplyAttoRep(client, getChildUniverseId(0n, 0n))
		const frozen = await getUniverseTheoreticalSupplyAttoRep(client, 0n)
		await overrideGenesisTheoreticalSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), initial)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), frozen)
		await ensureChild(client, 0n, 1n)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, getChildUniverseId(0n, 1n)), cap)
	})

	test('genesis cumulative burns span the fork without changing child initialization supply', async () => {
		const genesisRep = addressString(GENESIS_REPUTATION_TOKEN)
		await approveToken(client, genesisRep, getZoltarAddress())
		const burn = async (amount: bigint) => await writeContractAndWait(client, () => client.writeContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'burnRep', args: [0n, amount] }))
		await overrideGenesisTheoreticalSupply(mockWindow, client, genesisRep, 10_000n)
		await burn(100n)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), 9_900n)
		await overrideGenesisTheoreticalSupply(mockWindow, client, genesisRep, 12_000n)
		const supplyBeforeFork = 11_900n
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), supplyBeforeFork)
		const threshold = await getZoltarForkThreshold(client, 0n)
		const haircut = threshold / (await getZoltarForkBurnDivisor(client))
		const question = makeQuestion('cumulative burns across genesis fork')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, question, outcomes)
		await forkUniverse(client, 0n, getQuestionId(question, outcomes))
		const remainingParentSupply = supplyBeforeFork - threshold
		const childInitialSupply = supplyBeforeFork - haircut
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), remainingParentSupply)
		await ensureChild(client, 0n, 0n)
		const earlyChild = getChildUniverseId(0n, 0n)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, earlyChild), childInitialSupply)
		await overrideGenesisTheoreticalSupply(mockWindow, client, genesisRep, 1n)
		await burn(30n)
		await addRepToMigrationBalance(client, 0n, 50n)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), remainingParentSupply - 80n)
		assert.strictEqual(await getMigrationRepBalanceAttoRep(client, 0n, client.account.address), threshold - haircut + 50n)
		await ensureChild(client, 0n, 1n)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, earlyChild), childInitialSupply)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, getChildUniverseId(0n, 1n)), childInitialSupply)
		await splitMigrationRep(client, 0n, 50n, [0n, 1n])
		assert.strictEqual(await getTotalTheoreticalSupply(client, getRepTokenAddress(earlyChild)), childInitialSupply)
		assert.strictEqual(await getUniverseTheoreticalSupplyAttoRep(client, 0n), remainingParentSupply - 80n)
	})

	test('genesis fork thresholds decrease after REP is burned into migration balances', async () => {
		const zoltar = getZoltarAddress()
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const questionData = makeQuestion('genesis threshold accounting')
		const outcomes = sortStringArrayByKeccak(['Yes', 'No'])
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		const initialThreshold = await getZoltarForkThreshold(client, GENESIS_UNIVERSE)
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		const thresholdAfterFork = await getZoltarForkThreshold(client, GENESIS_UNIVERSE)
		assert.ok(thresholdAfterFork < initialThreshold, 'fork threshold should decrease after the initial fork burn')

		const remainingRepBalance = await getERC20Balance(client, getRepTokenAddress(GENESIS_UNIVERSE), client.account.address)
		const additionalMigrationAmount = remainingRepBalance / 10n
		await addRepToMigrationBalance(client, GENESIS_UNIVERSE, additionalMigrationAmount)

		const thresholdAfterAdditionalMigration = await getZoltarForkThreshold(client, GENESIS_UNIVERSE)
		assert.ok(thresholdAfterAdditionalMigration < thresholdAfterFork, 'fork threshold should keep decreasing as more genesis REP is burned into migration balance')
	})

	test('scalar slider values match the contract', async () => {
		const questionData = {
			title: 'scalar slider preview',
			description: '',
			startTime: 0n,
			endTime: 0n,
			numTicks: 1000n,
			displayValueMin: -500n * 10n ** 18n,
			displayValueMax: 500n * 10n ** 18n,
			answerUnit: 'km',
		}
		await createQuestion(client, questionData, [])
		const questionId = getQuestionId(questionData, [])

		for (const tickIndex of [0n, 250n, 500n, 750n, 1000n]) {
			const outcomeIndex = getScalarOutcomeIndex(questionData, tickIndex)
			const helperLabel = formatScalarOutcomeLabel(questionData, tickIndex)
			const contractLabel = await getAnswerOptionName(client, questionId, outcomeIndex)
			assert.strictEqual(helperLabel, contractLabel, `tick ${tickIndex.toString()} should match the contract`)
		}

		const unevenQuestionData = {
			title: 'scalar uneven preview',
			description: '',
			startTime: 0n,
			endTime: 0n,
			numTicks: 3n,
			displayValueMin: 0n,
			displayValueMax: 10n * 10n ** 18n,
			answerUnit: 'km',
		}
		await createQuestion(client, unevenQuestionData, [])
		const unevenQuestionId = getQuestionId(unevenQuestionData, [])

		for (const tickIndex of [0n, 1n, 2n, 3n]) {
			const outcomeIndex = getScalarOutcomeIndex(unevenQuestionData, tickIndex)
			const helperLabel = formatScalarOutcomeLabel(unevenQuestionData, tickIndex)
			const contractLabel = await getAnswerOptionName(client, unevenQuestionId, outcomeIndex)
			assert.strictEqual(helperLabel, contractLabel, `uneven tick ${tickIndex.toString()} should match the contract`)
		}
		assert.strictEqual(formatScalarOutcomeLabel(unevenQuestionData, 3n), '10 km', 'the max tick should now hit the exact maximum value')
	})

	test('forkUniverse fails for non-existent question', async () => {
		const client2 = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const zoltar = getZoltarAddress()
		await approveToken(client2, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		const nonExistentQuestionId = 0xffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffn

		await assert.rejects(forkUniverse(client, GENESIS_UNIVERSE, nonExistentQuestionId), /Question does not exist/)
	})

	test('forkUniverse rejects before question end and succeeds at and after equality', async () => {
		const client2 = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const zoltar = getZoltarAddress()
		await approveToken(client2, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		// Get current time and create a question that ends in the future
		const currentTime = await mockWindow.getTime()
		const futureEndTime = currentTime + 1000n

		const questionData = makeQuestion('future question', futureEndTime)
		const outcomes = ['Yes', 'No']
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		let boundarySnapshot = await mockWindow.anvilSnapshot()
		await mockWindow.setTime(futureEndTime - 2n)
		await assert.rejects(forkUniverse(client, GENESIS_UNIVERSE, questionId), /Question has not ended, so it cannot force a fork yet/)

		await mockWindow.anvilRevert(boundarySnapshot)
		boundarySnapshot = await mockWindow.anvilSnapshot()
		await mockWindow.setTime(futureEndTime - 1n)
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		await mockWindow.anvilRevert(boundarySnapshot)
		await mockWindow.setTime(futureEndTime)
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)
	})

	test('forkUniverse succeeds when question has ended', async () => {
		const client2 = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const zoltar = getZoltarAddress()
		await approveToken(client2, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		// Create a question that ends in the future, then advance time past its end.
		const currentTime = await mockWindow.getTime()
		const futureEndTime = currentTime + 1000n

		const questionData = makeQuestion('past question', futureEndTime)
		const outcomes = ['Yes', 'No']
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)
		await mockWindow.advanceTime(2000n)

		// Fork should succeed
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		// Verify fork succeeded
		const universeData = await getUniverseData(client, GENESIS_UNIVERSE)
		assert.ok(universeData.forkTime > 0n, 'Universe should be forked')
		assert.strictEqual(universeData.forkQuestionId, questionId, 'Fork questionId mismatch')
	})

	test('splitMigrationRep fails for malformed outcome index', async () => {
		const client2 = createWriteClient(mockWindow, TEST_ADDRESSES[1])
		const zoltar = getZoltarAddress()
		await approveToken(client2, addressString(GENESIS_REPUTATION_TOKEN), zoltar)
		await approveToken(client, addressString(GENESIS_REPUTATION_TOKEN), zoltar)

		// Create a question with 4 outcomes
		const questionData = makeQuestion('test malformed outcome')
		const outcomes = ['Yes', 'No']
		await createQuestion(client, questionData, outcomes)
		const questionId = getQuestionId(questionData, outcomes)

		// Fork the universe
		await forkUniverse(client, GENESIS_UNIVERSE, questionId)

		// Get the balance available for migration
		const balance = await getMigrationRepBalanceAttoRep(client, GENESIS_UNIVERSE, client.account.address)

		// Try to migrate with a malformed outcome index (5 is > 4 outcomes)
		const malformedOutcomeIndex = 5n
		await assert.rejects(splitMigrationRep(client, GENESIS_UNIVERSE, balance, [malformedOutcomeIndex]), /Malformed outcome index for the universe fork question/)
	})
	test('fork and nondecision thresholds have exact supply steps with independent one-less witnesses', async () => {
		const d = await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'forkThresholdDivisor' })
		const last = 2n ** 67n - 1n
		for (const s of new Set([0n, 1n, d - 1n, d, d + 1n, 2n * d - 1n, 2n * d, 2n * d + 1n, 5n * d - 1n, 5n * d, 5n * d + 1n, last])) {
			await overrideGenesisTheoreticalSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), s)
			expect(await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getUniverseTheoreticalSupplyAttoRep', args: [0n] })).toBe(s)
			const fork = await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getForkThresholdAttoRep', args: [0n] }),
				threshold = await getZoltarNonDecisionThreshold(client, 0n)
			expect(fork).toBe((s + d - 1n) / d)
			expect(threshold).toBe((s + 2n * d - 1n) / (2n * d))
			for (const [bound, div, read] of [
				[fork, d, async () => await client.readContract({ abi: Zoltar_Zoltar.abi, address: getZoltarAddress(), functionName: 'getForkThresholdAttoRep', args: [0n] })],
				[threshold, 2n * d, async () => await getZoltarNonDecisionThreshold(client, 0n)],
			] as const) {
				if (s === 0n) continue
				const delta = ((s - 1n) % div) + 1n
				for (const reduction of [delta - 1n, delta]) {
					await overrideGenesisTheoreticalSupply(mockWindow, client, addressString(GENESIS_REPUTATION_TOKEN), s - reduction)
					expect(await read()).toBe(reduction === delta ? bound - 1n : bound)
				}
			}
		}
	})
})
