# INV-04 holding fee index

`HoldingIndex.lean` proves that a reachable modeled fee-rate root yields
the same holding debit as summing the losses of its materialized live
slices. The model starts with fresh storage and an empty index. A list
position identifies a live question slot in the projection. Insertions,
removals and replacements update that slot and the root together.
Replacements cover a single signed update at an unchanged bucket and a
removal followed by an insertion when the bucket moves. A zero delta
keeps the root. Expired streams contribute to the index until replaced
or removed.

Each nonzero rate contributes its rate and rate times absolute fee end.
The proof consumes INV-42's `MaturityCombined.inclusive_update` for the
reached writes to the persistent root. Induction recovers the modular
total and every inclusive prefix from the slice list. Positive grid
granularity makes the cutoff test equivalent to end at or before the
clock for aligned positive-rate ends. The rate cap and end horizon
recover the natural-number values from the residues. The resulting
integral is the sum of rate times the lesser of clock and end, and is
below 2²⁴¹ even when the clock is beyond the horizon.

`reachable_debit` gives the exact difference over a funded checkpoint
and zero debit in the paused or same-clock case. It also proves that the
sum of the remaining materialized units plus the debit equals the
previous sum. `indexed_debit_from_stored` gives the same equality for
differences of lazy debit at the two clocks. It takes the stream starts
and a monotone funded-seconds function with the specified slope on the
checkpoint interval. `replace_schedule` uses Current's fee budget
lemma to preserve slice validity when installing normalized stream
fields at an already checkpointed clock.

## Required cash

The checkpoint proof derives `Current.holding_writer` using the exact
indexed debit and reachable slice accounting. `required_cash_queries`
therefore carries Current's least-cash and helper-fit results through
every prefix of the modeled history, including after an indexed
checkpoint. `checkpoint_queries_agree` proves that substituting the
slice sum for the indexed debit gives the same result for each query.
For either read, write `u` for the book's stored active units,
`n/d` for the selected target, `r` for the selected carry and `S = 10^9`.
The returned value is the least raw cash `c` satisfying

```text
u * n + r * d ≤ (c * S) * d
```

- `requiredCash` uses the ordinary target and stored fee carry.
- `requiredForkCash` uses the source book's units and zero carry. A nonempty
  book with `cashAttoEth >= requiredCash(bookId)` selects gross cash times
  `S` over active units, including while fee accrual is paused. Other
  books select the inherited target.

Both denominators are positive, both scaled intermediates are below
2¹⁵⁹, and both raw results are at most 2¹²⁸ − 1. The proof also gives
the exact 256-bit fit premise for the historical helper on each input.
Both views use stored state at the last checkpoint. The theorem concerns
the resulting queries after modeled updates, with no pending fee accrual
performed by either read.

## Correspondence boundary and replay

The proof takes reached index-write witnesses at the existing INV-42
decoded-execution boundary. Non-holding operations supply their Current
writer and local slice obligations, including inclusion of the live
slice weight in the book. Clock steps take the funded mode and the
successful net-cash guard as inputs. The stored-debit result assumes the
stated funded-seconds semantics. The model does not reconstruct the
Solidity question map, fee-mode map, or whole-call execution from
storage and calldata. The baseline pins cover the corresponding
settlement and maturity-map sources, and the historical helper evidence
remains in Current.

Run from the repository root with the pinned Lean 4.36.0 executable and
the existing compiled dependencies.

```sh
LEAN=/path/to/lean \
INV04_ARITHMETIC_CACHE=/path/to/current-arithmetic-cache \
MATURITY_LEAN_PATH=/path/to/maturity-cache:/path/to/solidcore-and-dependency-modules \
  bash formal/solidcore/inv04/HoldingIndex/replay.sh
```

The arithmetic cache supplies `Inv04Constants`, `Inv04Arithmetic`,
`Inv66Source` and `Inv66`. The colon-separated maturity path supplies
`MaturityInitial`, its transitive INV-42 imports and their SolidCore and
Lean package dependencies. The replay verifies the source pins from
`f244fadbfe`, recompiles Current and checks the new proof in scratch
space. It trusts the existing cache provenance and permits the compiler
axioms inherited from INV-42's native proof check.
