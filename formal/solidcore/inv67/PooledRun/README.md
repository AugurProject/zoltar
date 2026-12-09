# INV-67 pooled maturity runs

`deposits_of_zero_opening_cash` proves that at every finite prefix of a mixed
run, cumulative raw payouts plus the sum of the actor's current individual
raw quotes is at most cumulative raw deposits. The opening active book has
zero raw cash, and the actor holds zero shares in opening frozen tranches.
Opening escrow and opening frozen cash may be positive.

`Run` interleaves ordinary funded active mints and burns, funded
`freezeMatured` reservations and burns from a selected pooled tranche. A
reservation partitions the active question list and moves the selected
questions, with their units, supply and actor holdings intact, to one fresh
tranche. The residual book keeps the other questions. Post-step active
well-formedness is supplied at each boundary, as in `Combined.Run`.

The accounting budget is raw active cash plus the sum of each tranche's
single quote for its aggregate actor claim. `Combined` supplies the ordinary
active cash and escrow identities and bounds the active quote sum.
`PooledFrozen` bounds the sum of individual frozen quotes by the tranche
budget and charges each frozen burn against that budget. Opening frozen
budgets are zero when opening holdings are zero.

The reservation uses `Inv07.Current.reservation` with both the caller's
`carryDust` flag and the funding predicate set. For a partial reservation
the pool receives the scaled release value divided by `UNIT_SCALE`, rounded
down. The fractional remainder joins the existing carry, and each whole raw
unit of that sum goes to escrow. The active book loses the pool's cash and
this escrow transfer. A full reservation moves all active cash and units,
clears carry and resets the active funding target to 1:1.
`reserve_accounting` proves the cash and unit identities from these formulas.
The new pool budget is at most the cash transferred to it.

## Concrete projection

The correspondence is for successful calls on one operational, unsealed
source book with funded releases and unchanged fee amounts during the
modeled calls. Match raw cash, escrow and carry, scaled units and funding
targets, and the actor's complete-set holdings and outcome supply. Supply
the active well-formedness witnesses. The active quote sum uses the ordinary
active route at the projected clock. Match that route when applying the
bound to public quotes. Calls that move fees or change claim routes outside
the modeled operations require additional transitions.

For a pooled reservation, take the question and book accounting inputs
after `_accrueFees`. Use the security-pool timestamp passed to
`_freezeMatured`, its preceding book timestamp, the block timestamp and the
book's `minimumFinalAfter`. The source reads the deadline prefix at
`timestamp - 1` and subtracts the old `finalizedUnitsPrefix` modulo
`2^256`. Supply those two stored/index values. The previous cutoff is the
greatest key in the prior `frozenRoot` history, or zero when it is empty.
With the new entry appended at `timestamp - 1`, a tracked question routes
to that entry exactly when its explicit stored frozen ID is zero and its
stored deadline is strictly above the prior cutoff and strictly below the
timestamp. A zero deadline never selects a question. An explicit frozen ID
takes precedence over history lookup.

Supply the partition and show that the modular prefix delta equals the
sum of the selected questions' scaled units. This requires matching the
deadline index, its writer updates for scheduling and explicit
finalization, and the prefix already consumed by previous freezes. Match
the indexed weights to the materialized question weights at the checkpoint.
Include every contributing position in the cohort, representing positions
with no actor holdings by zero held shares. The equality is a
`Checkpoint.Selects` premise supplied from the concrete histories. It is
not inferred from the timestamp test alone. Match the appended ID to the
new stored `FrozenBook` for the same source book, and match later frozen
burns to stable, disjoint question positions routed to their selected
tranche. The inherited source binders check these calculation and routing
clauses. At every freeze, the post-accrual inputs must agree with the preceding
modeled state. Each successful step must leave the active book funded and
well formed, as required by `Run.snoc`. The outstanding amount in
`State.quote` sums active and frozen quotes at that single endpoint.
The settlement `topUp` caller performs a separate repair after freezing;
the mixed trace covers the freeze subcall.

## Replay

From the repository root, run

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 bash formal/solidcore/inv67/PooledRun/check.sh
```

The checker rebuilds the source-bound dependencies in scratch space and
audits the exported theorems with Lean 4.36.0.
