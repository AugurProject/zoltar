# INV-16 coordinator and lineage composition

`Inv16Composition` joins the reached coordinator tail to the question-map
and lineage models at baseline `348eed4c77`.

- `selectedPrepare` builds the coordinator adapter from the actual
  `SetNonzero` witness on the write arm. Its returned store and root come
  from that witness. `SetNonzero.questionUpdate` supplies the readback and
  output validity. On the inherited arm the action trace consists of the
  getter and child-root assignment.
- `checkPath` propagates `ValidInput` across each edge and each interleaved
  history. Fresh row extension preserves the old root's Patricia derivation,
  and checked allocation supplies the root-width bound for initialized
  paths. The selected edge certificate applies when the supplied
  coordinator inputs name the modeled parent root and fork question.
- `firstProposalPublic` and `inheritedPublic` use
  `Lineage.decodedCatalogue` to expose the selected outcome through the
  coordinator decoder. `sameStoreSiblings` checks both sibling paths and the
  three public views of question 42 in their shared final store. The parent
  reports absence, one child reports fixed Invalid, and the other reports a
  distinct fixed outcome.

The join derives the point update and old-root stability from the map and
tree theorems. The getter adapter observes eventual successful
`questionValue` lookups and encodes a word only when it fits in uint256.
The setter adapter is local to the witnessed invocation. The model uses
classical choice for these adapters.

## Solidity interpreter boundary

A concrete execution refinement must connect the interpreter's storage and
calls to these witnesses. At the reached `SecurityPoolForkCoordinator._prepare`
tail, it must identify the actual parent branch root, the fork question
returned by `zoltar.universes`, the proposal and child ID selected by the
earlier calls, and the final child storage assignment. The already-prepared
return contributes no edge. Each committed nonzero
`SecurityPoolQuestionMap.set` must produce the modeled index assignment,
descent, seed, reverse pops, returned root, and resulting shared store.
The concrete getter must agree with the sufficient-fuel lookup, including
the successful zero sentinel. The same representation must relate
`inheritedFixedOutcome`'s requested branch root and public return values to
the model. The Coordinator AST selection checks the reached source slice.
The interpreter refinement, earlier child setup and fork admission,
reverts and rollback, and zero-value writes remain outside this join.

## Check the join

Use Lean 4.36.0 and set `INV16_CACHED_IMPORTS` to the colon-separated
absolute directories containing checked objects for `Inv16Coordinator`,
`Inv16Lineage`, and their transitive imports. From this directory:

```sh
build=$(mktemp -d)
LEAN_PATH="$build:$INV16_CACHED_IMPORTS" lean -o "$build/Inv16Composition.olean" Inv16Composition.lean
```

The axiom reports should list only Lean's standard axioms and should
contain no `sorryAx`.
