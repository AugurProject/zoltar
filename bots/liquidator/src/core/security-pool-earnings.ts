import type { OperatorSettings } from '#config/settings'
import type { SecurityPoolObservation } from '#monitoring/security-pool-monitor'

/** Earnings are collateral only, so their value needs no REP price. */
export function securityPoolEarningsCoverGas(observation: SecurityPoolObservation, settings: OperatorSettings) {
	const { snapshot } = observation
	return observation.selected && observation.approvedUniverse && snapshot.accruedFeesAttoEth >= settings.strategy.maximumGasCostAttoEth + settings.securityPoolPolicy.minimumNetRewardAttoEth && observation.walletAttoEth >= settings.strategy.maximumGasCostAttoEth + settings.securityPoolPolicy.walletReserveAttoEth
}
