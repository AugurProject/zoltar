# INV-41 · Adjacent historical checkpoints

The current invariant catalogue marks INV-41 as a tested property. The published SolidCore branch at `7ad187b0c2` has no INV-41 proof package. Its INV-52 proof establishes allocation, loop termination and unique results, and preservation of old-head results across appends. Its checked interpreter fixture compares the implementation with the storage model on five appends. The catalogue's compiled-contract test, “constant-work frozen history appends match sorted ceilings across immutable fork snapshots,” compares **both** lookups with sorted-list bounds on retained parent and child histories across 150 appends. The probes include exact timestamps, zero, timestamp plus one, and sampled interior cutoffs. The Patricia set and point-read proofs under INV-16 do not establish predecessor selection.

## Checked results

| Theorem | Result |
| --- | --- |
| `lookup_bounds` | On a common history, the floor selects the greatest eligible timestamp and the ceiling selects the least eligible timestamp. The two directions are inclusive. |
| `exact_records`, `neighboring_records` | Identify the full selected Patricia record and the frozen row reached by both loops, including when adjacent timestamps carry equal payloads. |
| `exact_key` | Both return the value of the same recorded item. |
| `ordered_neighbors` | For a probe strictly between adjacent recorded timestamps, the floor returns the lower item's value and the ceiling returns the upper item's value. |
| `outside_range` | Below every timestamp the floor returns zero. Above every timestamp the ceiling returns zero. Both implications apply to an empty history. |

`SameHistory` supplies the two representations of the same records, a unique item per timestamp, and nonzero payloads. The proof compares full timestamp/value records and allows equal payloads at different timestamps. It accepts all natural probes, including the shared uint48 timestamp domain and key zero. The boundary conclusions are one-sided for a nonempty history.

## Correspondence with the pinned Solidity sources

- The floor model unfolds a Patricia root into a binary tree. Absent root, leaf comparison, prefix miss, branch-bit descent, right-child search with left-subtree fallback, and rightmost descent follow `floor` and `_last`. Branches have a common prefix above the split, and left and right leaves occupy the two corresponding halves. The proof identifies the XOR/log2 guard with a prefix mismatch in `outside_iff`, identifies the AND mask with the split bit in `mask_is_zero`, and uses nonzero stored values in `floor_word` to justify interpreting a zero return as absence. The source pin includes the imported `Math.log2` and `SafeCast.toUint(bool)` implementation files.
- The frozen tree view checks the actual modeled row IDs for both child edges. The forest view checks the actual next edge. In ascending timestamp order the right subtree precedes the left subtree, both precede the root, and older trees precede newer trees. `frozen_ceiling` constructs executions of the existing INV-52 `nextRoot` and `nextChild` loop relations and uses `returns_unique`. The checked INV-52 AST equality covers the exact pinned frozen-history source.
- The existing harness passes retained roots directly to each library. The source hashes bind the manual correspondence and the existing execution fixture to exact current bytes. The floor proof works over the unfolded read-only tree and unsigned natural arithmetic. The frozen proof uses INV-52's logical storage and source-level loop semantics. The [paired writer proof](Writers/README.md) establishes these view premises from successful modeled writes and preserves previously retained roots. Concrete storage decoding and correspondence with interpreter and EVM executions remain premises.

## Check

Use Bash, Python 3, GNU coreutils, Lean 4.36.0 and Lake. Start from the repository root with `SC` set to the absolute path for a fresh compiler checkout. Clone the compiler and build its checked module:

```bash
git clone --no-checkout https://github.com/DarkFlorist/solidity-lean.git "$SC"
git -C "$SC" checkout --detach e35dfa436c3855f16a9ed15d251ec5c640dd4399
(cd "$SC" && lake build +SolidCore.Solidity.Checked:olean)
```

If you need to create the cache, run the [published INV-52 replay](../inv52/README.md) with native solc 0.8.35. Set `INV52_CACHE` to the directory printed after `Replay output`. You can reuse the same directory for later INV-41 runs.

```bash
SC="$SC" SOLC_035=/absolute/path/to/solc-0.8.35 bash formal/solidcore/inv52/replay.sh
```

Check the lookup, record identity, and writer theorems together:

```bash
SC="$SC" INV52_CACHE="$INV52_CACHE" bash formal/solidcore/inv41/check.sh
```

The check compares the cache's INV-52 sources and frozen-history Solidity file with the checkout and verifies the digest of the generated `Inv52Input.lean`. It compiles that input and the two checked-in INV-52 modules, then builds the INV-41 lookup proof, the shared INV-16 Patricia proof, and the INV-41 writer proof in a fresh temporary directory. It audits the public conclusions for axioms. The SolidCore build supplies the shared library imports. The INV-41 replay uses only source files from the INV-52 cache.

To reproduce the source-only snapshot check from the implementation baseline:

```bash
set -euo pipefail
snapshot=$(mktemp -d)
git archive 6b9947bbfe | tar -xf - -C "$snapshot"
cp -R formal/solidcore/inv41 "$snapshot/formal/solidcore/"
mkdir -p "$snapshot/formal/solidcore/inv16"
cp -R formal/solidcore/inv16/Tree "$snapshot/formal/solidcore/inv16/"
mkdir "$snapshot/cache"
cp "$INV52_CACHE"/{Inv52.lean,Inv52Source.lean,Inv52Input.lean,SecurityPoolFrozenHistory.sol} "$snapshot/cache/"
(
  cd "$snapshot"
  test -z "$(find formal cache -name '*.olean' -print -quit)"
  SC="$SC" INV52_CACHE="$snapshot/cache" bash formal/solidcore/inv41/check.sh
)
```
