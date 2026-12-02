# INV-41 packed floor read

`retained_floor` proves that `SecurityPoolPersistentMap.floor` returns the
payload at the greatest recorded timestamp less than or equal to the probe,
or zero if there is no eligible record. The theorem quantifies over
`BitVec 48` and passes its zero extension to the uint256 key parameter. This
includes zero and `2^48 - 1`. Its ordered conclusion identifies the full
selected record even when different timestamps carry equal payloads.

`packed_floorLookup` derives equality with the unfolded INV-41 floor word
from INV-16's `TreeStorageRep` and INV-41's `StorageRoot`. The latter ties
the numeric root and each traversed child ID to the allocated decoded rows.
INV-16 supplies the Keccak mapping slot, packed-field decoder and checked
branch-mask interpretation. INV-41 supplies `Retained` and `lookup_bounds`,
using the INV-52 frozen-store model to express the shared history. Nonzero
leaf payloads justify using the returned zero as absence.

The source-level execution uses the production zero-root check, leaf bit
and inclusive leaf comparison, XOR/log2 prefix guard and representative
comparison, masked left descent, and right descent with zero-triggered
left fallback. Both calls to `_last` use the production right-link loop
and return the leaf value. `sourceLog2_eq` proves the six stages and EVM
`BYTE` table implement the natural logarithm used by the guard, on all
uint256 words. The finite checks cover the 256 possible logarithm results
and 16 possible final table indices. The traversal proof uses a depth
budget that suffices along each descent, including `_last` and the fallback.

The Solidity hashes pin the manual source-level translation of `floor`,
`_last`, `Math.log2` and its Boolean cast to baseline `f0c26b3d71`. The
INV-16 solc probe supplies the field layout relative to the passed storage
base. Applying the theorem requires the caller's storage reads and base,
and a proof that they represent the retained snapshot. The model establishes
normal read results. Compiler and bytecode refinement, production caller
reachability, and gas bounds are outside this theorem.

## Focused replay

Use Bash, Python 3, GNU coreutils, Lean and Lake 4.28.0 on PATH, and native
solc 0.8.35. Set `SC` to a built SolidCore checkout at
`6f899b80263ba63aa69b46aed4907c9e37e0b06e` with the published
[patch](../../solidcore.patch) applied. To prepare that shared build, run
the following from the repository root with `SC` set to the absolute path
of a fresh SolidCore checkout at that revision.

```bash
git -C "$SC" apply "$PWD/formal/solidcore/solidcore.patch"
(cd "$SC" && lake build +SolidCore.Solidity.Checked:olean +SolidCore.Solidity.Keccak:olean)
```

```bash
SC="$SC" SOLC_035=/absolute/path/to/solc-0.8.35 \
  bash formal/solidcore/inv41/FloorRead/check.sh
```

The check generates the layout and compiles the necessary repository Lean
modules in a fresh temporary directory. It audits the three new theorem
conclusions for dependencies beyond `propext`, `Classical.choice`, and
`Quot.sound`. The replay builds repository proof artifacts from source.
To check a source-only snapshot, archive the baseline, copy this directory
into it, and run the same command there.

```bash
set -euo pipefail
snapshot=$(mktemp -d)
git archive f0c26b3d71 formal/solidcore solidity/contracts/statoblast | tar -xf - -C "$snapshot"
cp -R formal/solidcore/inv41/FloorRead "$snapshot/formal/solidcore/inv41/"
(
  cd "$snapshot"
  SC="$SC" SOLC_035=/absolute/path/to/solc-0.8.35 \
    bash formal/solidcore/inv41/FloorRead/check.sh
)
```
