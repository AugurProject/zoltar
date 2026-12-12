# INV-10 receiver writer history

Baseline main `4e35331bccf864d51559617cd82986ab517b20bc`, compiled under the main 0.8.39 profile through the shared `compile_closure` in [../replay.py](../replay.py). Main has no formal tree, so this replay's proof inputs are pinned by content in [../dependencies.sha256](../dependencies.sha256). On main the claim path is `claimRepairAuctionBids` → delegate `claimBid` → auction `claimBid`, which owns the claimed flag; claim fees come from the cohort's per-lot accumulator.

[ReceiverHistory.lean](ReceiverHistory.lean) follows a selected live position
from its birth. The induction carries its numeric batch, current threshold,
accepted report and clock. Each projected writer derives a row in the
resulting tree and preserves the bound of its effective stamp by the report
epoch. Epochs need not increase at every writer. In particular, the fresh
distress merge writes the predecessor epoch to both clock fields before a
subsequent report can recover the leaf.

`birth_valid` consumes the storage writes proved by
[BirthWrites](../BirthWrites/README.md) for ordinary authorization or a
distinct takeover receiver. `seal_valid` starts the imported history using
the import insertion and the fresh-or-expired seal. `Step.accept` visits the
actual active, current or next batch and applies the lazy suffix write at
the threshold in effect at that step. `latest_after_healthy` derives the
effective latest stamp immediately after a healthy acceptance, independent
of the leaf's previous mutation epoch. A clear independently advances the
mutation epoch to the current report epoch.

`selected_receiver` looks up the recorded bidder's indexed ID and decodes
the raw leaf and ancestor tags along its physical path. The path theorem and
ID uniqueness derive the touched observation and effective clock. The
storage correspondence requires the raw path and the independent position
and penalty fields. It supplies no equality for the effective observation.
`winning_credit` extends the history through the cohort edit and the
receiver detach and reinsertion. `winning_receiver` connects the derived
clock to [ClaimComparison](../ClaimComparison/README.md)'s public claim
writes and owner read. `winning_fresh_timing` applies the exact
matched-principal comparison to the derived clock when it equals the latest
report epoch. The actual merged owner reads zero elapsed time and zero
paid penalty at the claim. At any common later timestamp, the same principal
vests no faster than in the bidder-alone clock model for the same winning bid.

`winning_birth` starts a batch-zero history at the ID returned by the first
standalone winning claim. It models insertion with a zero leaf stamp and
then the epoch overwrite from the touched cohort. The public claim write
ties that clock to the index entry and the bidder's owner slot to the same
ID. `standalone_then_merge` uses that birth and the intervening writer history
to derive `Valid` after a later winning merge into that ID even when the
cohort epoch pair differs from ordinary allocation.

`Transfer` describes one ordered writer for both selected IDs. Same-batch
execution detaches the receiver from the source-pruned root. Distinct-batch
execution detaches from two independent roots. The cohort guard then forces
the original receiver to be active. `transfer_distinct_batches` checks both
destinations for a live queued source. If the retained target is met, both
IDs land in the receiver-pruned active root, with the source inserted first.
Otherwise the source stays in its own pruned root and the receiver enters
its separate pruned root. The fixture checks both branches with surviving
leaves in both original roots and independently checks the two paths after
convergence.

Both positions share the index report at transfer entry. Both resulting cursors retain that report.
`transfer_then_claim_and_recovery` follows both live IDs from that shared
writer to separate successful winning-claim checkpoints and subsequent
healthy recoveries. Each claim uses its own selected path and writes its
own merge clock, then the later committed read reselects that same ID.
Each trace derives the same observation and auction timing guarantees as
`same_price_exclusion`.

`same_price_exclusion` independently reads the original and final committed
owner slots and derives that both select the same surviving ID. After an
accepted healthy report, a read at the original price either has zero
observation, auction start, and elapsed time, or has an observation epoch
strictly greater than the original report epoch. A fresh-distress credit
can lower the effective stamp to the predecessor of its report, so the
later adverse observation can be the recovery epoch itself.

`history_timed` preserves nondecreasing observation timestamps and bounds
the auction floor through every represented writer, including threshold and
batch changes. An accepted report or repair credit advances the tracked write
time weakly. Other writers preserve the report timestamps and floor.
`history_keeps_time` preserves earlier timestamp entries. In the distressed
case the original owner’s auction start is at most the recovery timestamp,
which is at most the later observation timestamp. The later owner’s auction
start is the maximum of that observation timestamp and the later floor.
Both inputs are bounded by the later read timestamp, so elapsed time is
exactly the difference. Strict epoch order permits equal timestamps in the
same block.

`recovery_rekey_fixture` accepts a healthy report, rekeys the live position,
and accepts the original adverse price at the new threshold. It derives
observations 1 and 3. With zero delay the three reports share timestamp 10.
With positive delay each report advances time. In both cases the later
observation timestamp is the auction start and the committed read reports
five seconds elapsed.

## Successful writer branches

| Source | Selected live position in the projection |
| --- | --- |
| `_create`, `importPosition`, `sealImports` | Birth writes and the import seal establish the first row. The original fixed-threshold first-observation and timestamp results remain in FirstObservation and BirthWrites. |
| `observeHealthy`, `restartLiquidationClock` | The report increments and records the observation time. The suffix advances the path stamp only at a qualifying threshold. The separate restart changes only display timing. |
| `_touch`, fee-only `claim`, balancing, another ID's writes | Push and edit frames preserve the effective row. Balancing on insert and remove uses TreeClock. Updating fees or a different root is a stutter. |
| `requestRetirement`, `_promote` | FirstObservation's detach/move derives the same stamp in the next root. Promotion changes the traversal labels and leaves the numeric batch and tracked row intact. |
| `replace`, residual `split`, live `transferTo`, partial `retire` | Detach identifies the selected row by ID, then reinsert uses the touched stamp at the new threshold. The retained-commitment condition selects the active batch or preserves the old batch. A partial retirement retains the old threshold. For `transferTo`, both detaches precede reinsertion. A live source remainder enters its destination first, followed by the receiver. The same-batch path fixture keeps a third leaf between the new thresholds. Reversing the inserts changes the receiver path from `[true, true]` to `[true]`. Not-retiring and blocked retirement project to a stutter or touch and promotion. |
| `cure`, ledger `_replace`, lifecycle `_replaceAndClear` | The already-supported branch clears directly. A skipped or zero cut preserves the row. A positive residual cut rekeys, then applies the mutation stamp when the residual is supported. Ledger and lifecycle clears use their respective source price guards. |
| `takeover` | The penalty write uses the pre-cure adverse observation and paid amount, and changes only the penalty fields. A cure-only return skips that write. Source transfer and receiver replacement are separate projected writes, with their own subsequent clear guards. |
| `moveRepairAuctionShare` and delegate claim clear | Same-batch cohort exhaustion or residual reinsertion preserves the receiver through `cohort_frame`. The distinct-batch case uses a stutter. After detach, TreeClock's post-insertion stamp write and CommittedClaim's clock select fresh distress, preservation or the fresh-price clear. The bidder-alone allocation and cohort history come from the earlier claim proofs. |

## Proof boundary

The Lean relation is a manual projection of successful source execution.
Replay binds ordered Solidity clauses and recompiles the imported proofs.
There is no theorem extracting the full trace from ledger or EVM execution.
The projection supplies each ordered writer and branch operand, including
the pre-cure cursor for a takeover penalty, the transfer commitment and retained targets before subtraction, and the
root of any untouched active destination before the insertions. The
standalone birth takes the active root after the cohort edit. A selected live leaf
that is fully retired or exhausted stops the trace. Owner settlement and
a later allocation use a separate birth. Failed, zero-fill and repeated
claim paths remain in the earlier public claim model. Global batch and
tree validity, unique IDs, parent pointers, bounds and branch admission
are storage and successful-execution premises.

The comparison still needs the cohort's independent history and timing
premises, exact winning fill, a live receiver, and the health and threshold
conditions. The statement of latest health concerns the clock produced by
the writer trace. The sealed and operating report correspondence is
required for each acceptance, including reports with repeated prices or
timestamps. The two committed reads in `same_price_exclusion` require
independent raw storage correspondence at their respective checkpoints.
The timing proof takes the initial timestamp order and floor bound, the
weak ordering of accepted-report and repair-credit write times, and the
bound of the tracked write time by the owner read timestamp as premises.
The tracked time covers these auction timing writes.

## Scoped replay

```sh
python3 -IB formal/solidcore/inv10/ReceiverHistory/replay.py \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
  --solc /tmp/zoltar-solc-0.8.39
```

This checks pinned source and imported proof files, binds the writer
clauses, compiles in an isolated directory and requires the exact axiom set
for each local theorem. It runs only the dependencies of ReceiverHistory. Run it in a checkout of the
implementation baseline containing this package. The inherited source binder
pins the complete catalogue file, including entries outside INV-10.

## Lean 4.36 axiom delta

Under Lean 4.36 three reports gain `Quot.sound`; `replay.py` pins exactly these deltas.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv10.ReceiverHistory.birth_valid` | `propext` | `propext, Quot.sound` |
| `Inv10.ReceiverHistory.detach_selected` | `propext` | `propext, Quot.sound` |
| `Inv10.ReceiverHistory.transfer_rows` | `propext` | `propext, Quot.sound` |

The axiom enters through Lean core: `Lean.Grind.instIsPreorderNat` (`Init.GrindInstances.Ring.Nat`) → `Lean.Omega.combo_sat'` (`Init.Omega.Constraint`); `detach_selected` and `transfer_rows` reach it through `Inv10.TreeClock.mem_remove`. The chain was reproduced by compiling a provenance probe that walks the constants used by each declaration's type and value (including theorem bodies) to the axiom. The migration's tactic edits are axiom-free, and the statements are unchanged.
