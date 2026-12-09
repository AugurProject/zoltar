# INV-12 — Rounding across fully chosen branches

This package proves the Required property in the [invariant catalogue](../../../docs/reference/invariants.html#inv-12) at main `4e35331bccf864d51559617cd82986ab517b20bc`.

## Contract projection

- `SecurityPoolForkCoordinator._freeze` (line 234) takes `(fork.backing, fork.commitment) = capital.freeze()`, so frozen commitment `K` is the index's active, current and next commitment totals at freeze (`SecurityPoolCommitmentIndex.totals`). Source cash `C` comes from `sealUniverse`. Settlement takes the sealed book's cash via the demand snapshot. Further calls to `_freeze` reuse this snapshot.
- `choose` adds the exported `position.commitment` to the chosen child's cumulative commitment `k`. It obtains that amount through the capital lifecycle delegate, which exports the index account's commitment. After checking `K ≠ 0`, the coordinator sets gross `branch.parentCash` to `Math.mulDiv(C, k, K)` and adds the increase over the prior gross share to `fork.assignedCash`. The three-argument OpenZeppelin `mulDiv` computes the floor with a full-width intermediate product.
- The first successful recovery initializes `fork.neutralCash` to `fork.cash - fork.assignedCash`. Recovery can initialize this basket only after the choice deadline. The theorem concerns that initial gross balance before recovery payouts. Child repair proceeds and later settlement transfers are outside the projection.

The Lean model assumes a single frozen source, successful checked Solidity operations, and a finite list with one slot per distinct child with successful choices. All such children are included. Empty children have zero gross share and can be omitted. The coordinator imports each choice into the child in the same transaction. The child import in the same transaction (`SecurityPoolCapitalLifecycleDelegate.importChoice`, line 240) rejects zero commitment and zero REP, so each branch with a successful choice has positive cumulative commitment. The arithmetic proof also allows zero-weight slots. The trace starts with zero chosen commitments and zero assigned cash and applies the coordinator's updates with the same `C` and `K` throughout. The proof uses natural numbers and the successful-return semantics of `mulDiv`. It establishes arithmetic consequences of the projected updates. Reachability of full allocation and the correctness of EVM execution, index accounting, and token transfers are outside its scope.

## Proof

`assigned_from_choices` proves by induction that `fork.assignedCash` equals the sum of the current gross branch allocations. Each choice changes only one slot, and its gross share is monotone, so the checked delta replaces the old allocation with the new one.

Let `S` be the sum of chosen commitments, `A` the sum of gross allocations, and `rᵢ = (C × kᵢ) mod K`. For `K > 0` and `S ≤ K`, `neutral_decomposition` proves `A ≤ C` and

```text
K × (C − A) = C × (K − S) + Σ rᵢ
```

With full allocation, `S = K` and each `rᵢ` is below `K`. Their sum is below `K × b` for every positive branch count `b`. Thus `0 ≤ C − A ≤ b − 1`. The theorem `fully_chosen_trace_floor_dust` applies this bound to the assigned cash of an arbitrary choice trace.

With partial allocation, the first term on the right can be positive. The Lean counterexample uses `C = 100`, `K = 2` and a single chosen branch with commitment `1`. Rounding contributes zero and the neutral balance is `50`, exceeding the full-allocation bound of `0`.

## Verification

Run from the repository root with Python 3 and Lean 4.36.0. Pass the toolchain binary directly with `--lean`, or omit the option to select the repository’s Elan toolchain on PATH.

```sh
python3 formal/solidcore/inv12/check.py --lean /path/to/lean
```

The checker matches the exact INV-12 Required property with whitespace normalization and allows unrelated catalogue metadata to change. It checks SHA-256 digests of the audited Solidity files and checks the four projected update statements before emitting their Lean definitions. It builds in a temporary directory, treats Lean warnings as errors, and audits each public theorem for axioms beyond Lean's standard foundations. No Mathlib, SolidCore build, or previous invariant package is needed.

The existing compiled fixtures exercise one fully chosen branch with zero dust and two fully chosen branches with one raw unit of dust, in both owner orders. The same file tests positive neutral cash under partial allocation and recovery of that cash.

```sh
test -d node_modules || bun install --frozen-lockfile
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts solidity/ts/tests/statoblast/securityPoolForkCoordinator.test.ts
```
