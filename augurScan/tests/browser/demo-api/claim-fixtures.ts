export const createDemoClaimFixtures = (claimState: string | null) => {
	const claimPosition = {
		depositor: '0xc9b36e44643fc5d882654ffd9791ae7171b0e9db',
		outcome: '1',
		origin_game: '0x7777777777777777777777777777777777777777',
		deposit_index: '4',
		deposit_id: String((0x7777777777777777777777777777777777777777n << 96n) | (1n << 88n) | 4n),
		kind: 'inherited',
		status: claimState === 'pending' ? 'pending' : 'claimable',
		principal_atto_rep: '2000000000000000000',
		source_principal_atto_rep: '2000000000000000000',
		retained_principal_atto_rep: '2000000000000000000',
		reward_amount_atto_rep: '1200000000000000000',
		reward_cumulative_atto_rep: '5000000000000000000',
		...(claimState === 'pending' ? {} : { payout_atto_rep: '1440000000000000000', burn_atto_rep: '160000000000000000' }),
		claim: { originGame: '0x7777777777777777777777777777777777777777', depositIndex: '4' },
	}
	const claimEvidence = claimState === 'unavailable' ? { status: 'unavailable', reason: 'Historical claim state is unavailable on this provider' } : { status: 'available', positions: [claimPosition], truncated: false }
	return { claimPosition, claimEvidence }
}
