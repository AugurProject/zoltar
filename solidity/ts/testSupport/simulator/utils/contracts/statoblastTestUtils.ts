import { zeroAddress, type Address } from '@zoltar/core-shared/evm/ethereum'
import type { AnvilWindowEthereum } from '../../AnvilWindowEthereum'
import type { WriteClient } from '../clients'
import assert from '../assert'
import { getIsPriceValid, getLastPrice, getOpenOracleReportMeta, getOpenOracleReportStatus, getPendingReportId, getRequestPriceCostAttoEth, openOracleSettle, requestPriceWithValue } from './statoblast'
import { statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed } from '../../../../types/contractArtifact'

const PRICE_PRECISION = 10n ** 18n

const handleOracleReporting = async (client: WriteClient, mockWindow: AnvilWindowEthereum, priceFeed: Address, forceRepEthPriceTo: bigint) => {
	const pendingReportId = await getPendingReportId(client, priceFeed)
	if (pendingReportId === 0n) {
		// operation already executed
		return
	}
	assert.ok(pendingReportId > 0, 'Operation is not queued')

	const reportMeta = await getOpenOracleReportMeta(client, pendingReportId)
	const reportStatus = await getOpenOracleReportStatus(client, pendingReportId)
	const expectedAmount1 = reportMeta.exactToken1Report
	const expectedAmount2 = (expectedAmount1 * forceRepEthPriceTo + PRICE_PRECISION - 1n) / PRICE_PRECISION
	const expectedSettledPrice = (expectedAmount2 * PRICE_PRECISION) / expectedAmount1

	assert.strictEqual(reportStatus.currentAmount1, expectedAmount1, 'pending report should preserve the coordinator-selected token1 amount')
	assert.strictEqual(reportStatus.currentAmount2, expectedAmount2, 'pending report should already encode the forced price before settlement')
	assert.notStrictEqual(reportStatus.currentReporter, zeroAddress, 'pending report should already have an initial reporter')
	const [sponsor] = await client.readContract({ abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi, address: priceFeed, functionName: 'reportCandidates', args: [pendingReportId] })
	assert.strictEqual(reportStatus.currentReporter, sponsor, 'pending report should use its sponsor as reporter')
	assert.strictEqual(reportStatus.initialReporter, sponsor, 'pending report should preserve its sponsor as initial reporter')
	assert.ok(reportStatus.reportTimestamp > 0n, 'pending report should already have a report timestamp')

	await mockWindow.advanceTime(BigInt(reportMeta.settlementTime) + 1n)

	await openOracleSettle(client, pendingReportId)
	assert.strictEqual(await getLastPrice(client, priceFeed), expectedSettledPrice, 'settled coordinator price should match the encoded pending report price')
}

export const manipulatePriceOracle = async (client: WriteClient, mockWindow: AnvilWindowEthereum, priceFeed: Address, forceRepEthPriceTo: bigint = PRICE_PRECISION, requestedInitialAttoWeth = 0n) => {
	if (await getIsPriceValid(client, priceFeed)) {
		const target = { abi: statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed.abi, address: priceFeed }
		await mockWindow.setTime((await client.readContract({ ...target, functionName: 'priceValidUntil' })) + 1n)
	}
	const costAttoEth = await getRequestPriceCostAttoEth(client, priceFeed)
	await requestPriceWithValue(client, priceFeed, costAttoEth, forceRepEthPriceTo, requestedInitialAttoWeth)
	await handleOracleReporting(client, mockWindow, priceFeed, forceRepEthPriceTo)
}
