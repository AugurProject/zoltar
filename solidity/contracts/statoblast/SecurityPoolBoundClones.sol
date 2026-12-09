// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev EIP-1167 runtime followed by immutable, contract-specific bindings: ABI-encoded words.
library SecurityPoolBoundClones {
	uint256 internal constant FORWARDER_LENGTH = 45;

	/// @dev Word `index` of a clone that binds exactly `count` ABI words. The length check
	/// rejects the shared implementation and any clone with another layout.
	function word(uint256 index, uint256 count) internal view returns (uint256 value) {
		require(index < count && address(this).code.length == FORWARDER_LENGTH + count * 32, 'Module requires a clone');
		assembly ('memory-safe') {
			extcodecopy(address(), 0, add(FORWARDER_LENGTH, mul(index, 32)), 32)
			value := mload(0)
		}
	}

	function boundAddress(uint256 index, uint256 count) internal view returns (address) {
		return address(uint160(word(index, count)));
	}

	/// @dev Every bound word of a clone that binds exactly `count` words, for `abi.decode`.
	function words(uint256 count) internal view returns (bytes memory bindings) {
		require(address(this).code.length == FORWARDER_LENGTH + count * 32, 'Module requires a clone');
		bindings = new bytes(count * 32);
		assembly ('memory-safe') {
			extcodecopy(address(), add(bindings, 0x20), FORWARDER_LENGTH, mul(count, 32))
		}
	}

	function initCode(address implementation, bytes memory bindings) internal pure returns (bytes memory) {
		bytes memory runtime = abi.encodePacked(hex'363d3d373d3d3d363d73', implementation, hex'5af43d82803e903d91602b57fd5bf3', bindings);
		return abi.encodePacked(hex'3d61', uint16(runtime.length), hex'80600b3d3981f3', runtime);
	}

	function create(address implementation, bytes memory bindings) internal returns (address deployed) {
		bytes memory code = initCode(implementation, bindings);
		assembly ('memory-safe') {
			deployed := create(0, add(code, 0x20), mload(code))
		}
		require(deployed != address(0), 'Clone deployment failed');
	}

	function create2(address implementation, bytes memory bindings, bytes32 salt) internal returns (address deployed) {
		bytes memory code = initCode(implementation, bindings);
		assembly ('memory-safe') {
			deployed := create2(0, add(code, 0x20), mload(code), salt)
		}
		require(deployed != address(0), 'Clone deployment failed');
	}
}
