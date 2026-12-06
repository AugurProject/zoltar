# INV-03 book units after batch finality reservation

At revision `ab2fa088bf`, `SecurityPoolSettlementBook._freezeMatured` accrues fees first. If the clock exceeds the minimum finality time, it reads the maturity prefix through the preceding second, subtracts the stored prefix in unchecked uint256 arithmetic and saves the new prefix. A positive difference goes to `_reserveClaim`, whose `_releaseUnits` subtracts those units from the active book. The frozen book records that same quantity.

`indexed_history` starts with the post-fee live weights and two prefix observations over one census. Previously counted rows contribute to both words. A live row contributes to the new word when its positive deadline is strictly earlier than the clock and the minimum-time guard passes. The proof derives the modular difference and uses the existing book cap to recover its natural-number value. Removing exactly those live weights preserves the book history used by the INV-03 operand bound. Several questions may share a deadline. The example checks two simultaneous maturities, an equal-clock deadline, an unscheduled question and the minimum-time boundary.

Applying the result requires deriving both observations and the complete row census from the stored finality index and its writers, including authentication of individual reservations and rescheduling. The minimum-time early return uses unchanged book units and makes no prefix read. This package covers the unit accounting of the batch arm on successful execution. Fee materialization at its opening is addressed by the sibling HoldingCheckpoint package.

Run `bash formal/solidcore/inv03/FinalityCheckpoint/replay.sh` with Lean 4.36.0 on PATH, or set `LEAN` to its executable. Replay checks the pinned settlement source and operand proof, then rebuilds and checks the six local axiom reports.

## Individual reservation and rescheduling

`writer_read` follows the three live-input arms of `SecurityPoolSettlementWriter.writeQuestion`. The point-update model applies a uint256 delta to each prefix containing a positive deadline. Subtraction clears the old contribution on individual freeze. Same-key replacement uses one modular difference, and rescheduling subtracts at the old key before adding at the new one. The example moves seven units at deadline 3 to five units at deadline 6 and then freezes those five units, preserving an eleven-unit contribution from other rows.

`individual_reservation` composes the writer with the active book history at the selected live slot. The remaining book units plus the selected units equal the original total. Its prefix contribution disappears at every cutoff, and subsequent writes to a frozen question leave that index unchanged. Application requires the successful mature, positive, previously unfrozen arm and the same scheduled units at the materialized read and stored snapshot. The next section derives the point-update rule from decoded tree operations. An induction over the full question census remains open.

## Prefix reads after a question write

`IndexWriter.lean` connects the logical update rule to INV-42's decoded maturity tree. The update list follows the writer's branch and word operands. A reschedule executes subtraction and addition in order on successive roots. An already frozen input executes an empty list. From successful decoded calls and a valid initial tree with its zero sentinel, `live_writer_read` derives the successful prefix units at every uint48 cutoff, including zero and the deadline itself. The caller supplies the opening contribution of the selected slot and the remaining rows. The closing prefix comes from the decoded tree query. Establishing these opening conditions across every reachable settlement operation and authenticating the decoded calls against deployed execution remain separate obligations.

Run `bash formal/solidcore/inv03/FinalityCheckpoint/replay-index.sh` with the Lean and built SolidCore settings in the [INV-42 replay instructions](../../inv42/README.md#replay). It rebuilds the imported maturity proofs and checks the exact axiom reports for the index and history theorems.

## Successive writes from the empty root

`writer_history_model` derives the tree model, zero sentinel and sum at every cutoff by induction from the empty maturity map. A new question starts with zero indexed weight. Each successful writer updates the selected row in the same list, or removes it on individual reservation. A reverted sequence retains its entry store. The list records indexed contributions, so a batch reservation can leave already-counted rows in the index. The proof uses the intermediate model and storage frame returned by the decoded operations for the next induction step.

`pending_edit_preserves_cut` proves that changing a pending schedule preserves the actual units read at an earlier cutoff. Its guard permits an unscheduled key, a later deadline, or removal of the new contribution upon freezing. Application still requires identifying the selected list slot with the question snapshot that the settlement writer reads. The batch reservation also needs the stored finalized-prefix word to correspond to the appropriate earlier cutoff.

`batch_from_history` combines this writer history with the batch reservation proof. Given the stored earlier prefix read, the post-fee book weights and two ordered cutoffs, it classifies each indexed row by deadline. Previously counted rows contribute to both reads. It derives the closing query and removes exactly the newly due weights from the active book. The two cutoff arguments are the inclusive keys read by the index; the closing settlement clock is one second after the closing key. The initial freeze with a zero prefix and minimum-time early returns still require their source branch selection.

## The book's saved prefix

`saved_batch` derives the earlier prefix read used by the subtraction from the history of the book's `finalizedUnitsPrefix` field. A fresh book starts at zero. An active checkpoint records the units from the returned maturity prefix, including when the difference is zero. Pending edits preserve that read at its old cutoff. A child copies its sealed source's root and saved word and takes the source clock as its minimum. The early-return and reverted paths retain the previous word. The cutoff associated with the saved word is tracked in the proof history.

The fixture schedules seven units at deadline 3, records the first reservation at clock 4, copies its prefix to a child, and checks the child's early return at clock 4. At clock 5 the next decoded read still returns seven units, giving a zero debit. The history describes the projected fields and requires chronological cutoffs, correct pending keys for each writer, the post-fee book weights, and the actual source branch and copy operands. The proof does not establish those premises for every public settlement call.

## Question snapshot identity

`QuestionSnapshot.lean` follows a single book's question root from an empty registry. Each writer reads the prior snapshot ID for the full question key, increments the checked uint64 snapshot counter, writes the deadline, units and frozen-book ID at the fresh index, and installs that index with the decoded question-map setter. `snapshot_lookup` derives a bound on every reachable pointer and proves that a fresh snapshot write preserves every other question's stored fields. `reached_snapshot_setter` derives the tree-validity premise for the next setter from the preceding writes. The example installs a seven-unit snapshot at deadline 3 and checks that any distinct question still reads the vacant snapshot.

For the writer's previously unfrozen arm, `selected_index_write` uses that same question lookup to identify the subtraction operands of the decoded maturity update. The caller supplies the opening index contribution of the other questions. A complete settlement history must still join the immutable question snapshots to the finite live-weight census and fee materialization, account for shared roots across books, and establish the writer's frozen-status selection from the stored pointer or frozen-history lookup.

## Materialized weight of a scheduled question

The snapshot history carries the holding-fee rate, start and stop times alongside the units and finality deadline. Mint and individual finalization preserve the rate; redemption scales it by the remaining share fraction. Stream replacement checks the requested rate against the prior deadline and normalizes its stop. Scheduling finality first replaces the stream with zero. Induction therefore gives `scheduled_no_stream`: every snapshot with a positive finality deadline has a zero rate.

`scheduled_freeze_read` reads that same stored snapshot for the question's materialization and the maturity writer's individual removal. Materialization returns its stored units, and the decoded removal leaves exactly the other rows' contribution at each cutoff. The example charges 15 units on an active stream and shows that the remaining 10 stay fixed after scheduling. The public-call bridge still needs the actual write operands, including the units after any resolution fee, and the opening correspondence for the other rows.
