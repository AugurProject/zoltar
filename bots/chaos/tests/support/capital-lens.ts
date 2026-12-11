import { capitalOwnerStateFixture, capitalPoolStateFixture } from '../../../../tooling/testing/capitalLensFixture.js'
import { getAddress } from '@zoltar/core-shared/evm/ethereum'

export function refundCapitalState(functionName: 'poolState' | 'ownerState') {
	const address = (value: number) => getAddress(`0x${value.toString(16).padStart(40, '0')}`)
	const values = {
		securityPool: address(90),
		universeId: 0n,
		commitmentIndex: address(92),
		repToken: address(10),
		securityMultiplierBps: 10000n,
		acceptedPrice: 10n ** 18n,
		conservativePrice: 10n ** 18n,
		liquidationPrice: 10n ** 18n,
		ownerConservativePrice: 10n ** 18n,
		priceValidUntil: 0n,
		isPriceValid: true,
		demandAttoEth: 0n,
		totalFreeAttoRep: 0n,
		totals: [0n, 0n, 0n],
		getForkTime: 0n,
		frozen: false,
		importing: false,
		exported: false,
		ownerAccount: [0n, 0n, 10000n, 0n],
		ownerCollateral: [0n, 0n, 0n],
	}
	return functionName === 'poolState' ? capitalPoolStateFixture(values) : capitalOwnerStateFixture(values)
}
