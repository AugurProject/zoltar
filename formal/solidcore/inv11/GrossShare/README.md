# INV-11 · Gross cash from committed keyed choices

For one canonical coordinator and source, the first committed freeze fixes
the numerator cash `C` and denominator commitment `K`. For every finite
prefix of committed choices with `K > 0`, a child key's cumulative commitment
`k` is the sum of the exported commitments assigned to that key. The
coordinator's gross `parentCash` is `⌊C × k / K⌋`.

[GrossShare.lean](GrossShare.lean) projects owner, outcome, exported REP and
exported commitment records onto the actual child keys used by
[INV-12 Choices](../../inv12/Choices/Choices.lean). It connects the resulting
keyed state to [INV-11](../Inv11.lean) by proving equality of both allocation
fields. `choice_operands` specializes the result to the `mulDiv` reached by
the final committed choice, where `k` includes that choice's export.
`floor_bounds` proves both quotient inequalities. `reordering` compares two
committed orders of the same records at the same frozen source.
`grouping` allows any groups whose flattened records are a permutation of the
committed choices. It sums each group's commitment subtotal for the child
before dividing once. The executable Lean example revisits a child after
visiting a different key and checks a rounded-zero and an untouched key.

## Source and execution boundary

The boundary is a typed Solidity source projection at
`2d7e4fe31a07397960473d8efad4b83783b639b0`.

- The first committed coordinator `_freeze` may occur inside another entry
  point, including `choose`. The capital ledger checkpoints accounting, then
  `commitmentIndex.totals()` reads the active, current-retirement and
  next-retirement roots. Their commitment sum is `K`. The settlement book
  seals at the security-pool time of the native fork. The first field of
  `ledger.totals` is its remaining live cash after sealing. That field flows
  through `_collectFees(...).demandAttoEth` and the return from `sealUniverse`
  into `fork.cash` as `C`. Fee collection draws from the separate fee
  escrow. Later coordinator freezes return at the frozen flag. The
  remaining settlement availability can decrease independently of `C`.
- Take every committed `choose(source, outcome)` in order from zero
  choice accounting for the source and its child keys through the observation
  point. A choice enters the trace only after the enclosing transaction commits,
  including the child import and the preceding coordinator writes. The
  duplicate-owner guard gives owner uniqueness. The successful import gives
  positive exported commitment and REP. The record carries the actual
  exported `position.commitment`, which is independent of the exported REP,
  target and retirement fields. A reverted first freeze or choice contributes
  no record or snapshot.
- `childFor` describes the result of `_prepare(source, outcome)` for the
  fixed source. Equal keys share accounting even when their outcomes differ.
  The source projection assumes canonical coordinator, pool, capital,
  commitment-index and settlement wiring, including the capital lifecycle
  delegate. Initial branch counters must be zero, and interleaving calls must
  preserve the projected slots. In particular, the global `branches[child]`
  map requires source ownership of the relevant keys throughout the trace.
  The `prepared` shortcut alone does not establish that ownership.
- Success supplies the Solidity checked arithmetic conditions and a
  representable result from the three-argument `Math.mulDiv`. The model uses
  natural numbers and the pinned `mulDiv` floor semantics. At child settlement
  initialization the coordinator supplies `parentCash` as the gross parent
  contribution and passes repair proceeds separately. The theorem covers
  that gross amount before child funding adjustments.

The Lean proofs apply to the projected executions under these premises.
Runtime refinement of deployed storage, ABI/delegate calls, checked word
arithmetic and rollback is outside this package. In particular, common
snapshots and exports are required across comparisons. The proof does not
establish that a reordered execution will satisfy deadlines, admission or
other guards, or that moving the first freeze preserves its operands.

## Focused replay

Use a Git checkout containing the baseline, Python 3.9+, native solc
0.8.35, Lean 4.36.0 and headless Chromium (`chromium` on PATH or set
`CHROMIUM`). The script accepts absolute compiler paths and can run from
any working directory.

```sh
python3 -IB formal/solidcore/inv11/GrossShare/replay.py \
  --solc /path/to/solc-0.8.35 --lean /path/to/lean
```

Replay verifies the imported proof and checker digests, binds the live
INV-11 claim, and runs the existing typed source checks against the pinned
Solidity with native solc. The INV-11 AST checks cover the frozen operand
chain, export and gross funding handoff. The keyed trace check covers the
whole ordered `choose` body and accounting storage layout. Replay compiles
the two Lean dependencies and this composition from source in a fresh
temporary directory, treats warnings as errors, and audits each public gross
share theorem's transitive axioms. The proof imports Lean's standard library
and the two local developments. It needs no shared SolidCore cache, Bun
build, browser workflow or historical test suite.
