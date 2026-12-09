# INV-18 on the current repair auction

The [catalogue](../../../../docs/reference/invariants.html#inv-18) entry is unchanged.
On main `4e35331bcc` the clearing engine is part of
[`SecurityPoolRepairAuction`](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol),
a clone whose closing time and REP inventory are immutable words of its binding, and
bidders call it directly. The clearing, prefix, lot and ordinal proofs of INV-18 are
unchanged. This directory binds them to the current contract and restates the storage
reads, the public history and their examples for it. The historical
[PublicView](../PublicView/README.md) and [PublicHistory](../PublicHistory/README.md)
modules stay as committed, because historical INV-54 replays import them.

## Source correspondence

[check.py](check.py) compiles the main compiler profile's sources with solc 0.8.39 and:

- pins the SHA-256 of every file in the auction's import closure, and of the `inv-18`
  catalogue entry;
- checks the typed declarations and, statement by statement, the bodies of
  `previewFinalization`, `_clear`, `_fundedLots`, `closesAt`, `inventoryAttoRep`,
  `_refresh`, both rotations, `_amount128`, `submitBid`, `refundBid`,
  `earlyRefundAttoEth`, `claimBid`, `_isBidExcluded` and `_pricePrefix`, the open-auction
  branch of `bidPosition`, the entrypoint modifiers and the call edges between them;
- checks the compiler storage layout and the Lean field definitions against it.

| Current Solidity | Lean |
| --- | --- |
| `previewFinalization` returns `clearing` once finalized, else `_clear` | `run` and `finalized_readback` |
| `_clear` requires `opened`, a cap within `targetLots` and a floor on the REP grid | `run` guards; `represented_preview` |
| `_fundedLots` reads `inventoryAttoRep()`, clone word 4 | `fundedRun` with `Bound.inventoryAttoRep` |
| `opened`, `finalized` packed at bits 160 and 168 of slot 1; terms in slots 2–4; `clearing` in slots 12–16 | `readScalars bound memory` |
| `submitBid` guards and writes | `submitWrites`, `Submission` |
| `refundBid` open branch | `refundWrites`, `Payment` |
| `claimBid` before finalization | `Claim`, `Trace.claim` |

`closesAt()` and `inventoryAttoRep()` are words 3 and 4 of the six-word clone binding,
read with `extcodecopy` from the clone's own code. They cannot change after creation;
the model takes them as the `Bound` input of every snapshot.

## Generated layout modules

The INV-51 storage proofs and the INV-54 bid-prefix reads name their mapping slots and
packed fields in `Inv51Layout.lean` and `Inv54BidPrefix.lean`. The checker generates
current copies by exact line substitution, after comparing every value with solc:
bids at slot 17, nodes at slot 19, root at slot 20, and a two-word node row. The
second 128-bit lane of slot 1 is `claimedWinningLots`. It occupies the position of the
historical `removedLots` and has the same role: zero while bidding (new rows start
zeroed and only `_refresh` and the rotations write a row, through its links, height
and `subtreeLots`), incremented along a winner's root-to-bid path only after
finalization, and read only by `_unclaimedWinningLots` in the same formula. INV-18
reads `subtreeLots`; the lane matters only as the preserved upper half of slot 1. The
historical third slot (pending and owned fees) no longer exists and its fields are
dropped from the generated copy.

## Public history

`submitWrites` follows `submitBid`'s guards in source order: the bid floor in slot 8,
`opened`, the clone deadline, whole lots within the uint128 deposit domain, the REP
grid, the maximum bid, the exclusion test against `min(targetLots, inventory / minimum)`
and the bid-ID space. The caller is `msg.sender`. The collateral pull and capital
registration follow the tree insertion. A reverting pull rolls back the whole call,
so a completed `Submission` has the modeled writes. There is no fork-time gate:
a native child fork does not stop bidding.

`refundWrites` follows the open branch of `refundBid`. There is no withdrawn-collateral
counter. Before finalization `claimBid` succeeds only for a settled bid, which
`bidPosition` reports with zero fill, so it writes only that bid's `claimed` byte.
`Trace.claim` keeps the book, the refund log and every owner and settled flag.

`Trace.history`, `Trace.refund_log_complete` and `Trace.preview_floor_order` hold for
traces with submissions, refunds and claims. [Examples.lean](Examples.lean) replays a
concrete history on the current layout, including the engine's own guards and a claim.

## Replay

```bash
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv18/Current/check.py
SOLC_039=/path/to/solc-0.8.39 python3 -B formal/solidcore/inv18/Current/test_check.py
```

The replay builds in a temporary directory, treats Lean warnings as errors and allows
only `propext`, `Classical.choice` and `Quot.sound`. The test applies source and layout
mutations and checks that the binding rejects each of them.
