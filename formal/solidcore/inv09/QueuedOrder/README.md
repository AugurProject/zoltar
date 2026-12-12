# INV-09 queued export order origin

A reachable ordinary export of a live queued position carries a positive
retirement order. This includes every such export with a positive reduction.
A supplied order of zero has a real role in _create. A queued takeover split
passes zero to request a new priority for the receiver. The successful call
increments the uint64 watermark and writes the result at the new position ID.
A queued import with a zero input would also allocate an order. The ordinary
source export proved here cannot supply that input.

[Origin.lean](Origin.lean) starts at fresh index storage and inducts on
successful public boundaries. It tracks the position ID counter, raw
batch and order mappings, and order watermark. Every raw nonzero batch
has a positive order, even if the position is no longer live.

| Production path | Projected writes |
| --- | --- |
| _create from active authorization, import, split or repair move | Increment the uint96 ID and write that ID's batch. For a queued batch, take the checked uint64 increment when the supplied order is zero, or copy the supplied order and take the maximum watermark. |
| requestRetirement | Write nextBatch and allocate the next order on the same ID before syncing. |
| Takeover | Index takeover can cure via replace. The ledger reads the settled receiver slot. A split samples the source cohort before reinsertion and allocates a fresh receiver with supplied order zero. An existing queued receiver clears its old reservation and gets a new order before either position is reinserted. The final receiver replacement can clear its batch. |
| Replace, partial retire, existing repair-auction move | Reinsertion either leaves the batch and order alone or clears the batch when the retained target is fulfilled. |
| Full retire, skipped retirement, claim, cohort promotion, seal and other frames | The four projected fields stay fixed. A fully served leaf can still have a raw queued batch and historical order. The account read reports no live commitment. |

IndexCall models complete successful index calls. Completed sequences
the index calls belonging to a successful outer call. Reachable counts a
reverted outer call as stuttering. The intermediate batch assignment in
requestRetirement and the reservation clear before receiver reassignment
are internal to their respective calls.

[QueuedOrder.lean](QueuedOrder.lean) uses ChoiceCall to recover the ordinary
owner's nonzero settled slot, the raw batch behind normalized batch 1 or 2,
and the order read from that same ID. The child_copies_order theorem
selects the supplied-order arm at the new child ID. The reachable_import
theorem applies the published SettledExports.fresh_import and
SettledExports.import_step to the common source cut, and
OrderHistory.imported_accounting to the child sync. Its result joins the
projected _create key and the ReservationHistory order read at the same
child ID, supplies the exact reduction and advances the child's open
history. Freshness follows from the committed choice history and the cut
representation, including for a supplied order below the watermark.

## Remaining correspondence

- Decode each fresh production clone and identify its ledger, index and
  delegates throughout the trace. Project committed index calls in order
  at successful outer boundaries, including cure, receiver settlement,
  split or transfer and replacement in takeovers. Supply the actual
  position IDs, alias and leaf readbacks, checked arithmetic and branch
  operands for these projections. Account for other reachable index
  writers and callbacks through the frame relation, and discard every
  write of a reverted outer call.
- Link the decoded raw batch and order words to the same physical
  ChoiceCall storage. Its premises supply the successful owner
  settlement, pending guard, matching normalized payload and ordinary
  coordinator choice. The positivity theorem needs neither the source
  reservation representation nor a global key-freshness premise.
- For import accounting, supply the published common cut and suffix,
  including the cut's injective live owner bindings and represented
  reservation words. Join the coordinator payload to the canonical
  child index, the newly allocated ID, the decoded watermark, the
  initial blank order, and the successful sync and its written buckets.
  The child history records earlier choices. These premises are the
  remaining link to a concrete execution.

## Replay

From the repository root:

    python3 -IB formal/solidcore/inv09/QueuedOrder/replay.py \
      --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
      --solc /tmp/zoltar-solc-0.8.35 \
      --solidcore /tmp/inv11-replay-clean.DS6c5ojZ/core

The driver archives f1d6ec0a03 into scratch, reuses the pinned published
SettledExports dependency build, checks typed callers, batch writers,
write operands and word types, and compiles the new proof modules with
exact axiom auditing. It leaves the working tree and the supplied
SolidCore cache untouched.

## Main port status

Not yet replayed on main `4e35331bcc`. The runner rebuilds the INV-12
FreezeInventory, ExportInventory and PendingHistory dependencies, which still pin
earlier revisions and are not yet ported. Its version strings already expect solc
0.8.39; until those dependencies are ported it remains historical evidence.
