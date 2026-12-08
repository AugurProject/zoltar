# INV-39 factory execution

This package extends CommittedWrites and InitializerCap from baseline
`1d9d0d6c2b`. The canonical factory entry in that revision is
`Zoltar.deployChild`. A reached iteration of `splitMigrationRep` calls the
same function only when its registry address is zero.

`lower.py` checks the pinned source closure and typed native solc ASTs for
`UniverseIds.child`, its wrapper, the deployment body and the split loop.
It lowers the key expression, constructor operands, checked count increment,
initializer operands and named row values. It also compiles the REP creation
bytecode with the repository's main compiler profile. The enclosing control
flow, mapping reads, CREATE2 semantics, storage writes and split branch are
encoded in `Execution.lean`. The AST and bytecode pins bind this specific
translation. The Python lowering and manual interpretation of that pinned
factory fragment are part of the trust boundary.

The model computes the uint248 child key, CREATE2 address from the factory
address, salt and ABI-encoded constructor argument, and reads the parent's
snapshot from the input factory state. It uses the symbolic constructor
execution proof for the freshly lowered REP body and calls the checked REP
public initializer with the actual receiver and three derived words. A returned
initializer state supplies the account on the committed install. No caller
supplies a journal, an initializer return certificate for separate operands, or
an installation edge.

`sourceFactoryProjection` proves that the ordered factory count, struct and
array writes agree at every storage word with the CommittedWrites order. It
accounts for the packed token word and computes the append from the resulting
array length. `freshInstall` supplies the existing `WordStep`, installed
receiver, cap readback and this factory storage correspondence. `splitFresh`
and `splitReuse` follow the same address test. Reuse returns the address
already in the row without running the constructor or initializer.

## Remaining premises

- Interpret the inputs as ABI-valid parent, outcome and factory address and
  normal EVM storage words. The caller supplies the actual question contract's
  non-reverting answer for the parent's fork question and selected outcome at
  the question check. The projection assumes a read-only question response.
- Supply actual account availability and occupancy at CREATE2, including code
  for tracked existing children and occupancy of the factory. The proof uses
  a fresh `State.empty` REP account in the source model, the native solc
  profile in `lower.py`, nonzero child and creation addresses, and sufficient
  EVM resources for the modeled successful execution.
- Supply the scoped token/metadata slot separations and factory side-write
  separation for tracked registry words. The vacant token word has zero
  padding. This permits moving the projected token store ahead of the other
  writes. No global hash-injectivity assumption is needed.
- Supply the enclosing commit boundary and, for split, entry into the selected
  iteration. The mint and migration accounting run after this deployment
  boundary. Event logs, gas, nonce updates, EVM-to-source refinement and
  propagation of a later enclosing failure are outside the projection. A
  successful source return represents a committed edge only when the enclosing
  call or transaction commits.

## Focused replay

Run `bash replay.sh` with `SOLIDCORE` set to the [CommittedWrites compiler build](../CommittedWrites/README.md)
and `INV39_CACHE` set to the staged baseline helper source and olean directory. Set `LEAN`, `SOLC` and `FORGE` as needed for Lean 4.36.0, native
solc 0.8.35 and Foundry. The [shared compile cache](../../inv-pr3/README.md#shared-compile-cache) can reuse
helper compiles whose inputs match exactly.

Replay checks the inherited Solidity and helper pins and the package's exact
factory AST and REP creation-code hashes. It recompiles the initializer slice
and the existing symbolic constructor proofs against the fresh model, using
`Install` in place of the historical aggregate import and matching the fresh
lowering’s flattened empty base-constructor block.
It then checks the positive standalone install and split fresh/reuse cases,
including a deliberately different child snapshot and independently computed
key and address constants, and audits the exact
recursive axiom sets of the projection, edge and example theorems. The optimized IR checks the old outcome-array length before incrementing it. Replay exercises an install at length `2^64 − 1` and rejection at `2^64`, as well as clearing a seeded child timestamp and preserving the preceding array element. The seeded words exercise the storage projection. Reachability of these boundary states is outside the fixture.
