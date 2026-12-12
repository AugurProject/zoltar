# INV-03 holding-fee checkpoint

At a holding-fee checkpoint, the book subtracts the difference of two fee
integrals read from its maturity index. A question subtracts a cumulative
holding fee from the units in its stored snapshot. These debits use different
operands. To carry the unit cap through the checkpoint they must agree in
aggregate, and each scheduled question must cover its own debit.

[Checkpoint.lean](Checkpoint.lean) connects the existing
[holding-index induction](../../inv04/HoldingIndex/README.md) to the
[INV-03 live book accounting](../OperandCaps/README.md).

- `materialize_after` starts with a question materialized at the opening
  clock. At the closing clock the same stored snapshot gives exactly the
  units obtained by advancing the opening materialization. The proof uses
  the question’s own stream start, clips to its deadline, and allows a
  funded or unfunded interval.
- `checkpoint_history` derives a valid book-history reduction from the
  reachable holding index. Each scheduled question covers its debit by
  its remaining stream budget. The index integral gives their sum. Live
  slots outside the schedule keep their units at the same census positions.
- `snapshot_history` constructs the closing census by materializing each
  stored snapshot at the new clock. It takes only the opening correspondence,
  schedule and funded clock observations alongside the index and book histories.
- `checkpoint_caps` carries the strict book cap and the independent cap
  for a quoted question through that transition. The quoted question may
  come from another book. The example advances from clock 3 to 8 across
  deadline 6. The scheduled slot falls from 15 units to 9, an idle slot
  retains 7, and direct materialization from the stored 19 units agrees.

The opening book history and reachable index must describe the same book
and clock. The census associates each schedule entry with its live question
and treats the other slots as fee-free for the interval. Concrete use
requires the actual snapshot fields, funded-seconds history and that census
correspondence. Finality reservations, selection of the live mint slot,
and successful evaluation of the public fee getter remain separate steps
in a universal INV-03 proof.

Run `bash formal/solidcore/inv03/HoldingCheckpoint/replay.sh` with Lean
4.36.0 and the `INV04_ARITHMETIC_CACHE` and `MATURITY_LEAN_PATH` build
inputs described in the linked holding-index package. The runner verifies
the source pins, rebuilds the three direct proof dependencies, and compares
the seven recursive axiom reports with the recorded output.
