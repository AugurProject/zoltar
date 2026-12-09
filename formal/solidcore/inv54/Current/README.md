# INV-54 on the current repair auction

The [catalogue entry](../../../../docs/reference/invariants.html#inv-54) is unchanged:
for an existing unsettled bid in an open auction, immediate early-refund eligibility
is equivalent to receiving zero lots if bidding stopped now and the auction closed at
its original maximum raise with floor zero. Once this most favorable close cannot
include the bid, extensions of bidding, a higher floor or a smaller raise limit cannot
restore it.

On main `4e35331bcc` the auction is
[`SecurityPoolRepairAuction`](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol),
a clone whose closing time and REP inventory are words 3 and 4 of its code binding.
Bidders call it directly; there is no separate controller or fee path. The historical
logical proof, [Eligibility.lean](../Eligibility/Eligibility.lean), is stated over an
abstract open book and applies unchanged. This directory binds it to the current
contract and its storage, and restates the public-read theorems. The historical
[Eligibility](../Eligibility/README.md) replay stays as committed for `6cbd126b8c`.

## Source facts

All line numbers are in `SecurityPoolRepairAuction.sol` at main.

- `earlyRefundAttoEth` (356–365) returns zero once finalized, for a missing bidder or a
  settled bid. Otherwise it returns `lots * lotAttoEth` exactly when
  `_bidPrefix(bidId) ≥ min(targetLots, inventoryAttoRep() / minimum)`. This is the
  historical `openRefund` at original cap `targetLots` and floor zero.
- `_bidPrefix` (488–499) sums the lots of every bid ordered before the target by
  `_before` (516–520): a lower limit, or an equal limit with a smaller ID.
- A close at raise limit `c` and floor `f` records `_clear(c, f)` (415–428): zero lots
  when `c = 0`, else `_fundedLots(c, f)` (472–486). `previewBid` (339–350) then gives a
  bid `min(before + lots, filled) − min(before, filled)` through `_acceptedPrefix`
  (448–450). These are the historical `closeCount` and `closeFill`. `finalize` (224–258)
  closes with `_clear(eligible ? targetLots : 0, floor)` and writes no bid or node, and
  submission needs `block.timestamp < closesAt()` while finalization needs at least
  `closesAt()`, so the book is frozen at the close.
- The terms are fixed before any bid exists. `initialize` (135–149) runs only while
  `lotAttoEth == 0` and sets a positive lot from the pool's positive minimum
  commitment. `open` (154–182) runs only while `!opened`, and finishes resizing
  `targetLots` and `lotAttoEth` before `opened = true`. Opening also proves
  `targetLots * lotAttoEth < 2^128` and a nonzero REP grid. The closing time and
  inventory are clone code.
- Writer census (checked on the typed AST, following storage pointers):
  `opened` by `open`; `finalized` and `clearing` by `finalize`; `lotAttoEth`,
  `targetLots` by `initialize` and `open`; `repGrid` by `initialize`; `root`,
  `bidCount` by `submitBid`; `bids` by `submitBid`, `refundBid` and `claimBid`;
  `nodes` by `submitBid`, `claimBid` and the tree helpers, which only `_insert` reaches
  from `submitBid`. There is no inline assembly or delegate call, and no storage pointer
  is passed to a call.
- While open, `refundBid` (295–315) sets only the settled flag, after a positive early
  refund. `claimBid` (275–289) succeeds before finalization only for a settled bid,
  which `bidPosition` (260–269) reports with zero fill, so it sets only the claimed
  flag. Neither changes the book, the ranks or any term. `claimedWinningLots` is
  written only along a winner's path after finalization (see the
  [INV-18 binding](../../inv18/Current/README.md)).
- Each successful `submitBid` (191–221) inserts one bid with positive limit and lots,
  `lots ≤ (2^128 − 1) / lotAttoEth`, a fresh ID at most `2^96 − 1` and a `uint128` root
  weight. This is the historical `Step.submit` with these premises. Its additional
  exclusion and grid guards only restrict admissions.

## Lean

`Eligibility.lean` (reused) proves, for any history of admissions, refunds and no-op
steps:

- `catalogue`: the open quote is positive iff `min(targetLots, inventory / minimum) ≤
  rank`, iff the bid's allocation at the original cap and floor zero is zero. Once it
  is zero, the allocation stays zero on every extension of the history at every cap up
  to the original and every floor.

[Inv54CurrentReads.lean](Inv54CurrentReads.lean) ties this to the current storage:

| Theorem | Statement |
| --- | --- |
| `quote_readback` | `quoteAt`, the storage evaluation of `earlyRefundAttoEth` with its checked division and product, equals the logical quote. |
| `close_count` | `previewFinalization(c, f)` succeeds for every `c ≤ targetLots` and grid-aligned `f`, and fills the logical close count. |
| `fill_readback` | `fillAt`, the `previewBid` fill formula with its checked addition, equals the logical allocation. |
| `public_catalogue` | The catalogue clause on public reads: `earlyRefundAttoEth` is positive iff the bid's fill at `previewFinalization(targetLots, 0)` is zero. When positive, every later open snapshot on an extending history gives the bid a zero fill at every `c ≤ targetLots` and every aligned floor, which includes the operands of `finalize`. |

A `Snapshot` collects the storage reads at one open cut: the book represented in the
tree mapping, `opened`, not `finalized`, and the terms fixed at opening. The INV-18
current modules supply the current layout, the `_bidPrefix`, `_fundedLots` and
`_clear` reads and their representation proofs.
[Inv54CurrentExamples.lean](Inv54CurrentExamples.lean) evaluates the reads on a
concrete snapshot: an excluded bid with a positive refund and zero fill, a bid that
may still win, smaller caps and a higher floor, and a refunded bid.

The correspondence from Solidity execution to these reads is the source argument
above, supported by the typed-AST, census and layout checks. It assumes a
canonically created and initialized clone and committed transactions.

## Replay

```bash
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv54/Current/check.py
SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv54/Current/test_check.py
```

The check pins every file of the auction's import closure and the `inv-54` catalogue
entry. It builds the INV-51, INV-54 and current INV-18 modules in a temporary
directory, treats Lean warnings as errors and allows only `propext`,
`Classical.choice` and `Quot.sound`. The test mutates an in-memory copy of the source
and checks that the bodies, the census, the pins and the layout each reject it.
