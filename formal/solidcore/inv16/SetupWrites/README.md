# INV-16 prepare setup writes

> **Historical on main `4e35331bcc`.** This runner is not ported: it pins `SecurityPoolForkCoordinator.sol` and `SecurityPool.sol` and models the old setup stores (the `ready` flag at the old packed bytes). Main's `_prepare` (`SecurityPoolForkCoordinator.sol:268-288`) writes a `UniverseClock` struct, calls `securityPool().prepareForkChild`, and the branch record no longer has `ready`. The catalogue claim on main is carried by the [Catalogue checker](../Catalogue/README.md).

Baseline `0d3cbe291c`. This package derives the coordinator's entry-to-cut
storage frame at `SecurityPoolForkCoordinator._prepare`. The entry is
inside the call, after the enclosing caller's freeze and immediately
before the prepared guard. The cut is after the pool call and the
coordinator's metadata writes and before the map lookup.

- The replay pins the coordinator and pool sources. Native solc provides
  the mapping slots and member layout. It also checks the selected
  unoptimized IR store order, including the clock struct copy's four
  read-modify-write stores, the store helper masks, and the packed root
  load and publication. Lean groups the clock stores at their shared
  address into one word update. The proof uses a source-linked projection
  with independently supplied reads and subcall writes.
- CoordinatorStorage supplies the wrapping mapping addresses, the canonical
  child from the parent and full raw outcome, and the parent and child root
  locations. The child clock uses bytes 0–13. The branch parent uses the
  low 31 bytes at relative word 0, and the outcome occupies relative word
  1. Prepared writes byte 0 of word 5. The old root in bytes 23–30,
  started and ready bytes, auction address, and high padding survive that
  write. The later publication keeps both slices outside bytes 23–30.
- `poolFrame` allows identical slot numbers in different accounts. It
  frames the coordinator when the complete subcall write projection
  excludes that account. The Zoltar reads use the projected post-pool
  world, so native installation writes can affect the inputs to the cut.
- `freshCut` derives the packed load from the independently supplied entry
  word and the concrete write footprint. `freshParentRoot` gives the
  resulting root equality. `committedFresh` constructs the
  PrepareHistory frame, feeds the cut to its checked tail, and extends
  and interprets the committed history. `publication` works on that same
  tail result. For a hit it publishes the parent root. For a miss it
  uses the root returned by FirstFixExecution and its chronological
  physical writes. `setupPacked` relates the packed child word at the
  publication proof's input back to the entry snapshot.
- `preparedReturn` exits with the canonical child and the original world
  before the clock guards or account writes. The focused fixtures cover
  the shortcut with an out-of-range fresh deadline, and a fresh prepare
  with nonzero old root, auction, started, ready, and padding. The fresh
  example also overwrites a matching numerical slot in the pool account,
  runs FirstFixExecution, and checks the published root and Invalid
  readback. A descendant exercises the hit arm with a nonzero parent
  root and a different nonzero old child root.

## Concrete execution premises

- Authenticate the coordinator, pool, configured Zoltar, origin immutable,
  and occurrence. Supply the actual deadline and fork-time return values
  for the same parent and the observed entry parent word. `clockInput`
  checks registration, the elapsed-time condition, and the two uint48
  bounds. The read-only calls and helper must reach those return points,
  and the pool call must return successfully at the supplied position.
- Supply all effective storage writes in that subcall, including nested
  calls, with their executing storage account. Distinct pool and
  coordinator addresses separate their direct writes. Any callback or
  other nested path must also leave the coordinator out of the write
  trace. The native child receipt and tuple reads must establish the
  requested parent and exact raw outcome on both installation and
  native-token reuse. The post-pool parent tuple supplies the question.
- For the whole entry parent-word witness, compare its wrapping address
  against all four child setup addresses. Root-slice preservation alone
  needs only separation from the three other setup addresses because the
  prepared store preserves the root slice. The map frame checks the two
  counters, every index address, and every live row word against the four
  addresses. These conditions are per-address obligations. Canonical
  child selection and distinct universe keys alone give no guarantee of
  distinct storage addresses.
- Publication requires the child root address to be separate from the
  other child setup words. On a miss, the setter writes must also avoid
  the four child setup addresses to compare with the cut's fields.
  PrepareHistory's existing setter, assignment, and retained-root
  separations still apply, including separation of the retained parent
  root address from child publication. The committed step also takes the
  fresh child lineage condition and the pre-entry and continuation
  frames. Scoped fixtures do not discharge the all-index-address premise.
- The result covers successful source projections on the existing
  checked tail domain. Extracting those projections for every concrete
  invocation, authenticating the read and subcall evidence, showing that
  the compiled execution refines the projection, and accounting for
  gas, reverts, rollback and outer commit remain execution obligations.

## Focused replay

Use Lean 4.36.0 and native solc 0.8.35. Set the import path to checked
SolidCore and EvmYul Lean build directories.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc \
INV16_SHARED_IMPORTS=/path/to/solidcore/lib/lean:/path/to/evmyul/lib/lean \
sh formal/solidcore/inv16/SetupWrites/check.sh
```

The driver rebuilds the committed INV-16 proof dependencies from source
in a temporary directory, runs the new fixtures, and requires reports
for the exported proof obligations. The audit accepts only
`propext`, `Classical.choice`, and `Quot.sound`.
