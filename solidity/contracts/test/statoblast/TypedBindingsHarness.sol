// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { EscalationGameBindings } from '../../statoblast/libraries/bindings/EscalationGameBindings.sol';
import { QuestionLedgerBindings } from '../../statoblast/libraries/bindings/QuestionLedgerBindings.sol';
import { SecurityPoolBindings } from '../../statoblast/libraries/bindings/SecurityPoolBindings.sol';
import { SecurityPoolCapitalBindings } from '../../statoblast/libraries/bindings/SecurityPoolCapitalBindings.sol';
import { SecurityPoolCapitalFeeStreamsBindings } from '../../statoblast/libraries/bindings/SecurityPoolCapitalFeeStreamsBindings.sol';
import { SecurityPoolCommitmentIndexBindings } from '../../statoblast/libraries/bindings/SecurityPoolCommitmentIndexBindings.sol';
import { SecurityPoolForkCoordinatorBindings } from '../../statoblast/libraries/bindings/SecurityPoolForkCoordinatorBindings.sol';
import { SecurityPoolRepairAuctionBindings } from '../../statoblast/libraries/bindings/SecurityPoolRepairAuctionBindings.sol';
import { SecurityPoolReporterLedgerBindings } from '../../statoblast/libraries/bindings/SecurityPoolReporterLedgerBindings.sol';
import { SecurityPoolSettlementBindings } from '../../statoblast/libraries/bindings/SecurityPoolSettlementBindings.sol';
import { SecurityPoolSettlementBookBindings } from '../../statoblast/libraries/bindings/SecurityPoolSettlementBookBindings.sol';
import { SharedPoolPriceFeedBindings } from '../../statoblast/libraries/bindings/SharedPoolPriceFeedBindings.sol';

contract TypedBindingsHarness {
	function encodeEscalationGame(EscalationGameBindings.Config memory config) external pure returns (bytes memory) {
		return EscalationGameBindings.encode(config);
	}

	function readEscalationGame() external view returns (EscalationGameBindings.Config memory) {
		return EscalationGameBindings.read();
	}

	function encodeQuestionLedger(QuestionLedgerBindings.Config memory config) external pure returns (bytes memory) {
		return QuestionLedgerBindings.encode(config);
	}

	function readQuestionLedger() external view returns (QuestionLedgerBindings.Config memory) {
		return QuestionLedgerBindings.read();
	}

	function encodeSecurityPool(SecurityPoolBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolBindings.encode(config);
	}

	function readSecurityPool() external view returns (SecurityPoolBindings.Config memory) {
		return SecurityPoolBindings.read();
	}

	function encodeSecurityPoolCapital(SecurityPoolCapitalBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolCapitalBindings.encode(config);
	}

	function readSecurityPoolCapital() external view returns (SecurityPoolCapitalBindings.Config memory) {
		return SecurityPoolCapitalBindings.read();
	}

	function encodeSecurityPoolCapitalFeeStreams(SecurityPoolCapitalFeeStreamsBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolCapitalFeeStreamsBindings.encode(config);
	}

	function readSecurityPoolCapitalFeeStreams()
		external
		view
		returns (SecurityPoolCapitalFeeStreamsBindings.Config memory)
	{
		return SecurityPoolCapitalFeeStreamsBindings.read();
	}

	function encodeSecurityPoolCommitmentIndex(SecurityPoolCommitmentIndexBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolCommitmentIndexBindings.encode(config);
	}

	function readSecurityPoolCommitmentIndex()
		external
		view
		returns (SecurityPoolCommitmentIndexBindings.Config memory)
	{
		return SecurityPoolCommitmentIndexBindings.read();
	}

	function encodeSecurityPoolForkCoordinator(SecurityPoolForkCoordinatorBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolForkCoordinatorBindings.encode(config);
	}

	function readSecurityPoolForkCoordinator()
		external
		view
		returns (SecurityPoolForkCoordinatorBindings.Config memory)
	{
		return SecurityPoolForkCoordinatorBindings.read();
	}

	function encodeSecurityPoolRepairAuction(SecurityPoolRepairAuctionBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolRepairAuctionBindings.encode(config);
	}

	function readSecurityPoolRepairAuction() external view returns (SecurityPoolRepairAuctionBindings.Config memory) {
		return SecurityPoolRepairAuctionBindings.read();
	}

	function encodeSecurityPoolReporterLedger(SecurityPoolReporterLedgerBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolReporterLedgerBindings.encode(config);
	}

	function readSecurityPoolReporterLedger() external view returns (SecurityPoolReporterLedgerBindings.Config memory) {
		return SecurityPoolReporterLedgerBindings.read();
	}

	function encodeSecurityPoolSettlement(SecurityPoolSettlementBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolSettlementBindings.encode(config);
	}

	function readSecurityPoolSettlement() external view returns (SecurityPoolSettlementBindings.Config memory) {
		return SecurityPoolSettlementBindings.read();
	}

	function encodeSecurityPoolSettlementBook(SecurityPoolSettlementBookBindings.Config memory config) external pure returns (bytes memory) {
		return SecurityPoolSettlementBookBindings.encode(config);
	}

	function readSecurityPoolSettlementBook() external view returns (SecurityPoolSettlementBookBindings.Config memory) {
		return SecurityPoolSettlementBookBindings.read();
	}

	function encodeSharedPoolPriceFeed(SharedPoolPriceFeedBindings.Config memory config) external pure returns (bytes memory) {
		return SharedPoolPriceFeedBindings.encode(config);
	}

	function readSharedPoolPriceFeed() external view returns (SharedPoolPriceFeedBindings.Config memory) {
		return SharedPoolPriceFeedBindings.read();
	}
}
