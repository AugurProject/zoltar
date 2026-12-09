# INV-16 Catalogue

Import `Inv16Catalogue`. The statements in `Inv16FreshRoot.Catalogue` cover question lineage in the inherited fixed-outcome map.

| Theorem | Result |
| --- | --- |
| `decodedCatalogue` | From root zero, each question reads its first proposal along the path. If an outcome is already fixed, a later fork on that question keeps the exact input root and store for that edge. Absence and fixed Invalid have distinct encodings. |
| `sameStoreSiblings` | Two sibling paths share a final modeled store. For question 42 the parent reads `(false, 0)`, the Invalid sibling reads `(true, 0)`, and the Yes sibling reads `(true, 1)`. The second write reuses the question index and starts again from root zero. |
| `firstProposalPublic` | The slot-6 getter and public decoder report the first proposal for a represented coordinator snapshot whose requested branch root equals the lineage tip. |
| `inheritedPublic` | Given an inherited hit and represented snapshots, the reached tail models a getter and child-root assignment, and the child reads back the inherited outcome. |
| `firstFix` | Given a modeled nonzero insertion, a supplied successful setter response and represented snapshots, the reached tail models the guard miss, write and child-root assignment, and the child reads back the proposal. |

The [setter storage proof](../SetterStorage/README.md) derives the
post-write representation used by `firstFix` from the represented
starting storage and the setter’s modeled word writes. It covers both
allocation of a new question index and reuse of an existing index.
Applying it to an execution still requires the concrete write trace,
returned root, and separation of the storage slots.

## Replay

Run this from a checkout containing the proof package. Its Solidity inputs must match main `4e35331bccf864d51559617cd82986ab517b20bc`, and Git must have that commit locally.

```sh
LEAN=/absolute/path/to/lean \
SOLC=/absolute/path/to/solc \
INV16_SHARED_IMPORTS=/absolute/path/to/solidcore/.lake/build/lib/lean:/absolute/path/to/evmyul/.lake/build/lib/lean \
sh formal/solidcore/inv16/Catalogue/check.sh
```

Use Lean 4.36.0 and native solc 0.8.39 commit `ce47f2c8`, plus Git,
Python 3.10+ and `sha256sum`. The shared Lean paths must provide
`SolidCore.Solidity.Keccak` and its transitive imports. The verified build uses
the Keccak module at SolidCore commit
`e35dfa436c3855f16a9ed15d251ec5c640dd4399` and its pinned EvmYul dependency
(`b08573c`). To prepare the shared dependency in that SolidCore checkout, build
`lake build +SolidCore.Solidity.Keccak:olean`.

The minimal checkout needs the Git object for the current pin, the Solidity
files in [current-source-units.txt](current-source-units.txt), Catalogue, the
eight Tree sources plus `Tree/sources.sha256`, and the Lean sources from
Lineage, Coordinator, Composition, Getter, Readback, and CoordinatorStorage.
Include `Coordinator/select_edges.py`, `Getter/bind.py`, and
`CoordinatorStorage/bind_current.py`. The `@openzeppelin/contracts/`
source units in the list are aliases of
`solidity/contracts/statoblast/openOracle/openzeppelin/contracts/`.
Other entries are relative to `solidity/`. Git supplies the current blob
checks even in a checkout with only that revision's objects. Replay rebuilds
all invariant imports in a fresh temporary directory, including the recovered
source inputs in [Support](Support), and uses only the explicitly supplied
shared import paths. Bun, Node packages, generated application files and
previous invariant objects are unnecessary.

## Source provenance

- **Historical Tree and Coordinator** use
  `348eed4c77022d0a0bc7350e4575b24e36e26830`. Replay checks Tree's historical
  SHA-256 manifest against the same files at the current pin. The historical
  coordinator selector literals are recorded in `Support/Inv16CoordinatorEdges.lean`.
- **Historical decoder** uses `8614a4459107197f0edd1dc0685dcc98f3266cd3`.
  `Support/SourceSlice.lean` carries the extracted write encoding and public
  decoding constants, including the Invalid ordinal. Coordinator checks
  agreement with these constants. `AlreadyFixed` and `FirstWrite` supply
  parameterized action and snapshot models. `Inv16QuestionMapNonzero`
  supplies the decoded question-map update model and uses the private
  path-composition laws from the rebuilt Tree sources.
- **Current binding** uses main `4e35331bccf864d51559617cd82986ab517b20bc`.
  The main compiler input is restricted to the import closure of the coordinator and
  the question forker, which reads the public getter now that the pool wrapper is gone,
  with the main profile's 0.8.39 pragma rewrite and vendor aliases. On main the
  coordinator reads Zoltar through its clone-word getter `zoltar()`, and `fixedRoot`
  sits at byte 22 of the branch record after the `ready` flag was removed. Solc checks the resolved reached tail, public getter, question-forker read,
  child-key helper and coordinator layout. A separate solc layout probe
  checks both library getter bodies and their call and layout. Lean's
  `currentEdges` checks the current literals against the historical
  coordinator literals. The historical whole-file selector and historical
  decoder extraction are outside the replay.

## Representation and execution premises

- A path begins at root zero with a modeled `History State.empty s`.
  Each advanced edge supplies the parent's modeled root, the question
  projected from the parent's Zoltar universe, and an admitted proposal
  whose successor fits uint256. The actual child and root assignment must
  agree with the selected edge. A reached prepared-child early return
  introduces no edge. Interleavings supply committed `SetNonzero` histories,
  advance the shared store, and keep the lineage tip. The point-update and
  old-root read laws follow in Lean from these witnesses.
- A valid decoded state has an in-range uint64 index counter, unique
  nonzero indices bounded by that counter, and each raw row key bounded by
  the counter. Zero denotes an unassigned index and also the empty root.
  A nonzero root needs a `ValidInput` Patricia derivation over the allocated
  prefix. It establishes reachable rows, valid representatives and prefixes,
  left/right polarity, strictly descending split bits and key widths.
  Leaves have bit zero. Successful writes require checked uint64 index and
  node allocations, persistent rows, descent, leaf and optional splice,
  and reverse pops with the original sibling order. Relating a concrete
  setter to that witness requires matching packed counters, the index
  assignment or reuse, unsigned key comparisons, XOR, mask and shifts,
  `Math.log2` on nonzero XOR, the one-based uint16 split, path pushes and
  reverse pops, seed and join behavior, and final store and returned root.
- A `StorageRep` supplies word reads from the actual coordinator account,
  agrees on the allocated decoded node table and on the packed index for
  every uint256 question. The decoded table uses the physical uint64
  allocation prefix, with no row constraint imposed by this representation
  outside that prefix. The model's index-counter validity is separate.
  Physical index-counter agreement is needed to justify a concrete write.
  Only the zero-extended uint64 index becomes the tree key. The question
  store starts at slot 6, with the tree at relative slot 0 and index mapping
  at 2. The tree counter and node mapping are at relative slots 0 and 1.
  A node uses key/value words 0 and 1 and packs left, right and bit into
  word 2 at byte offsets 0, 8 and 16. Mapping addresses use Keccak of the
  big-endian padded key and slot with wrapping uint256 slot arithmetic.
- The branch root is the uint64 field at byte 23 in word
  `keccak256(pad32(universe) ++ pad32(3)) + 5`. The child is the low 248 bits
  of Keccak over the two padded ABI arguments, parent and raw outcome.
  Packed replacement preserves the other bytes in that word and all
  distinct words. Framing another branch requires distinct computed root
  slots. Framing the map across the final assignment requires an adequate
  separation argument or other evidence for the post-assignment
  `StorageRep`. No hash injectivity premise is implicit.
- The readback theorem uses a visit bound of 257 from the Patricia
  derivation. `Reads` asserts a successful lookup at every sufficiently
  large bound. A successful zero word decodes as `(false, 0)`, while word
  one decodes as `(true, 0)`. Outer `Option.none` denotes a failed modeled
  lookup. The visit bound is separate from gas and EVM step counts.
- For the public claim, supply the root-to-tip equality and the represented
  snapshot. For a reached hit, supply pre- and post-assignment
  representations, parent-root validity, and an existing fixed read at
  the projected fork question. For a reached miss, also supply modeled
  state validity, the absent read, the successful `SetNonzero` transition,
  the successful supplied physical call with that input root, question and
  encoded word, and the representation after writing the returned root
  into the selected child. The Lean action trace is conditional on those
  inputs. Concrete setter refinement, initialization and provenance of
  deployed snapshots, actual question-forker dispatch and account identity, child
  setup and admission, bytecode/EVM correspondence, sufficient gas,
  reverts and rollback, and zero-value writes remain external.

## Compiled-contract validation

The catalogue fixture prepares sibling branches for Invalid and a high-bit scalar outcome, then checks all nine combinations of first and later outcomes for repeated forks. Run it from the repository root with the pinned Bun dependencies installed.

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts solidity/ts/tests/statoblast/fixedOutcomeEncoding.test.ts
```
