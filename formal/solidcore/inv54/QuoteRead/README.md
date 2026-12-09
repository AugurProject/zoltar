# INV-54 early-refund quote read

Baseline `934cff67b40c78613064bad8a9ec503fdf62c6b0`. The package replays
`earlyRefundAttoEth(uint256)` through SolidCore's checked source interpreter.
The driver compiles the pinned Solidity import closure, checks solc's
storage layout, and retains the actual entry, `_bidPrefix`, `_before` and
the referenced library bodies. It verifies separate digests for the
generated source and the checked entry, interpreter storage metadata and
internal function table.

[QuoteRead.lean](QuoteRead.lean) proves correspondence for the executable
projection of the read. The invocation uses canonical ABI encoding for an arbitrary uint256
argument. The mapping key is the entire calldata word.
`mapping_key_exact` checks SolidCore's uint256 mapping-key coercion against
the padded-key hash. `packed_field_exact` connects the interpreter's bit
range operation to the packed field projection. The quote reads the owner
and settlement byte at the same key as the minimum and the lot count.

The projection exits before division or a prefix call on the finalized,
missing-owner and settled paths. It uses SolidCore's checked division,
proves the word-level branchless `Math.min` expression computes the
natural minimum, and reads the prefix at the same key. At equality the
refund branch executes. The final multiplication uses SolidCore's checked
operation, and `eval_final_product` proves the binary expression result
given successful evaluations of its two operands on the same runtime.
`packedPrefix_rank` reuses BidPrefix on a represented, reachable tree.
`execute_quoteAt` establishes equality with the quote in QuoteCut for the
ID recovered from the committed history. `successful_cut` then identifies
the returned bytes with the amount in QuoteCut's eligibility equivalence
under the interpreter premises below.

## Remaining interpreter premises

- `InterpreterBridge` connects successful ABI entry to the executable
  projection on that same calldata and state. It still requires a general
  proof of the lowered wrapper's control flow, storage-alias and operand
  evaluation, `Math.min`/ternary/SafeCast calls, local-state threading
  and return encoding. It also transports the reached prefix call to an
  isolated execution of the same checked internal function.
- `PrefixBridge` connects the reached lowered `_bidPrefix` and `_before`
  execution, isolated on the same packed state and key, to BidPrefix. The tree-rank proof
  discharges the model's traversal result from representation and
  reachability. An interpreter simulation of the internal loop remains
  open.
- The opening, history completeness and receipt authentication premises
  of QuoteCut still apply. The source interpreter uses a fuel budget.
  Deployed EVM dispatch, gas and transaction correspondence are outside
  this package.

[QuoteReadExamples.lean](QuoteReadExamples.lean) executes the actual
lowered entry and the executable projection on packed two-bid cases.
The fixtures check opening and admission inputs against the existing
admission projection and prove the tree is reachable in the book model.
The checked interpreter starts from those packed snapshots. The cases
cover prefix equal to capacity, prefix strictly below capacity,
inventory-limited and target-limited capacity, a full-width absent key sharing the low 96
bits of the refunding bid, a settled bid and a finalized auction.

## Focused replay

Run from the Zoltar checkout with Git, Python 3.10+, Lean and Lake 4.36.0,
native solc 0.8.35, and Forge 1.5.1 on PATH. The checkout needs the Git
object for the Zoltar baseline above. The first run downloads SolidCore and
the dependencies pinned in its Lake manifest.

```sh
work=$(mktemp -d)
export SOLIDCORE="$work/solidity-lean"
git clone --no-checkout https://github.com/DarkFlorist/solidity-lean.git "$SOLIDCORE"
git -C "$SOLIDCORE" checkout --detach e35dfa436c3855f16a9ed15d251ec5c640dd4399
python3 -IB formal/solidcore/inv54/QuoteRead/replay.py
```

Set `LEAN`, `SOLC`, and `FORGE` to executable paths when using tools
outside PATH. Lake must be installed alongside the selected Lean executable.

The driver exports the pinned compiler revision and compares its files and executable bits with the
selected SolidCore checkout before building its Lake dependencies. The Python lowerer and its imports run from the
temporary export. The driver rebuilds the pinned QuoteCut import closure in a
temporary directory, checks the lowered entry and the packed fixtures,
and requires the exact axiom set for each reported QuoteRead theorem.

## Lean 4.36 axiom delta

Under Lean 4.36 three reports gain `Classical.choice`; `replay.py` pins exactly the larger sets.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv54.QuoteRead.packed_field_exact` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv54.QuoteRead.blocked_returns_zero` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |
| `Inv54.QuoteRead.execute_quoteAt` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The statements are unchanged. The migration only renames lemmas that Lean 4.36 deprecates (`if_pos`, `if_neg` and `if_false` to `ite_eq_left`, `ite_eq_right` and `ite_false`); Lean 4.36 reports every one of these lemmas, old and new, as depending on no axioms. A provenance probe compiled against the replay's own build walks the constants used by each declaration's type and value (including theorem bodies) and finds the new axiom in Lean 4.36 core:

- `packed_field_exact`: `Nat.instLawfulEqOrd` → `Nat.instTransOrd` [Init.Data.Order.Ord] → `lt_iff_not_gt_and_ne_of_antisymm_of_total_of_not_le` [Init.Data.Ord.Basic] → `Classical.not_not` → `Classical.propDecidable` [Init.Classical] → `Classical.choice`.
- `blocked_returns_zero` (through the definition `blocked`) and `execute_quoteAt`: `BitVec.instLinearOrderPackage` [Init.Data.BitVec.Package] → `Std.LinearOrderPackage.ofLE` [Init.Data.Order.PackageFactories] → `Std.instLawfulOrderMinOfIsLinearPreorderOfLawfulOrderLeftLeaningMin` [Init.Data.Order.Lemmas] → `Classical.propDecidable` → `Classical.choice`.

Every other report keeps its exact Lean 4.28 set.
