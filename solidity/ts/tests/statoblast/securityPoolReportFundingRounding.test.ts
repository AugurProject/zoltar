import { expect, test } from 'bun:test'
import { decodeEventLog, encodeFunctionData, parseAbiItem, toEventSelector } from '@zoltar/core-shared/evm/ethereum'
import { statoblast_oracle_SharedPoolPriceFeed_SharedPoolPriceFeed as feedArtifact, ReputationToken_ReputationToken as repArtifact, statoblast_securityPool_capital_SecurityPoolCapitalLedger_SecurityPoolCapitalLedger as capitalArtifact } from '../../types/contractArtifact'
import { writeContractAndWait } from '../../testSupport/simulator/utils/clients'
import { fundCoordinatorInitialReport, getRequestPriceCostAttoEth } from '../../testSupport/simulator/utils/contracts/statoblast'
import { unit, useSecurityPoolFixture } from './securityPoolFixture'

const fixture = useSecurityPoolFixture()
const transfer = parseAbiItem('event Transfer(address indexed from, address indexed to, uint256 value)')
const transferTopic = toEventSelector(transfer)

test.each(['plain', 'operations'] as const)('INV-48 %s request transfers rounded REP for supplied collateral above minimum', async route => {
	await fixture.prepare()
	const sponsor = fixture.owner()
	const address = fixture.poolFor(fixture.base.questionId).priceFeed
	const feed = { abi: feedArtifact.abi, address }
	const price = unit + 1n
	const minimum = await sponsor.readContract({ ...feed, functionName: 'minimumToken1ReportAttoEthForPrice', args: [price] })
	// Ensure positive headroom and choose a supplied amount with nonzero remainder.
	const supplied = (minimum / unit + 1n) * unit + 1n
	const expectedRep = (supplied * price + unit - 1n) / unit
	expect(expectedRep).toBeGreaterThan((minimum * price + unit - 1n) / unit)
	expect((supplied * price) % unit).toBe(1n)
	await fundCoordinatorInitialReport(sponsor, address, price, supplied)

	const bounty = 3n * (await getRequestPriceCostAttoEth(sponsor, address))
	const deadline = (await sponsor.getBlock()).timestamp + 5_000n
	const batch = {
		gasLimit: 600_000,
		minimumPrice: unit,
		maximumPrice: 2n * unit,
		deadline: Number(deadline),
		operations: [{ gasLimit: 500_000, data: encodeFunctionData({ abi: capitalArtifact.abi, functionName: 'setHealthTarget', args: [15_000n] }) }],
	}
	const hash = await writeContractAndWait(sponsor, () =>
		route === 'plain' ? sponsor.writeContract({ ...feed, functionName: 'requestSecurityPoolPrice', args: [price, supplied, bounty], value: bounty }) : sponsor.writeContract({ ...feed, functionName: 'requestSecurityPoolPriceWithOperations', args: [price, supplied, bounty, batch], value: bounty }),
	)
	const receipt = await sponsor.getTransactionReceipt({ hash })
	expect(receipt.status).toBe('success')

	const report = await sponsor.readContract({ ...feed, functionName: 'pendingReportId' })
	const [recordedSponsor] = await sponsor.readContract({ ...feed, functionName: 'reportCandidates', args: [report] })
	expect(recordedSponsor).toBe(sponsor.account.address)
	const rep = await sponsor.readContract({ ...feed, functionName: 'reputationToken' })
	const transfers = receipt.logs
		.filter(log => log.address.toLowerCase() === rep.toLowerCase() && log.topics[0] === transferTopic)
		.flatMap(log => {
			const event = decodeEventLog({ abi: repArtifact.abi, data: log.data, topics: log.topics })
			return event.eventName === 'Transfer' && event.args.from === sponsor.account.address ? [event.args] : []
		})
	// The feed passes the sponsor's REP straight through to OpenOracle within the request.
	expect(transfers.map(transfer => ({ ...transfer, to: transfer.to.toLowerCase() }))).toEqual([{ from: sponsor.account.address, to: feed.address.toLowerCase(), value: expectedRep }])
})
