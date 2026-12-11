// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { Zoltar } from '../../Zoltar.sol';
import { IShareToken } from './IShareToken.sol';
import { ReputationToken } from '../../ReputationToken.sol';
import { SharedPoolPriceFeed } from '../oracle/SharedPoolPriceFeed.sol';
import { EscalationGame } from '../escalation/EscalationGame.sol';
import { ZoltarQuestionData } from '../../ZoltarQuestionData.sol';
import { BinaryOutcomes } from '../libraries/BinaryOutcomes.sol';
import { ISecurityPool } from './ISecurityPool.sol';

enum AccountingReason {
	Accrual,
	PoolInitialization,
	CollateralReconciliation
}

enum SystemState {
	Operational,
	PoolForked,
	ForkMigration
}

enum QuestionOutcome {
	Invalid,
	Yes,
	No
}

interface IQuestionLedger {
	function securityPool() external view returns (ISecurityPool);
	function initializeSettlement() external;
	function refreshSecurityPoolFees() external;

	// -------- View Functions --------
	function questionId() external view returns (uint256);
	function universeId() external view returns (uint248);
	function zoltar() external view returns (Zoltar);
	function statoblastSecurityMultiplierBps() external view returns (uint256);
	function parent() external view returns (IQuestionLedger);
	function systemState() external view returns (SystemState);
	function shareToken() external view returns (IShareToken);
	function repToken() external view returns (ReputationToken);
	function securityPoolFactory() external view returns (ISecurityPoolFactory);
	function priceFeed() external view returns (SharedPoolPriceFeed);
	function burnEscalationWinnerHaircut(uint256 amountAttoRep) external;

	function updateSettlementCollateral() external;

	function requirePurchaseOpen() external view;
	function applyPurchase(uint256 cash, uint256 minted, uint256 supply, uint256 collateral, uint48 timestamp) external;
	function mintPurchasedShares(address recipient, uint256 minted) external;
	function redeemCompleteSet(uint256 amountAttoShares) external;

	function escalationGame() external view returns (EscalationGame);
	function initializeForkedEscalationGame(uint256 startBondAttoRep, uint256 nonDecisionThresholdAttoRep, BinaryOutcomes.BinaryOutcome fixedQuestionOutcome, address sourceGame) external;
	function activate() external;
	function activateForkMode() external;
	function questionData() external view returns (ZoltarQuestionData);

	function questionForker() external view returns (address);
}

interface ISecurityPoolFactory {
	function maximumReportCollateral() external view returns (uint256);
	function maximumReportPriorityFeeAttoEthPerGas() external view returns (uint256);
	function zoltar() external view returns (Zoltar);
	function ensurePriceFeed(address securityPool, uint248 universeId) external returns (address);

	struct QuestionLedgerDeployment {
		IQuestionLedger questionLedger;
		SharedPoolPriceFeed priceFeed;
		IShareToken shareToken;
		IQuestionLedger parent;
		uint248 universeId;
		uint256 questionId;
		uint256 statoblastSecurityMultiplierBps;
		uint256 initialReportPriorityFeeAttoEthPerGas;
	}

	function deployChildQuestionLedger(IQuestionLedger parent, uint248 universeId) external returns (IQuestionLedger questionLedger);
	function deploySecurityPoolQuestionLedger(uint248 universeId, uint256 questionId) external returns (IQuestionLedger questionLedger);
	function securityPoolOf(IQuestionLedger questionLedger) external view returns (address securityPool);
	function sharedPriceFeeds(address securityPool, uint248 universeId) external view returns (address);
	function getQuestionLedger(address securityPool, uint256 questionId, uint248 universeId) external view returns (IQuestionLedger questionLedger);
	function questionLedgerDeploymentsRange(uint256 startIndex, uint256 count) external view returns (QuestionLedgerDeployment[] memory deployments);
}
