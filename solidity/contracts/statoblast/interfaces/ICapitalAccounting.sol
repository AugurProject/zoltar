// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

interface ICapitalFeeStreams {
	function initialize(uint48 purchaseFeePeriod, uint48 resolutionFeePeriod) external;
	function addStream(uint8 kind, uint256 ethAmount) external;
	function checkpoint() external returns (uint256 ethAmount);
}

interface ICapitalPriceExposure {
	function validateExposure() external view;
	function acceptedRepExposureLimitAttoRep() external view returns (uint256);
	function reportAuthorization(uint256 reportId, uint256 newExposure) external view returns (uint256 conservativeReportPrice, uint256 epoch);
}

interface ICapitalServiceAccounting {
	/// @dev Deliver collateral-funded fees earned before this deadline, before any
	/// change to eligibility. The accounting contract must not advance past it.
	function checkpointCapitalFees(uint248 universeId, uint48 through) external;
	/// @dev Enable fee accrual, once the universe is ready, after its capital accepted a price.
	function activateFees(uint248 universeId) external;
}
