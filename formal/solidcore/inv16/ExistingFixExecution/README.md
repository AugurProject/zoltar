# INV-16 existing fixed outcomes

> **Historical on main `4e35331bcc`.** This runner is not ported: it requires a clean `formal/solidcore/inv11`, `inv16` and `solidity/contracts` tree at `2241065faf`, compares the execution-cut IR against `ir.sha256`, and reuses the NativePrepare binder. Main's `_prepare` (`SecurityPoolForkCoordinator.sol:268-288`) and branch packing (root at byte 22) change that IR. The catalogue claim on main is carried by the [Catalogue checker](../Catalogue/README.md).

Source baseline `2241065faf`. Import `Inv16ExistingFixExecution` for the
three-arm `publicLineage` theorem. It covers the coordinator's public
`prepareBranch` return and `inheritedFixedOutcome` readback.

- Both fresh arms select the child by the native key for the parent and
  raw outcome. After setup the guard queries the fixed tree with the
  parent's packed root and the second component of `zoltar.universes(parent)`.
  The zero arm uses the checked setter log. The nonzero arm computes one
  packed child-root write using the unchanged getter input root and
  leaves the modeled map state unchanged.
- The prepared flag is read from the canonical child at internal
  entry. The shortcut returns that key and the entry storage, independently
  of the fresh continuation. The enclosing wrapper forwards the key.
  The modeled internal entry follows the outer freeze.
- A fresh arm appends the new raw proposal to the parent's registered
  lineage. An already prepared child keeps its registered lineage.
  For every query the getter word and its public decoding come from the
  earliest matching edge.
  In particular, stored word 1 returns `(true, 0)` for Invalid. A later
  conflicting raw outcome still selects its own child and cannot replace
  that result. Previously registered branches keep their readbacks.

`QueryFrame` proves that a single lookup depends on its root, its question
index and only the rows visited in the original storage. The hit publication
frames such a lookup when its one write is disjoint from those words.
This local result does not supply the global representation used by the
lineage theorem. That theorem still assumes the setup frame and setup
separation, publication separation from live rows, counters and the
index mapping, and isolation of registered branch roots. The zero arm
also retains its setter separation and actual-log restrictions.

The result is conditional on successful source-level observations.
The public relation starts from a represented committed history, an
entry projection after the lock/freeze, and authenticated native setup
observations for a fresh arm. It uses a frame for the surrounding
writes through public return. Prepared-flag reads are entry observations.
The frame preserves represented roots and map fields and leaves other
branch metadata unconstrained. Constructing those observations from
arbitrary committed chain traces, proving that unrelated transactions
establish the frames, and deriving global address separation remain
open. Gas, reverts, rollback and bytecode refinement are outside this
proof. The source and native IR bindings are exact regression checks
for the reviewed cuts.

## Focused replay

Follow the [NativePrepare setup](../NativePrepare/README.md#focused-replay) for the pinned SolidCore build and Chromium executable used by the inherited checks.

```sh
python3 formal/solidcore/inv16/ExistingFixExecution/replay.py \
  --lean /path/to/lean --solc /path/to/solc \
  --solidcore /path/to/built/solidcore --anvil /path/to/anvil
```

Use Lean 4.36.0, native solc 0.8.35, and an Osaka-capable Anvil.
The replay rebuilds the imported formal dependencies in scratch space,
checks the exact theorem axiom sets, and compares the reviewed native IR
bodies after dropping comments and normalizing whitespace. The bound
bodies include canonical child key derivation, the prepared early return,
parent root and question access, getter calls, packed publication, and
the outer wrapper's freeze, modifier and ABI return.

The deployment fixture instantiates the unmodified coordinator with
native and pool boundary doubles. Its constructor drives preparation,
activation, a same-question descendant with a conflicting outcome,
repeat preparation with setup deliberately disabled, and sibling and
absent readbacks. It uses the real coordinator entry points and no
storage injection. It illustrates the cuts without claiming complete
native protocol reachability.

## Lean 4.36 axiom delta

Under Lean 4.36 one report gains an axiom; `replay.py` pins exactly the larger set.

| Theorem | Lean 4.28 | Lean 4.36 |
|---|---|---|
| `Inv16FreshRoot.ExistingFixExecution.preparedReturn` | `propext, Quot.sound` | `propext, Classical.choice, Quot.sound` |

The statement and proof are unchanged. A provenance probe compiled against the replay's own build walks the constants that `#print axioms` visits (each declaration's type and value, including theorem bodies, and each inductive's constructors). It finds the axiom through the definition `Inv16FreshRoot.PrepareHistory.prepared` in Lean 4.36 core: `BitVec.instLinearOrderPackage` [Init.Data.BitVec.Package] → `Std.LinearOrderPackage.ofLE` → `Std.instLawfulOrderMinOfIsLinearPreorderOfLawfulOrderLeftLeaningMin` → `Classical.propDecidable` → `Classical.choice`. Every other report keeps its exact Lean 4.28 set.
