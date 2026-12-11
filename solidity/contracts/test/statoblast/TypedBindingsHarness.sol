// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { QuestionBindings } from '../../statoblast/libraries/bindings/QuestionBindings.sol';
import { PoolBindings } from '../../statoblast/libraries/bindings/PoolBindings.sol';
import { CapitalBindings } from '../../statoblast/libraries/bindings/CapitalBindings.sol';
import { SettlementBindings } from '../../statoblast/libraries/bindings/SettlementBindings.sol';
import { OracleBindings } from '../../statoblast/libraries/bindings/OracleBindings.sol';

contract TypedBindingsHarness {
	function encodeEscalationGame(QuestionBindings.GameConfig memory config) external pure returns (bytes memory) {
		return QuestionBindings.encodeGame(config);
	}

	function readEscalationGame() external view returns (QuestionBindings.GameConfig memory) {
		return QuestionBindings.readGame();
	}

	function encodeQuestionLedger(QuestionBindings.LedgerConfig memory config) external pure returns (bytes memory) {
		return QuestionBindings.encodeLedger(config);
	}

	function readQuestionLedger() external view returns (QuestionBindings.LedgerConfig memory) {
		return QuestionBindings.readLedger();
	}

	function encodeSecurityPool(PoolBindings.PoolConfig memory config) external pure returns (bytes memory) {
		return PoolBindings.encodePool(config);
	}

	function readSecurityPool() external view returns (PoolBindings.PoolConfig memory) {
		return PoolBindings.readPool();
	}

	function encodeSecurityPoolCapital(CapitalBindings.LedgerConfig memory config) external pure returns (bytes memory) {
		return CapitalBindings.encodeLedger(config);
	}

	function readSecurityPoolCapital() external view returns (CapitalBindings.LedgerConfig memory) {
		return CapitalBindings.readLedger();
	}

	function encodeSecurityPoolCapitalFeeStreams(CapitalBindings.FeeStreamsConfig memory config) external pure returns (bytes memory) {
		return CapitalBindings.encodeFeeStreams(config);
	}

	function readSecurityPoolCapitalFeeStreams() external view returns (CapitalBindings.FeeStreamsConfig memory) {
		return CapitalBindings.readFeeStreams();
	}

	function encodeSecurityPoolCommitmentIndex(CapitalBindings.CommitmentIndexConfig memory config) external pure returns (bytes memory) {
		return CapitalBindings.encodeCommitmentIndex(config);
	}

	function readSecurityPoolCommitmentIndex() external view returns (CapitalBindings.CommitmentIndexConfig memory) {
		return CapitalBindings.readCommitmentIndex();
	}

	function encodeSecurityPoolForkCoordinator(PoolBindings.ForkConfig memory config) external pure returns (bytes memory) {
		return PoolBindings.encodeFork(config);
	}

	function readSecurityPoolForkCoordinator() external view returns (PoolBindings.ForkConfig memory) {
		return PoolBindings.readFork();
	}

	function encodeSecurityPoolRepairAuction(PoolBindings.RepairAuctionConfig memory config) external pure returns (bytes memory) {
		return PoolBindings.encodeRepairAuction(config);
	}

	function readSecurityPoolRepairAuction() external view returns (PoolBindings.RepairAuctionConfig memory) {
		return PoolBindings.readRepairAuction();
	}

	function encodeSecurityPoolReporterLedger(PoolBindings.ReporterConfig memory config) external pure returns (bytes memory) {
		return PoolBindings.encodeReporter(config);
	}

	function readSecurityPoolReporterLedger() external view returns (PoolBindings.ReporterConfig memory) {
		return PoolBindings.readReporter();
	}

	function encodeSecurityPoolSettlement(SettlementBindings.CustodyConfig memory config) external pure returns (bytes memory) {
		return SettlementBindings.encodeCustody(config);
	}

	function readSecurityPoolSettlement() external view returns (SettlementBindings.CustodyConfig memory) {
		return SettlementBindings.readCustody();
	}

	function encodeSecurityPoolSettlementBook(SettlementBindings.BookConfig memory config) external pure returns (bytes memory) {
		return SettlementBindings.encodeBook(config);
	}

	function readSecurityPoolSettlementBook() external view returns (SettlementBindings.BookConfig memory) {
		return SettlementBindings.readBook();
	}

	function encodeSharedPoolPriceFeed(OracleBindings.FeedConfig memory config) external pure returns (bytes memory) {
		return OracleBindings.encodeFeed(config);
	}

	function readSharedPoolPriceFeed() external view returns (OracleBindings.FeedConfig memory) {
		return OracleBindings.readFeed();
	}
}
