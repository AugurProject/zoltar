/** `PriceReportRejectionReason` (OraclePriceTypes.sol) text, indexed by the enum value a `PriceReportRejected` event carries. Value 0 means accepted and never appears in that event. */
const priceReportRejectionReasons = ['Accepted', 'Security pool reporting window closed', 'Counter saturated', 'Report uneconomic', 'Report REP inventory budget insufficient', 'Report timestamp not newer', 'Report stale', 'Oracle liquidation price is zero'] as const

/** The text for a `PriceReportRejected.reason` enum value; an unknown value names its number. */
export const priceReportRejectionReason = (reason: number | bigint | string): string => {
	const index = Number(reason)
	return priceReportRejectionReasons[index] ?? `Unknown rejection reason (${String(reason)})`
}
