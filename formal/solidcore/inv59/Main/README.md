# INV-59 — Deferred fee cash (main)

Current-source proof of INV-59 on main `4e35331bcc` (Solidity profile from
`formal/solidcore/shared/main_sources.py`, solc 0.8.39). The runners beside this one model the
deleted Services cash queues and are historical.

Catalogue text (pinned by digest in `pins.json`):

> Earned fee cash that settlement keeps for a universe is owed only to that universe's canonical
> capital ledger, which alone can withdraw it, and only when a payout needs cash. Withdrawing it
> cannot consume another universe's owed fees or any settlement claim cash. Deferred capital cash has
> an owner or a fixed burn destination. Flushing a pending burn pays only the burn address. If
> delivery reverts, the pending amount remains claimable and can be flushed after delivery resumes.

## Replay

```bash
LEAN=/path/to/lean-4.36.0 SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv59/Main/replay.sh
```

`check.py` checks the catalogue digest and source digests, then binds each `Main.lean` operation
to main's statements in order. It also runs a writer and caller census over every main source.
`test_check.py` holds 26 mutations that the binder must reject. Lean runs with warnings as errors
and must report 11 theorems that use only `propext`, `Classical.choice` and `Quot.sound`.

## Bound source

| Model | Main source |
| --- | --- |
| `collect` | `SecurityPoolSettlement._collectFees` (:303-313): Services only; adds to `universes[u].owedCapitalFeesAttoEth` |
| `withdraw` | `withdrawCapitalFees` (:318-323) returns when nothing is owed, then requires `msg.sender == securityPool().capitalLedger(u)`; `_payCapitalFees` (:325-328, `nonReentrant`) zeroes the owed amount, then sends it to the caller |
| `sendCollateral` | `SecurityPoolCapitalState._sendCollateral` (:196-202) returns on zero; otherwise calls `withdrawCapitalFees(universeId())`, then `Collateral.send` |
| `credit` | `SecurityPoolCapitalLedger._creditEarnings` (:321-324): `pendingBurnCash += creditProportionalFees(...)`. `SecurityPoolCommitmentIndex.creditProportionalFees` (:510-519) returns `ethAmount - assignedEth` |
| `flush`, `burnAddress` | `flushBurn` (:327-332) reads the queue, zeroes it, then calls `_sendCollateral(Constants.BURN_ADDRESS, amount)`. `Constants.sol:8` |
| `claim` | `SecurityPoolCapitalLifecycleDelegate.claimEarnings` (:127-135) clears `owner.feesAttoEth`, then sends it to `recipient` |
| `Deliver = none` | `Collateral.send` (:17-23) is `safeTransfer` plus an exact balance-delta `require`, so a failed transfer reverts the whole call |

Census over all main sources:

- **`owedCapitalFeesAttoEth`.** It is written only at `_collectFees` (`+=`) and `_payCapitalFees` (`= 0`). Settlement never replaces, deletes or aliases a universe record.
- **`pendingBurnCash`.** It is written only at `_creditEarnings` and `flushBurn`.
- **`feesAttoEth`.** It is credited only at `CapitalState._settleOwner` (:183) and `RepairAuctionDelegate.claimBid` (:97), and cleared only at `claimEarnings`.
- **Withdrawal callers.** `withdrawCapitalFees` is called only from `_sendCollateral`; the only other definition is a test-harness stub. `_payCapitalFees` is called only from `withdrawCapitalFees`.
- **Payout callers.** `_sendCollateral` is called only by `flushBurn` and `claimEarnings`.
- **Collateral sends.** The capital ledger and its delegates send collateral only through `_sendCollateral`. Settlement's other sends are book redemption (:112) and fork recovery (:207).
- **Canonical ledger.** `SecurityPool.capitalLedger` (:108) is written only at `_createCapital` (:322). Its callers are the constructor (:182) and `prepareForkChild` (:232), which first requires an empty slot (:231). Each universe's ledger is therefore fixed once registered.

## Sentence → theorem

| # | Sentence | Theorems | Coverage |
| --- | --- | --- | --- |
| 1 | owed only to the canonical ledger, which alone can withdraw it, only when a payout needs cash | `collect_owes_universe`, `withdraw_only_canonical`, `payout_needs_cash`; census: the canonical registry is write-once, and `_sendCollateral` is the only withdrawal caller | covered under the timing reading; **ambiguous** (see below) |
| 2 | withdrawing cannot consume another universe's owed fees or any claim cash | `withdraw_frame` (other universes' owed fees, claim cash and fee escrow are unchanged; custody falls by exactly the withdrawn amount), `withdraw_preserves_cover` | covered, given the coverage premise below |
| 3 | deferred capital cash has an owner or a fixed burn destination | `credit_split` (each credit is split exactly into the index-assigned part and the burn queue), `send_recipients`; census: owner earnings and the burn queue have no other writers | partial: see below |
| 4 | flushing pays only the burn address | `flush_pays_burn` (every payment goes to the burn address for exactly the queued amount, or is the ledger's own settlement refill) | covered |
| 5 | a reverted delivery keeps the pending amount, which can be flushed after delivery resumes | `flush_revert_keeps_pending`, `claim_revert_keeps_earnings`, `flush_after_resume` | covered |

## Premises and uncovered parts

- **Coverage premise (sentence 2).** `Covers`, which says settlement custody is at least claim cash plus fee escrow plus the owed fees, is assumed. `withdraw_preserves_cover` shows that a withdrawal preserves it. Proving it globally would require a whole-settlement cash proof across redemption, fork recovery and the pulls at :187/:277; that is out of scope here.
- **Index distribution (sentence 3).** The model treats the cash that `creditProportionalFees` assigns to positions (`indexFees`) as owned. How the commitment index then divides that cash among individual owners, through `_creditFees` and `_settleOwner`, is a commitment-index property and is not proved here.
- **Withdrawal amount: ambiguous clause, not resolved here.** "Only when a payout needs cash" has two readings.
  - Under the timing reading (withdraw only during a nonzero payout), main satisfies it; `payout_needs_cash` proves it.
  - Under the amount reading (withdraw only the cash the payout needs), main does not: `_sendCollateral` (`SecurityPoolCapitalState.sol:196-202`) withdraws the universe's whole owed balance on any nonzero payout.
  - The catalogue does not say which is meant, so sentence 1 is tracked as ambiguous rather than proved.
- **`securityPool()`.** Settlement's pool is taken to be the deployed `SecurityPool` registry. It is the clone's immutable word 0.

No counterexample to the current clause was found on main.
