// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

/// @dev EIP-1167 runtime followed by immutable, contract-specific bindings: ABI-encoded words.
library SecurityPoolBoundClones {
	uint256 internal constant FORWARDER_LENGTH = 45;

	/// @dev Copy the complete payload of a clone with the schema's exact encoded length.
	/// Length validates shape, not implementation identity or factory provenance.
	function readBindings(uint256 encodedLength) internal view returns (bytes memory result) {
		require(address(this).code.length == FORWARDER_LENGTH + encodedLength, 'Module requires a clone');
		result = new bytes(encodedLength);
		assembly ('memory-safe') {
			extcodecopy(address(), add(result, 0x20), FORWARDER_LENGTH, encodedLength)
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
