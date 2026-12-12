# INV-41 public packed bound reads

`public_ceiling` derives the least checkpoint at or after a uint48 probe from
`SettlementPersistentMapHarness.frozenCeiling`. `public_bounds` pairs that
result with the greatest checkpoint at or before the same probe from the
harness's external `floor` read. Both reads use one retained list of
checkpoints. A returned zero is equivalent to absence on the corresponding
side, including when the retained history is empty.

`floorLeaf` follows the packed floor read and retains the ID of the physical
leaf supplying the payload. It follows the right-link descent for the last
leaf and uses the right result's decoded payload for the zero-controlled
sibling fallback. `floorLeaf_value` proves that projecting the payload from
this execution recovers `FloorRead.runFloor`. `packed_floor_selection` derives
`PackedFloorSelection` for the unfolded floor result. A hit includes the
terminal leaf ID, its zero branch-bit field, and its decoded timestamp and
payload. A miss records the zero sentinel as a completed traversal.

At an exact key, `public_exact_record` requires `e ∈ history` and
`e.stamp = probe.toNat`. It identifies both packed traversals' supplying
rows as the same `Entry` and gives both public returns. Timestamp uniqueness
allows distinct timestamps to share payloads. The replay fixture specifies
the in-bounds array root and decoded packed rows as pre-state equations.
It checks that probes 4 and 7 select rows 1 and 2, both returning payload 9,
and that probe 6 falls back from the right subtree to row 1.

## Execution and storage premises

The source-level model starts after external ABI decoding. Both calls take a uint256 root-array index below the stored array length.
The harness takes a uint256 key for `floor` and a uint48 timestamp for
`frozenCeiling`. The paired theorem uses the same uint48 timestamp for
both calls and zero-extends it to uint256 for the floor key. The two indices may differ. The arrays use
Keccak data bases and four uint64 elements per word. Solc supplies the
harness's state slots and the struct slots and byte offsets. Both node
mappings use the padded uint64 key followed by the mapping slot in the
Keccak preimage.

- `TreeStorageRep` equates the model and physically decoded Patricia
  allocated-prefix lookups. `Retained.reads` represents the array-selected
  root as root zero for the empty shape or as a finite unfolding of nonzero
  allocated row IDs for the present shape. The decoder reads a uint64
  allocation counter, uint256 keys and payloads, and packed uint64 links
  and a uint16 branch bit. Branch rows encode the split index plus one.
  The floor call zero-extends the probe and requires fuel at least the
  represented depth, with depth zero for the empty shape.
  `packed_floor_selection` also requires a valid shape and nonzero
  payloads for all its entries.
- `FrozenStorageRep` matches the allocation counter and all decoded rows
  through that counter, including row zero. The decoder reads uint48
  timestamps and sizes, uint64 links and counter, and uint256 payloads.
  `Inv52.Valid` requires empty model rows at zero and above the counter.
  Every positive allocated row has a nonzero payload and links to smaller
  IDs. `Retained.allocated` places the array-selected head within the
  allocated prefix. The proof transports both loops through those rows
  and obtains enough traversal fuel from the head itself. The early zero exit and both loops come from published
  INV-52, whose source-shape check verifies the Solidity ceiling body.
- `Retained` also carries the writer's `ValidInput` for the Patricia root
  and `SameHistory` for the two structures. `SameHistory` requires a
  valid Patricia shape, a frozen `Forest` witness for the retained history,
  the same entries in the unfolded Patricia shape and the retained history,
  unique timestamps, and a nonzero payload for every retained entry.
  Nonzero payloads distinguish a right-side hit from the zero sentinel
  that triggers the sibling fallback and make zero characterize absence.

The theorem concerns normal source-level execution of the harness reads
over a fixed pre-state. Production caller reachability, ABI decoding,
compiler or bytecode refinement, and gas bounds are outside its scope.

## Focused replay

Use Bash, Python 3, GNU coreutils, Lean and Lake 4.36.0 on PATH, and native
solc 0.8.35. Set `SC` to an absolute path to the shared SolidCore checkout
from [DarkFlorist/solidity-lean](https://github.com/DarkFlorist/solidity-lean) at `e35dfa436c3855f16a9ed15d251ec5c640dd4399`. Build the two shared imports from
that checkout with:

```bash
(cd "$SC" && lake build +SolidCore.Solidity.Checked:olean +SolidCore.Solidity.Keccak:olean)
```

The check generates layout and source imports and rebuilds the repository
proof dependencies in a temporary directory. It uses the published INV-52
source checker, committed INV-41 models and writer correspondence,
INV-16's storage decoder, and committed FloorRead. It compiles the
repeated-payload fixture and audits the new theorems for dependencies
beyond Lean's standard axioms.

To replay from only the baseline sources and this directory, run from
the repository root:

```bash
set -euo pipefail
snapshot=$(mktemp -d)
git archive 779cad91f5 formal/solidcore solidity/contracts | tar -xf - -C "$snapshot"
cp -R formal/solidcore/inv41/BoundReads "$snapshot/formal/solidcore/inv41/"
(
  cd "$snapshot"
  SC="$SC" SOLC_035=/absolute/path/to/solc-0.8.35 \
    bash formal/solidcore/inv41/BoundReads/check.sh
)
```
