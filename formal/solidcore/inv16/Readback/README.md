# INV-16 physical readback

`Inv16Readback.lean` joins the source-level question-map getter to the
coordinator and lineage proofs at checkout `c11e5e56f5`.

- `representedHeight` constructs a `Represents` witness from `ValidInput`.
  Each Patricia child bit is at most the parent split, which is one less than
  the parent bit. A leaf takes one visit at bit zero, and the maximum branch
  bit is 256. The zero root takes zero visits. Thus 257 visits suffice for
  every represented valid input.
- `physicalRead` instantiates `Getter.questionAgreement` with that witness
  and the packed-storage representation. Increasing fuel after a successful
  getter run preserves its result. Comparing at fuel sufficient for both the
  getter and the lineage's eventual `Reads` witness identifies the returned
  uint256 word, including the successful zero sentinel.
- `firstProposalPublic` derives pointwise equality of the physical getter
  and the composition getter at the requested tip and question, then applies
  the composition theorem for the public decoder. `inheritedPublic` derives
  the guard hit from the old outcome, realizes the getter-and-assignment
  trace with the physical map, and reads back the same outcome at the child.
- `firstFix` derives both the physical guard miss and the physical readback.
  The modeled `SetNonzero.questionUpdate` supplies the output root validity
  and logical read at the written question.

## Production call sites

- The coordinator's private `fixedTree` is a
  `SecurityPoolQuestionMap.Store`. Its library getter reads the uint64 index
  at `indices[questionId]` and, for an assigned index, invokes
  `SecurityPoolPersistentMap.get` on `fixedTree.tree` with that index and
  the supplied root. The root and external question ID remain separate.
- `SecurityPoolForkCoordinator.inheritedFixedOutcome(universeId, questionId)`
  calls `fixedTree.get(branches[universeId].fixedRoot, questionId)` and
  decodes zero as `(false, 0)` and a nonzero word as `(true, word - 1)`.
  The `SecurityPool.inheritedFixedOutcome` wrapper forwards the arguments
  and return values through its configured `forkController`.
- At the reached `SecurityPoolForkCoordinator._prepare` tail, the same
  getter uses `branches[parent].fixedRoot` and `forkQuestionId` from
  `zoltar.universes(parent)`. A zero word enters the write arm. The final
  destination is the `fixedRoot` in the alias `branches[child]`.

## Remaining premises

The caller supplies slot reads from the actual coordinator account and the
base slot of its `fixedTree` reference. The getter layout is relative to that
base. `StorageRep` relates the allocated decoded node table and each uint256
question's packed index to the model. The caller must establish that
representation for the relevant snapshots. It must also connect the public
universe and the reached prepare arguments to the actual branch root reads,
the Zoltar question and child selection, and the final child storage alias
and assignment. The proof uses resolved source-level calls and operations.
EVM execution correspondence, normal completion with enough gas, and wrapper
dispatch to the correct coordinator account are external.

On the first-write arm the caller supplies the modeled successful
`SetNonzero` witness, a successful physical setter call on the same base
with the encoded proposal, and representation of its returned storage and
root. The theorem derives the new lookup from these premises. Actual setter
execution, aliasing effects, and proof that it establishes the post-storage
representation are outside this task. The hit arm needs the existing storage
representation and the modeled lineage witnesses.

## Focused check

Run `sh formal/solidcore/inv16/Readback/check.sh` with `LEAN` and `SOLC`
pointing to Lean 4.36.0 and solc 0.8.35. Set:

- `INV16_READBACK_IMPORTS` to colon-separated absolute directories for the
  checked `Inv16Composition`, `SolidCore.Solidity.Keccak`, and their
  transitive imports.
- Optionally set `INV16_COMPILER_PROFILE` to the main compiler source map
  JSON for this checkout. Otherwise the checker builds it from the current
  sources using the installed repository dependencies.
- `INV16_CACHED_EDGES_SOURCE` to the generated `Inv16CoordinatorEdges.lean`
  used in the cached composition build.

The checker reruns the compiler's coordinator edge selection and compares its
generated definitions against the cached source. It checks both library
getter bodies and their relative layout, then builds only the getter layout,
getter, and readback Lean modules in scratch. The check relies on the supplied
checked dependency cache. Axiom reports cover each new public theorem.
