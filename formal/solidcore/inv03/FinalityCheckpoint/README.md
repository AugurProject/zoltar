# INV-03 book units after batch finality reservation

At revision `ab2fa088bf`, `SecurityPoolSettlementBook._freezeMatured` accrues fees first. If the clock exceeds the minimum finality time, it reads the maturity prefix through the preceding second, subtracts the stored prefix in unchecked uint256 arithmetic and saves the new prefix. A positive difference goes to `_reserveClaim`, whose `_releaseUnits` subtracts those units from the active book. The frozen book records that same quantity.

`indexed_history` starts with the post-fee live weights and two prefix observations over one census. Previously counted rows contribute to both words. A live row contributes to the new word when its positive deadline is strictly earlier than the clock and the minimum-time guard passes. The proof derives the modular difference and uses the existing book cap to recover its natural-number value. Removing exactly those live weights preserves the book history used by the INV-03 operand bound. Several questions may share a deadline. The example checks two simultaneous maturities, an equal-clock deadline, an unscheduled question and the minimum-time boundary.

Applying the result requires deriving both observations and the complete row census from the stored finality index and its writers, including authentication of individual reservations and rescheduling. The minimum-time early return uses unchanged book units and makes no prefix read. This package covers the unit accounting of the batch arm on successful execution. Fee materialization at its opening is addressed by the sibling HoldingCheckpoint package.

Run `bash formal/solidcore/inv03/FinalityCheckpoint/replay.sh` with Lean 4.28.0 on PATH, or set `LEAN` to its executable. Replay checks the pinned settlement source and operand proof, then rebuilds and checks the six local axiom reports.

## Individual reservation and rescheduling

`writer_read` follows the three live-input arms of `SecurityPoolSettlementWriter.writeQuestion`. The point-update model applies a uint256 delta to each prefix containing a positive deadline. Subtraction clears the old contribution on individual freeze. Same-key replacement uses one modular difference, and rescheduling subtracts at the old key before adding at the new one. The example moves seven units at deadline 3 to five units at deadline 6 and then freezes those five units, preserving an eleven-unit contribution from other rows.

`individual_reservation` composes the writer with the active book history at the selected live slot. The remaining book units plus the selected units equal the original total. Its prefix contribution disappears at every cutoff, and subsequent writes to a frozen question leave that index unchanged. Application requires the successful mature, positive, previously unfrozen arm and the same scheduled units at the materialized read and stored snapshot. The next section derives the point-update rule from decoded tree operations. An induction over the full question census remains open.

## Prefix reads after a question write

`IndexWriter.lean` connects the logical update rule to INV-42's decoded maturity tree. The update list follows the writer's branch and word operands. A reschedule executes subtraction and addition in order on successive roots. An already frozen input executes an empty list. From successful decoded calls and a valid initial tree with its zero sentinel, `live_writer_read` derives the successful prefix units at every uint48 cutoff, including zero and the deadline itself. The caller supplies the opening contribution of the selected slot and the remaining rows. The closing prefix comes from the decoded tree query. Establishing these opening conditions across every reachable settlement operation and authenticating the decoded calls against deployed execution remain separate obligations.

Run `bash formal/solidcore/inv03/FinalityCheckpoint/replay-index.sh` with the Lean and built SolidCore settings in the [INV-42 replay instructions](../../inv42/README.md#replay). It rebuilds the imported maturity proofs and checks the exact axiom reports for both endpoints.
