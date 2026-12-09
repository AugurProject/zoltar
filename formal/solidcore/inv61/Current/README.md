# INV-61 on main: one fee award across claim orders

This directory proves INV-61 on main `4e35331bccf864d51559617cd82986ab517b20bc` over the
repair-auction cohort's per-lot fee accumulator. The proof shares the source binding and
model of [INV-22](../../inv22/Current/README.md). The historical INV-61 runner in the
parent directory proves the fee-tree mechanism that main removed in #1923. Its
`final_removal_drains_fees` is false on main, where dust can remain, so it stays
historical evidence only.

## Clause

[Catalogue](../../../../docs/reference/invariants.html#inv-61) at `4e35331bcc`,
`docs/reference/invariants.html:2135`, verbatim:

> If a fixed collateral fee award goes to the aggregate auction position before any further
> winning bid is claimed, the amount each winning bid receives is exactly independent of
> the order in which bids are claimed, and equals the preview taken before that bid is
> claimed. Each is its lots times the per-lot accumulator, rounded down (see INV-22), so the
> amounts paid across all bids fall short of the full award by the dust stated in INV-22,
> which stays unallocated in the ledger. Later fee accrual changes the set of eligible owners
> and begins a new comparison.

## Source

The award sits in the cohort's position in the commitment index. The first of the compared
`claimBid` calls collects it (`SecurityPoolCapitalRepairAuctionDelegate.sol:70`). No further
fee accrues during the comparison, so every later call collects zero.
`previewRepairAuctionPositions` (`:134-172`) adds the position's pending fees to a memory copy
of the accumulator the same way, and reports `filledLots × feesPerLot / 1e18` (`:162-170`).
[`check.py`](../../inv22/Current/check.py) binds both, in source order.

## Results (`Award.lean`)

| Catalogue sentence | Lean |
| --- | --- |
| Each winning bid's amount is independent of the claim order | `award_payments`: in any order, the bid with `lots` lots is paid `lots × awarded / 1e18`, where `awarded` is the accumulator after the award. `order_independent`: reordering the bids permutes the payments |
| … and equals the preview taken before that bid is claimed | `preview_before_each_claim`: after any claimed prefix, the next bid's preview, reading the award as pending before the first claim and nothing afterwards, equals its payment. `preview_is_payment`: the preview formula is the claim payment for the same pending fees |
| Each is its lots times the per-lot accumulator, rounded down | `award_payments` |
| The amounts paid fall short of the full award by INV-22's dust, which stays unallocated | `award_shortfall`: after all remaining winning bids are claimed, payments plus the final unallocated balance equal the award plus the prior balance. The final scaled balance is the carried remainder plus less than one attoETH per payment, beyond the prior dust. INV-22's census shows no account is credited from it |
| Later fee accrual changes the set of eligible owners and begins a new comparison | Descriptive, covered by the model: a later accrual is divided only over the lots unclaimed at that moment (`accrue`), and already claimed bids return before collecting fees (`claimBid:63`, checked). The theorems above apply again from the state at that accrual |

Premises outside Lean:
- The preview's pending-fee read (`accountOf(cohortId).ethFees`, from the index's `_preview`) equals the fees the next claim collects (`commitmentIndex.claim`, which first runs `_touch`). This is a property of the commitment index that is not proved here.
- The compared bids' lots sum to the lots still unclaimed.
- The model is a source-level projection, not a bytecode refinement.

## Replay

```bash
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv61/Current/replay.sh
```

The replay runs the shared binder. It then compiles the INV-22 model and `Award.lean`
with warnings as errors, and allows only `propext`, `Classical.choice` and `Quot.sound`.
