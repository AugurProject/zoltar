// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev The wrapping functions protocol contracts call; token transfers go through IERC20.
interface IWeth9 {
	function deposit() external payable;
	function withdraw(uint wad) external;
}
