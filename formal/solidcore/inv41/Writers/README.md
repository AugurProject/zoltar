# INV-41 writer transitions

`StorageRoot` relates a numeric Patricia root to the unfolded tree read by INV-41. It follows the allocated child IDs, carries the branch representative and zero-based split, and retains both fields of each leaf record. Root zero unfolds to the empty view. INV-16's shape invariant yields a valid unfolded tree, and its point lookup agrees with the unfolded records at sufficient fuel.

`TimestampWrite.establishes_history` starts with a retained parent and successful Patricia and frozen writes of the same timestamp and payload. The frozen append guard makes the new timestamp strictly newer than every parent record. The frozen proof covers allocating a singleton leaf and merging the two youngest trees under the new row. The Patricia proof uses INV-16's successful insertion theorem and preserves the invariant that allocated leaf values are nonzero. The resulting roots satisfy `SameHistory` for the parent's records followed by the new record.

`empty_snapshot` supplies the base case. `Retained.frame` preserves every represented snapshot across append-only extensions of the paired stores. `sibling_writes` performs two writes using the same parent IDs in succession in the shared stores. The final stores retain that parent and both child histories, even when the siblings write the same timestamp. `lookup_bounds_after_write` derives the inclusive floor and ceiling bounds directly from the successful paired transition.

## Premises for concrete executions

- Decode the runtime Patricia rows into INV-16's store and the frozen rows into INV-52's store. Establish the initial decoded stores and root IDs, or supply an already retained parent and valid stores. The paired statement uses the same uint48 key and nonzero uint256 payload on both sides. The Lean model treats the payload as a natural and uses the frozen success guard to derive nonzero.
- Show that a successful concrete nonzero Patricia set reaches the decoded descent, seed and reverse-pop results, and that a successful concrete frozen append reaches `Inv52.append` with the same returned head and decoded final store. The new frozen head is the post-write allocation counter. The parent and sibling claims apply when the caller uses and retains the indicated numeric roots.
- Connect the unfolded Patricia floor and INV-52's frozen read relation to the concrete executions. Runtime storage decoding, whole-call interpreter correspondence, and compiler and EVM refinement remain open. The paired model applies where both writers receive the same record, as in the paired history harness fixture. Applying it to production call sites requires proving their record and retained-root correspondence.

## Focused check

Follow the [INV-41 replay setup](../README.md#check) for Lean, SolidCore and the INV-52 cache. From the repository root, the writer entry point runs the same combined check:

```bash
SC="$SC" INV52_CACHE="$INV52_CACHE" bash formal/solidcore/inv41/Writers/check.sh
```

The writer imports the eight [shared Patricia tree modules](../../inv16/Tree/), from `Inv16AncestorModel` through `Inv16Tree`. Keeping them at their original INV-16 paths preserves the source identities checked by historical replays. The combined check verifies the Solidity source pins for both models and compiles the shared Lean sources on each run.
