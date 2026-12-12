// SPDX-License-Identifier: Unlicense
pragma solidity 0.8.39;

import { CapitalLedgerHarness, CapitalLedgerTestComponents } from 'contracts/test/statoblast/CapitalLedgerHarness.sol';
import { SecurityPoolCapitalLedger } from 'contracts/statoblast/SecurityPoolCapitalLedger.sol';
import { SecurityPoolCommitmentIndex } from 'contracts/statoblast/SecurityPoolCommitmentIndex.sol';

contract RetirementOwner {
	constructor(CapitalLedgerHarness harness, uint256 rep, uint256 commitment) {
		SecurityPoolCapitalLedger ledger = harness.ledger();
		harness.mint(address(this), rep);
		harness.token().approve(address(ledger), rep);
		ledger.deposit(rep);
		ledger.setCommitment(commitment);
	}

	function request(SecurityPoolCapitalLedger ledger, uint256 target) external returns (uint96) {
		return ledger.setCommitment(target);
	}
}

/// @dev Uses the repository's accounting harness for price, fees and demand.
/// Owner calls, queue changes, service and getter reads execute production code.
contract ReadyFixture {
	uint256 private constant PRICE = 1e18;

	constructor(CapitalLedgerTestComponents components) {
		CapitalLedgerHarness harness = new CapitalLedgerHarness(components);
		SecurityPoolCapitalLedger ledger = harness.ledger();
		SecurityPoolCommitmentIndex index = ledger.commitmentIndex();
		harness.setPrice(PRICE, uint48(block.timestamp + 1 days));
		RetirementOwner earlier = new RetirementOwner(harness, 4.2 ether, 4 ether);
		RetirementOwner owner = new RetirementOwner(harness, 10.5 ether, 10 ether);
		harness.setDemand(14 ether);
		checkCut(ledger, index, 14.7 ether, 14 ether, 14 ether, 14 ether, 14 ether);

		uint96 prior = earlier.request(ledger, 0);
		checkCut(ledger, index, 14.7 ether, 14 ether, 14 ether, 14 ether, 10 ether);
		uint96 selected = owner.request(ledger, 6 ether);
		require(prior == 1 && selected == 2, 'Public positions');
		require(index.retirementOrder(prior) == 1 && index.retirementOrder(selected) == 2, 'Queue order');
		checkCut(ledger, index, 14.7 ether, 14 ether, 14 ether, 14 ether, 6 ether);
		checkAccount(index, selected, 10.5 ether, 10 ether, 6 ether, PRICE, 2, 0);

		// Earlier 4 plus selected 4 requires exactly 8 of spare. Read the
		// normal Ready cut after demand falls through the accounting entry.
		harness.setDemand(6 ether);
		SecurityPoolCommitmentIndex.RetirementPreview memory preview = index.previewRetirement(selected, PRICE, ledger.demandAttoEth());
		require(preview.status == SecurityPoolCommitmentIndex.RetirementStatus.Ready, 'Partial Ready');
		require(preview.effectiveCurrentBatch == 1 && preview.healthyCommitment == 14 ether, 'Preview capacity');
		require(preview.spareCommitment == 8 ether && preview.queuedAheadCommitment == 4 ether, 'Exact priority and spare');
		require(preview.commitmentReduction == 4 ether && preview.releasedRep == 0, 'Partial preview amounts');
		ledger.serveRetirement(selected);
		checkCut(ledger, index, 14.7 ether, 10 ether, 6 ether, 10 ether, 6 ether);
		checkAccount(index, selected, 10.5 ether, 6 ether, 0, 1_666_666_666_666_666_666, 0, 0);
		require(ledger.retirementCashAttoRep() == 0, 'Partial cash');

		preview = index.previewRetirement(prior, PRICE, ledger.demandAttoEth());
		require(preview.status == SecurityPoolCommitmentIndex.RetirementStatus.Ready, 'Full Ready');
		require(preview.healthyCommitment == 10 ether && preview.spareCommitment == 4 ether, 'Full exact spare');
		require(preview.queuedAheadCommitment == 0 && preview.commitmentReduction == 4 ether && preview.releasedRep == 4.2 ether, 'Full preview amounts');
		ledger.serveRetirement(prior);
		checkCut(ledger, index, 10.5 ether, 6 ether, 6 ether, 6 ether, 6 ether);
		checkAccount(index, prior, 0, 0, 0, PRICE, 1, 4.2 ether);
		require(ledger.retirementCashAttoRep() == 4.2 ether, 'Full cash');
	}

	function checkCut(SecurityPoolCapitalLedger ledger, SecurityPoolCommitmentIndex index, uint256 rep, uint256 commitment, uint256 demand, uint256 healthy, uint256 mixed) private view {
		(uint256 printedRep, uint256 printedCommitment, uint256 printedHealthy) = ledger.totals();
		require(printedRep == rep && printedCommitment == commitment, 'Ledger totals');
		require(ledger.conservativePrice() == PRICE && ledger.isPriceValid(), 'Fixed fresh price');
		require(ledger.demandAttoEth() == demand && printedHealthy == healthy, 'Ledger getters');
		require(index.eligibleCommitment(PRICE) == healthy && index.eligibleActiveCommitment(PRICE) == mixed, 'Index getters');
	}

	function checkAccount(SecurityPoolCommitmentIndex index, uint96 id, uint256 rep, uint256 commitment, uint256 target, uint256 price, uint96 batch, uint256 released) private view {
		SecurityPoolCommitmentIndex.Account memory account = index.accountOf(id);
		require(account.rep == rep && account.commitment == commitment && account.remainingCommitment == target, 'Account economics');
		require(account.maxHealthyPrice == price && account.batch == batch && account.releasedRep == released, 'Account boundary');
	}
}
