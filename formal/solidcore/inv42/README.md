# INV-42 | Order of maturity updates

Replay pins the bytes of the [INV-42 catalog entry](../../../docs/reference/invariants.html#inv-42), [SecurityPoolMaturityMap.sol](../../../solidity/contracts/statoblast/SecurityPoolMaturityMap.sol), and its full Solidity import closure (Math, SafeCast, and Panic). The maturity map has the same digest as the source used by the decoded maturity proofs. The checker works from a source snapshot, including one without Git metadata.

| Clause | Lean evidence |
| --- | --- |
| Timestamp zero preserves the exact root and every query, including with nonzero deltas | `zero_key` returns the identical store and full uint64 root. Identical query inputs preserve point, prefix and total results. `add_refines_public` connects the public-word model to INV-17 on zero-extended node IDs. |
| Positive uint48 timestamps add units and correction independently modulo 2²⁵⁶ | `prefix_update` specializes INV-17’s inclusive-update law. `independent_residues` gives the separate modulo formula for each component. `point_update` adds the pair at the matching deadline only. |
| Point, inclusive-prefix and total queries | `get_sound` verifies the compressed-radix path against the sum of entries at the key. INV-17's `Model.pinned` gives the inclusive-prefix pair. `total_sound` gives the units of the sum of all entries, including at the empty root. |
| Arbitrary permutations of the same keyed deltas | `Runs.accumulates` adds the scheduled entries to the initial prefix, preserving duplicate updates. `Runs.permutation` proves equality of all three query observations across successful executions. |
| An update followed by its additive inverse | `Runs.inverse` uses independent modular negation of the two words and proves restoration of all three observations. |
| Old roots remain queryable | `Runs.retained` composes INV-17 allocation frames across a successful suffix and preserves all three queries at any previously modeled root in the shared store. It applies to intermediate roots by taking the suffix from their own snapshot. |

The sequence theorems compare query results. Positive updates can allocate different IDs in different execution orders.

## Model and refinement premises

- The sequence theorems start from an INV-17 `Model` at depth 25 with a zero sentinel row. `SplitModel.initial_model 24` supplies the empty starting model. The same premise applies to a retained root in the initial store for a suffix.
- The update and sequence theorems quantify over successful `runPublic` returns. Both compared orders must succeed. Exhaustion of the uint48 allocation frontier and gas or other EVM failures can prevent a return.
- The source binding checks bytes. The correspondence from Solidity execution to Lean remains a refinement premise. It includes canonical zero-extended root IDs for the modeled tree queries, packed storage and zero initialization, the Solidity control flow and casts, unchecked word arithmetic, checked fresh allocation, and the split level computed by `Math.log2`. The point evaluator follows the source branches with explicit fuel, whose sufficiency follows from `get_sound` on a modeled tree. A storage-level proof would need to establish these correspondences and exclude intervening writes that violate the frame.
- The checker rebuilds the required maturity model and proof modules from [deps](deps/) in a fresh temporary directory. These modules come from the maturity library work for INV-17 and are maintained here for INV-42 replay. The axiom report includes the inherited native reduction trust.

## Replay

Use Bash, Git, GNU sha256sum and Lean 4.28.0. Set `SC` to a shared SolidCore checkout at revision `6f899b80263ba63aa69b46aed4907c9e37e0b06e` with the repository's [SolidCore patch](../solidcore.patch) applied and its Lake dependencies built. To prepare that checkout, apply the patch from this repository and run `lake build +SolidCore.Solidity.Checked:olean` in the SolidCore checkout with the same toolchain.

```sh
SC=/path/to/solidcore LEAN=/path/to/lean-4.28.0/bin/lean bash formal/solidcore/inv42/check.sh
```

`LEAN` defaults to `lean` on PATH. The checker takes the shared import path from the adjacent `lake` executable, then builds all 18 local prerequisites in import order and checks `Inv42.lean`. It discards the temporary objects on exit. The proof covers the maturity map library and its queries.

The focused Solidity test can also be run separately when contract artifacts and Bun dependencies are available.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts solidity/ts/tests/statoblast/securityPoolMaturityMap.test.ts
```
