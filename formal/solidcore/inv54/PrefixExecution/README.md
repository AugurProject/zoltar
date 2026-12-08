# INV-54 internal quote prefix execution

`Inv54.PrefixExecution.prefixBridge_of_represents` proves
`QuoteRead.PrefixBridge` for the full zero extension of an admitted uint96
bid ID. Its premises are a reachable auction, a packed state representing the
auction tree at the decoded root, membership of the bid in that tree, equality
of the target ID with the bid's key, and sufficient interpreter fuel.

The proof starts at the isolated internal call in `QuoteRead.observedPrefix`.
The loop keeps the original target, current cursor and accumulated lots.
Each iteration binds the packed node at the current cursor, executes the
checked `_before` function, and restores the caller's scope. The true branch
follows the left link and keeps the accumulator. The false branch adds the
left-subtree lots to the current bid's lots, adds that result to the accumulator,
then follows the right link. Both additions are checked. The equal-ID test
exits the loop, and the return adds the target's left-subtree lots.

`iterationSteps_of_metadata` proves both interpreter equations against the
generated statement, given the comparator's table entry and the two mapping
metadata records. `checked_binding` identifies both full function table entries
and the three full storage metadata records from `QuoteRead.checked`. The latter
uses native reduction of the pinned typechecker and structural recognizers.
Lean proves that each recognizer's successful test implies exact equality.
The binding and the final bridge therefore use `Lean.ofReduceBool` and
`Lean.trustCompiler` in addition to the base axioms. The symbolic iteration
and conditional bridge proofs use only `propext`, `Classical.choice`, and
`Quot.sound`.

## Fuel

- The reachable-book theorem supplies a successful model search with a bound of
  137 tests, including the final equal-ID test.
- Each unequal test passes one fewer unit to the iteration and to the
  continuation. The loop lemma assumes at least the model test bound plus an
  eight-unit reserve. The reserve covers the deepest statement path through
  the iteration block, its inner block, the comparator argument block,
  `captureReturn`, the internal call, the comparator's outer and inner
  blocks, and its return. Statement lists reuse the same budget for siblings.
  Expressions have their own syntax-derived budgets.
- Reaching `evalWhile` consumes four units across the internal call, the
  prefix function's two nested blocks, and the `whileLoop` statement. The
  resulting sufficient bound is `137 + 8 + 4 = 149`. The loop lemma reserves
  fuel even when the last test exits without executing an iteration.

The outer quote wrapper, keys without a represented member, and smaller
interpreter budgets are outside this theorem's scope.

## Focused replay

Prepare the pinned checkout using the [QuoteRead setup](../QuoteRead/README.md#focused-replay).
From the Zoltar repository root, with the same toolchain on PATH, point
`SOLIDCORE` directly to that checkout and run:

```sh
export SOLIDCORE=/path/to/solidity-lean
python3 formal/solidcore/inv54/PrefixExecution/replay.py
```

The driver reuses the QuoteRead driver, verifies the generated
lowering and checked-output digests, rebuilds the focused proof closure, and
audits the 20 PrefixExecution and 12 QuoteRead roots.

## Lean 4.36 axiom report

Lean 4.36 replaces `Lean.ofReduceBool` and `Lean.trustCompiler` with per-proof certificate axioms named `<owner>._native.native_decide.ax_<n>_<m>`. `replay.py` pins the standard axioms of every root exactly. It allows certificates only on `checked_binding` and `prefixBridge_of_represents`, the two roots that used native reduction under Lean 4.28. Each must use certificates from exactly the expected owners, `checked_binding` and `checked_present`.

Under Lean 4.36 one report gains an axiom; `replay.py` pins exactly the larger set.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv54.PrefixExecution.load_root` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

`PrefixStorage.lean` is unchanged, so the statement and proof are the same. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies). It finds the axiom through the pinned SolidCore definition `SolidCore.Solidity.Source.Context.storageField?`, which uses the Lean 4.36 core string order: `String.instLinearOrderPackage` [Init.Data.String.Compare] → `Std.LinearOrderPackage.ofLE` [Init.Data.Order.PackageFactories] → `Std.instLawfulOrderMinOfIsLinearPreorderOfLawfulOrderLeftLeaningMin` [Init.Data.Order.Lemmas] → `Classical.propDecidable` [Init.Classical] → `Classical.choice`.
