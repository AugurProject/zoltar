// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { SecurityPoolBoundClones } from '../SecurityPoolBoundClones.sol';

// Named code-bound configuration schemas for this domain.
library CapitalBindings {
	struct LedgerConfig {
		uint248 universeId;
		address repToken;
		address securityPool;
		address zoltar;
		uint256 securityMultiplierBps;
		uint256 minimumCommitmentAttoEth;
		address lifecycleDelegate;
		address repairAuctionDelegate;
		address settlement;
		address forkAuthority;
	}

	function encodeLedger(LedgerConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function ledgerEncodedLength() internal pure returns (uint256) {
		return 10 * 32;
	}

	function readLedger() internal view returns (LedgerConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(ledgerEncodedLength()), (LedgerConfig));
	}

	struct FeeStreamsConfig {
		address capitalLedger;
		uint48 purchaseFeePeriod;
		uint48 resolutionFeePeriod;
	}

	function encodeFeeStreams(FeeStreamsConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function feeStreamsEncodedLength() internal pure returns (uint256) {
		return 3 * 32;
	}

	function readFeeStreams() internal view returns (FeeStreamsConfig memory) {
		return abi.decode(SecurityPoolBoundClones.readBindings(feeStreamsEncodedLength()), (FeeStreamsConfig));
	}

	struct CommitmentIndexConfig {
		address capitalLedger;
	}

	function encodeCommitmentIndex(CommitmentIndexConfig memory config) internal pure returns (bytes memory) {
		return abi.encode(config);
	}

	/// @dev Schema-local size, checked against the compiler ABI by typed binding tests.
	function commitmentIndexEncodedLength() internal pure returns (uint256) {
		return 1 * 32;
	}

	function readCommitmentIndex() internal view returns (CommitmentIndexConfig memory) {
		return
			abi.decode(SecurityPoolBoundClones.readBindings(commitmentIndexEncodedLength()), (CommitmentIndexConfig));
	}
}
