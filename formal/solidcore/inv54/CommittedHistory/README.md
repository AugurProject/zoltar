# INV-54 committed history

At baseline `df6eec285c`, [the catalogue](../../../../docs/reference/invariants.html#inv-54)
equates immediate early-refund eligibility with zero fill at the original
maximum raise and floor zero. It also requires exclusion to persist across
further admissions, smaller raise limits, and higher floors.

[Inv54CommittedHistory.lean](Inv54CommittedHistory.lean) proves both clauses
for one engine, one full bid ID, and one committed public history. The quote
is a cut in that history. `BidOrigin` identifies the admission that assigned the
ID. `Continuation.track` replays submissions and refunds after the admission
and after the quote. Fresh counters keep later admissions from reusing the ID.
The represented tree yields the same bid minimum and lot count at each cut,
while the transition frames preserve the owner. Refunds can change settlement
and leave the raw tree intact.

- `catalogue` reads `earlyRefundAttoEth` from the open snapshot and runs
  the fresh engine preview at the engine's stored target and floor zero.
  At this quote cut the bid has a nonzero owner and is unsettled. It may
  settle later in the committed history before the final position read.
  Both use the packed prefix derived from the tree. The quote is positive
  exactly when the bid's interval contributes zero lots to that preview.
  Every later cap up to the original and every natural floor still give zero
  fill for an excluded bid in the extended raw book.
- `committed_position` consumes the observed engine call and the successful
  finalization run at the endpoint of that same history. Finalization writes
  the clearing and preserves the bid row and the prefix traversal. The
  finalized position returns the original owner and zero lots when the open
  quote was positive, including when a refund has since settled the bid.
- `controller_committed_position` uses INV-18 committed closing accounting
  to identify the same call's cap and floor with the controller's deadline
  operands and its timestamp with the recorded occurrence.

## Source correspondence

The proof inherits [PublicHistory](../../inv18/PublicHistory/README.md)'s
projection of a successful opening, admissions and early refunds onto packed
snapshots, local tree and row writes, controller routing and guards, and
committed collateral pulls and sends. The trace must include the order-relevant
committed operations through the first successful opened finalization.
The quote comes from a fresh started snapshot with a positive grid and lot
value and the opening target-times-lot bound. Its actual read must use that
snapshot and full ID. The admission supplies the nonzero quote divisor and
the escrow bound for the checked refund amount. The interval projection uses
natural arithmetic on the raw book and the recorded clearing. The position theorem
projects the owner and filled lots of `previewBid`.

The [committed close](../../inv18/CommittedClose/README.md) premises identify
the auction, engine, controller, deadline, oracle, and capital observations.
The commitment witness is keyed by auction, occurrence, calldata, timestamp,
and pre- and post-write snapshots. The engine/controller execution must match
the modeled run and commit, including transfer success and rollback behavior.
The position caller must observe that committed engine snapshot. The mapping
base must correctly represent the padded Solidity keys, and the bid and node
cells used by the finalization readback must be disjoint from the scalar
write cells. ABI decoding, concrete execution, and gas remain correspondence
premises.

## Focused replay

Use Python 3, Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
python3 -IB formal/solidcore/inv54/CommittedHistory/replay.py
```

Replay compares the exact catalogue wording and inherited Lean sources with
the baseline, checks the Solidity source and storage bindings, and rebuilds
the import closure in temporary storage. Warnings fail the build, and the
named proof and example roots must report only Lean's standard allowlisted
axioms. The [examples](CommittedHistoryExamples.lean) use the
[shared two-bid fixture](../../shared/fixtures/TwoBidAuction.lean). Its first bid requests one lot,
initially receives one lot and has a zero quote. A cheaper admission displaces
it, producing a full quote of 100. Its refund commits after the deadline and
the later close at cap 1 and floor 63 still reads the original owner with zero
lots. A separate cancellation at cap and floor zero checks the same readback.
A third path starts with the same full quote, admits a new bid at 21, and
rotates the root. Finalization still returns owner 9 and zero lots for bid 1.
