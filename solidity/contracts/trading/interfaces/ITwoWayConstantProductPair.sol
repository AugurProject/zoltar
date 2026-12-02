// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.35;

import { IQuestionLedger } from '../../statoblast/interfaces/IQuestionLedger.sol';

interface ITwoWayConstantProductPair {
	enum TradingStatus {
		Open,
		QuestionEnded,
		PoolInactive,
		AwaitingForkContinuation,
		UniverseForked,
		QuestionResolved,
		Uninitialized
	}

	function questionLedger() external view returns (IQuestionLedger);
	function totalSupply() external view returns (uint256);
	function allowance(address owner, address spender) external view returns (uint256);
	function transferFrom(address sender, address recipient, uint256 amount) external returns (bool);
	function permit(address owner, address spender, uint256 value, uint256 deadline, uint8 v, bytes32 r, bytes32 s) external;
	function getReserves() external view returns (uint256 yesReserve, uint256 noReserve);
	function quoteExactOutput(bool yesForNo, uint256 amountOut) external view returns (uint256 amountIn, uint256 feeAmount);
	/// @notice Mints 1,000 LP units to the lock and the remaining initial supply to recipient.
	/// @dev The lock is a valid recipient; both mints then credit its balance.
	/// @return liquidity The recipient-directed mint, excluding the mandatory 1,000-unit lock mint.
	function initialize(uint256 yesAmount, uint256 noAmount, uint256 minLiquidity, address recipient, uint256 deadline) external returns (uint256 liquidity);
	function addLiquidity(uint256 maxYes, uint256 maxNo, uint256 minLiquidity, address recipient, uint256 deadline) external returns (uint256 yesUsed, uint256 noUsed, uint256 liquidity);
	function removeLiquidity(uint256 liquidity, uint256 minYes, uint256 minNo, address recipient, uint256 deadline) external returns (uint256 yesOut, uint256 noOut);
	function swapExactInput(bool yesForNo, uint256 amountIn, uint256 minAmountOut, address recipient, uint256 deadline) external returns (uint256 amountOut, uint256 feeAmount);
	function swapExactOutput(bool yesForNo, uint256 amountOut, uint256 maxAmountIn, address recipient, uint256 deadline) external returns (uint256 amountIn, uint256 feeAmount);
}
