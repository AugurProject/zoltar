// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { CreationCodeStorage } from '../../statoblast/CreationCodeStorage.sol';

/// @dev A constructor that writes state and then reverts without revert data.
contract SilentlyRevertingConstructor {
	uint256 public marker;

	constructor() {
		marker = 1;
		assembly ('memory-safe') {
			revert(0, 0)
		}
	}
}

contract CreationCodeStorageHarness {
	address public first;
	address public second;

	function store(bytes memory code) external {
		(first, second) = CreationCodeStorage.store(code);
	}

	function load() external view returns (bytes memory) {
		return CreationCodeStorage.load(first, second);
	}

	function deploy(bytes memory initCode) external returns (address) {
		return CreationCodeStorage.deploy(initCode);
	}

	function deploy2(bytes memory initCode, bytes32 salt) external returns (address) {
		return CreationCodeStorage.deploy2(initCode, salt);
	}
}
