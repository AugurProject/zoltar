# INV-12 ordinary committed export and inventory

At baseline `01e67813d4`, `from_freeze` constructs
`Journal.InventoryRun` from the physical `FreezeInventory.cut` and a trace
of local execution readbacks. Its choice arm proves `Journal.validExport`
and then invokes `InventoryRun.choose`. Neither the freeze-slot witness
nor the execution constructors require an equality between an exported
commitment and a sum of pieces.

- `freeze_owner` selects the ordinary leaves that belong to an owner. Two
  selected leaves would have to use the same ledger position key, which
  contradicts the INV-09 position uniqueness proved by `FreezeInventory`.
  Live-slot coverage supplies the converse direction. The empty selection
  has zero live commitment, including when a detached retired leaf retains
  a nonzero storage word. Cohort pieces initially belong to the cohort and
  enter their bidders' live balances through delivery.
- A delivery uses the selected pre-move owner slot and leaf, then reuses
  `Journal.materialization_frame` and the INV-22 committed backing proof.
  The proof adds precisely the delivered piece to that owner's running
  total and records its bid ID. Other owners' projected live balances
  are unchanged. Pieces delivered before the freeze already contribute to
  the ordinary leaf at the cut.
- `settled_key` derives the id read by export from `_settleOwner` and
  the index claim result. `returned_position` follows that key through
  `accountOf` and the exact REP, commitment, batch, remaining commitment
  and retirement order operands of `ChoicePosition`. The coordinator's
  pledged REP guard and the committed child's import guard give positivity.
  The zero pending counter forces each registered winning piece of this
  owner to be claimed and the recorded delivery supplies its landing.
- `coordinator_event` and `coordinator_counters` carry the same owner's
  payload to the selected source/outcome's accounting event and child
  counters. `other_inventory` proves that every other owner's entire
  inventory survives the choice, including pieces still in the cohort.
  Choice drops the owner from the logical remainder while the parent
  position remains physically present.

## Remaining execution premises

The proof is conditional on the following local cut and writer evidence.
The source checks bind operands and branches to the pinned Solidity AST.
They do not construct readback witnesses from arbitrary EVM executions.

1. **Freeze and owner slots.** Supply `FreezeInventory.Roots` and
   `CohortRead` for the first committed cut, with their documented
   traversal, checkpoint and auction requirements. `FreezeSlots` binds
   position-to-node and node K/retirement reads to that index, binds each
   reached ordinary leaf back to the ledger slot keyed by its owner, and
   requires every positive ordinary owner slot to reach that same owner's
   leaf. The ghost chosen and delivered lists start empty at the cut.
2. **Positive deliveries.** Supply each `Journal.Win` for the same
   canonical auction and source ledger. Bind its engine path, bidder,
   bid ID, accepted fill and installed rate to the surviving cut piece
   and give freshness in the recorded delivery history. The sampled
   receiver slot and leaf match the pre-move storage projection. The
   committed receiver slot points to the created or merged node, with its
   resulting K equal to the INV-22 local write value. Prove commitment
   frames for the other relevant owner reads, including across any call
   suffix. No per-owner inventory sum is needed at this step.
3. **Pending-count history.** Supply a canonical registration catalogue
   with the selected auction's actual bid IDs and bidders. Its unclaimed
   registrations by owner count to the actual guard's uint64 word.
   Establish this by induction over successful registrations and first
   claims, including losing claims, and frame it on replays, unrelated
   operations and rollback. For each surviving positive piece, its
   registration exists and a set ledger claimed bit has a corresponding
   recorded positive delivery of that exact piece. The earlier cohort
   proof supplies which winning bids survive the cut. Global writer
   coverage and the catalogue-to-storage correspondence remain premises.
4. **Committed choice.** Supply the authenticated coordinator, source
   ledger/delegate and index and the child ledger selected by the
   coordinator. The source is frozen, the caller is ordinary, and both
   pre-choice bits are clear. Read the actual index claim result and the
   post-settlement owner slot, and bind the returned tuple to the
   post-settlement index operands. The projection uses the same REP, K,
   batch, retained commitment and retirement order words before and
   after the fee and retirement claim. Prove that transport through
   successful touch, preview and checked settlement arithmetic. Decode
   the same tuple across the delegate return and child import and account
   for outer commit and rollback. The coordinator import uses the
   caller's address. Source/outcome key separation, timing, checked
   coordinator accounting and full child import execution remain
   surrounding coordinator/Journal premises.
5. **Exhaustive suffix.** Classify each committed effect through the
   requested suffix as a recorded positive delivery, a same-source
   choice, or a frame of the projected owner K reads. Match the ghost
   chosen list to the committed export/choice marks. For a choice, frame
   all other owners' physical commitment reads. Failed calls must
   contribute no events or state changes. Independent Journal requirements
   for recovery and global child-slot accounting still apply.

## Focused replay

```sh
python3 -IB formal/solidcore/inv12/ExportInventory/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.35 \
  --solidcore /tmp/i50-final-apply
```

The driver accepts tool and SolidCore paths, uses temporary build output,
checks pinned dependencies and source clauses, and verifies exact Lean
axiom sets for the reported theorems. The Lean fixtures cover missing,
detached retired and live slots, a positive delivery merged into a live
position before choice, preservation of a second owner's inventory, and
rejection of a zero pending counter witness that omits a winning delivery.

## Lean 4.36 axiom delta

Under Lean 4.36 two fixture reports gain `Classical.choice`; `replay.py` pins exactly the larger sets.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv12.ExportInventory.Examples.missing_retired_live` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv12.ExportInventory.Examples.credited_child` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

`ExportInventoryExamples.lean` is unchanged, so the statements and proofs are the same. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies). It finds the axiom in an auxiliary proof inside the fixture's private `storage` definition, which reaches Lean 4.36 core: `Nat.instLawfulEqOrd` → `Nat.instTransOrd` [Init.Data.Order.Ord] → `lt_iff_not_gt_and_ne_of_antisymm_of_total_of_not_le` [Init.Data.Ord.Basic] → `Classical.not_not` → `Classical.propDecidable` [Init.Classical] → `Classical.choice`. Every other report keeps its exact Lean 4.28 set.
