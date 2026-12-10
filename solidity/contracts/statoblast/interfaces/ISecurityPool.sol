// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { IERC20 } from '../../IERC20.sol';
import { Zoltar } from '../../Zoltar.sol';
import { IQuestionLedger, ISecurityPoolFactory } from './IQuestionLedger.sol';
import { ISecurityPoolForkCoordinator } from './ISecurityPoolForkCoordinator.sol';
import { ISecurityPoolQuestionAdmissionPolicy } from './ISecurityPoolQuestionAdmissionPolicy.sol';
import { SecurityPoolCapitalLedger } from '../securityPool/capital/SecurityPoolCapitalLedger.sol';
import { SecurityPoolReporterLedger } from '../securityPool/reporting/SecurityPoolReporterLedger.sol';
import { SecurityPoolServices } from '../securityPool/SecurityPoolServices.sol';
import { SecurityPoolSettlement } from '../securityPool/settlement/SecurityPoolSettlement.sol';

/// @notice The security pool root: configuration, module registry, question registration and
/// the callbacks that only canonical modules, question ledgers and reporter games may make.
/// @dev Security pool time and fork state live on `forkController()`.
interface ISecurityPool {
	function factory() external view returns (ISecurityPoolFactory);
	function zoltar() external view returns (Zoltar);
	function originUniverseId() external view returns (uint248);
	function questionAdmissionPolicy() external view returns (ISecurityPoolQuestionAdmissionPolicy);
	function collateralToken() external view returns (IERC20);
	function minimumReportCollateral() external view returns (uint256);
	function statoblastSecurityMultiplierBps() external view returns (uint256);
	function initialReportPriorityFeeAttoEthPerGas() external view returns (uint256);
	function annualFeeBps() external view returns (uint256);
	function minimumPurchaseFeeAttoEth() external view returns (uint256);
	function minimumCommitmentAttoEth() external view returns (uint256);
	function purchaseFeePeriod() external view returns (uint48);
	function resolutionFeePeriod() external view returns (uint48);

	function repairAuctionImplementation() external view returns (address);
	function services() external view returns (SecurityPoolServices);
	function settlement() external view returns (SecurityPoolSettlement);
	function reporters() external view returns (SecurityPoolReporterLedger);
	function forkController() external view returns (ISecurityPoolForkCoordinator);
	function capitalLedger(uint248 universeId) external view returns (SecurityPoolCapitalLedger);
	function priceFeed(uint248 universeId) external view returns (address);
	function getQuestionLedger(uint256 questionId, uint248 universeId) external view returns (IQuestionLedger);
	function oracleExposure(uint248 universeId) external view returns (uint256);
	function oracleRepExposure(uint248 universeId) external view returns (uint256);

	/// @dev The factory only, once, in the transaction that clones the pool: a clone has no constructor.
	function initialize() external;
	function createCompleteSet(uint248 universeId, uint256 questionId, uint256 mintAttoEth, address recipient, uint256 minimumShares, uint256 maximumFee) external returns (uint256);
	function registerChildQuestionLedger(IQuestionLedger pool) external;

	/// @dev Fork coordinator only.
	function prepareForkChild(uint248 parent, uint256 outcome) external;
	/// @dev Fork coordinator only.
	function activateForkChild(uint248 child) external;
	/// @dev Services only.
	function prepareServicePurchase(uint248 universeId, uint256 questionId) external returns (IQuestionLedger);
	/// @dev A registered question ledger only.
	function freezeForFork() external;
	/// @dev The canonical game of a registered question ledger only.
	function registerReporterGame(address game) external;
	/// @dev The canonical game of a registered question ledger only.
	function onQuestionFinalityChanged(uint48 finalAfter) external;
	/// @dev The canonical question forker of a registered question ledger only.
	function forkWithReporterQuestion(IQuestionLedger pool, address payer) external;
}
