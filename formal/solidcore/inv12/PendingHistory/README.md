# INV-12 pending repair-bid history

`History.account` derives the owner's pending count from an initialized
engine book and capital ledger at baseline `0d3cbe291c`. Each committed
submit adds the returned engine bid ID to the catalogue for the same
bidder whose ledger word increases. The proof derives ID uniqueness and
the clear claimed bit of a new ID from the initialized book and preceding
writes. For a first materialization it uses the owner read from the
canonical auction's bid position. Setting that ID's bit removes exactly
one outstanding entry from that owner's count, including when the fill
is zero. A positive first claim also records the committed INV-22
delivery. The duplicate guard preserves the accounting, and rollback
keeps the previous projections and delivery history even if a failed
outer call executed some writes before reverting.

`pendingAtExport` supplies `ExportInventory.Pending` at the ordinary
export guard. It derives the catalogue membership from the engine owner
read and its count from the ledger counter. For each claimed positive
cut piece, it retrieves a recorded delivery of that same piece and
carries its ID into the export inventory's delivery list.
`ExportInventory.from_freeze` then supplies the existing inventory and
export commitment proof. The history does not take a count equality or
an owner commitment sum as input.

The kernel-checked fixture registers three bids across two owners. The
first owner claims one zero-fill bid and materializes one positive
delivery, then repeats the winning claim. It also includes a reverted
call. The ordinary export reads a zero counter for the first owner and
imports REP 7 and commitment 3. The second owner still has one
outstanding bid and retains commitment 9 in the inventory.

## Execution correspondence still required

- Project the engine book, its bid-count word, and the ledger's packed
  owner counter and claimed-bit mapping from the actual execution.
  Start from fresh storage with zero words and no recorded bids. Resolve
  the coordinator's selected auction and its engine for the ledger's
  universe. Registration must use the auction caller for both the
  returned engine registration and the ledger increment. Claims and
  export must read and write the same ledger through its delegates,
  including when a third party calls materialize.
- Classify each outer transaction or committed batch iteration into the
  local cases. Supply checked arithmetic, frame evidence for unrelated
  calls and writes, and rollback at the outer commit boundary. The
  compiler checks bind explicit writer sites, field layout and source
  call paths. Lifting a concrete trace also requires ruling out
  aliasing, writes through other storage paths and effects outside the
  projected calls.
- Supply the pointwise clearing and freeze reads. A zero-fill read
  before finalization requires permanent exclusion through clearing.
  A positive claim must carry the same bid ID, owner, accepted lots and
  installed piece as its committed Delivery witness. At export, bind
  each surviving cut piece to the canonical engine owner and its
  positive fill. Align the recorded deliveries for those pieces with
  the delivery IDs in the FreezeInventory/ExportInventory suffix.
  These joins allow claims before freeze without treating them as
  deliveries of pieces that still remain in the cohort at the cut.
- Bind the ordinary export's guard to the actual packed word for the
  exporting owner on the same ledger. The existing physical index,
  settlement, coordinator and child-import premises of ExportInventory
  still apply.

## Replay

```sh
python3 -IB formal/solidcore/inv12/PendingHistory/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35 \
  --solidcore /tmp/i50-final-apply
```

The driver checks pinned inputs, uses native solc for the AST and
storage layout, builds the required Lean imports in a temporary
directory, and compares the exact axiom report for each exported proof
and the fixture.
