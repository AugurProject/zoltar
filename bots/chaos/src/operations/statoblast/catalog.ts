import { capitalAction, capitalPolicy, depositCapital } from './capital.ts'
import { initializeChildHistory } from './child-preparation.ts'
import type { OperationDefinition } from '../types.ts'

import { checkpointDefinition, deployPool } from './vaults.ts'

import { completeSetDefinition } from './complete-sets.ts'

import { ledgerEscalationDeposit } from './ledger-escalation-deposits.ts'
import { escalationDeposit } from './deposits.ts'

import { withdrawEscalation } from './reporter-claims.ts'

import { recoverSettledReport, requestOraclePrice } from './oracle.ts'

import { forkDefinition } from './forks.ts'

import { bidInCollateralRepairAuction, claimAuctionBids, finalizeCollateralRepairAuctionRoute, refundLosingAuctionBids, settleAuctionBids, startCollateralRepairAuction } from './auctions.ts'

import { sweepResidualEscalation, withdrawForkedCarry } from './carry.ts'

export const STATOBLAST_OPERATIONS: readonly OperationDefinition[] = [
	initializeChildHistory,
	deployPool,
	checkpointDefinition('collateral'),
	checkpointDefinition('fees'),
	depositCapital,
	capitalPolicy('commitment'),
	capitalPolicy('health'),
	capitalAction('retire'),
	capitalAction('serve-retirement'),
	capitalAction('claim'),
	capitalAction('withdraw'),
	completeSetDefinition('create'),
	completeSetDefinition('redeem'),
	completeSetDefinition('winning'),
	ledgerEscalationDeposit,
	escalationDeposit,
	requestOraclePrice,
	recoverSettledReport,
	forkDefinition('initiate'),
	forkDefinition('create-child'),
	forkDefinition('own-question'),
	startCollateralRepairAuction,
	finalizeCollateralRepairAuctionRoute,
	settleAuctionBids,
	claimAuctionBids,
	bidInCollateralRepairAuction,
	withdrawEscalation,
	withdrawForkedCarry,
	sweepResidualEscalation,
	refundLosingAuctionBids,
]
