// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../../statoblast/libraries/SecurityPoolBoundClones.sol';
import { SecurityPoolBindings } from '../../statoblast/libraries/bindings/SecurityPoolBindings.sol';
import { SecurityPoolCapitalBindings } from '../../statoblast/libraries/bindings/SecurityPoolCapitalBindings.sol';

/// @dev Exposes compiler schemas and the same field readers used by production getters.
contract PoolBindingsHarness {
	function encodePool(SecurityPoolBindings.Config memory config) external pure returns (bytes memory) {
		return abi.encode(config);
	}
	function encodeCapital(SecurityPoolCapitalBindings.Config memory config) external pure returns (bytes memory) {
		return abi.encode(config);
	}
	function readPool() external view returns (SecurityPoolBindings.Config memory) {
		return SecurityPoolBindings.configuration();
	}
	function poolWord(SecurityPoolBindings.Field field) external view returns (uint256) {
		return SecurityPoolBindings.word(field);
	}
	function poolAddress(SecurityPoolBindings.Field field) external view returns (address) {
		return SecurityPoolBindings.boundAddress(field);
	}
	function capitalWord(uint256 field) external view returns (uint256) {
		return SecurityPoolBoundClones.word(field, SecurityPoolCapitalBindings.WORDS);
	}
	function capitalAddress(uint256 field) external view returns (address) {
		return SecurityPoolBoundClones.boundAddress(field, SecurityPoolCapitalBindings.WORDS);
	}
}
