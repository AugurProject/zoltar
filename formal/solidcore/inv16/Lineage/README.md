# INV-16 first inherited fixing

Import `Inv16Lineage` for `Inv16FreshRoot.Lineage.decodedCatalogue`.
The four conjuncts give the first proposal along a path from the empty root,
preservation of an inherited outcome with an exact no-set step on a later
same-question fork, the Invalid and absence encoding and decoding, and a
concrete sibling witness. In that witness, question 42 is absent at root 0,
Invalid at root 1, and Yes (outcome code 1) at root 2. Both sibling paths end
in the same store. The second insertion uses root 0 after the first insertion
has already assigned the question its index.

`Inv16LineageHistory` adapts the first-proposal recursion, checked outcome
encoding and guard from the first-write scratch proofs. A successful set
carries the question-map model's index selection, descent, seed and reverse
pop derivation. The path proof uses `SetNonzero.questionUpdate` derived from
those operations and Tree's root representation. An interleaving carries a
history of committed set operations and uses `History.preservesSnapshot` to
retain the tip's reads, even when a later write assigns a new question index.
The path relation takes no map update or snapshot frame law as a hypothesis.

## Semantics boundary

The Solidity baseline is `348eed4c77022d0a0bc7350e4575b24e36e26830`.
The modeled edge corresponds to the reached tail of
`SecurityPoolForkCoordinator._prepare` (lines 266–274). Applying the theorem
to Solidity requires showing that each fresh child receives the selected root,
its input root is the actual parent's stored root, and the proposed question
and outcome match the parent's fork question and the admitted outcome. The
already-prepared early return contributes no new edge. The model represents
ancestry by a path of root handles, with shared storage changes represented by
the interleaved histories.

Concrete executions must refine the question-index allocation and reads in
`SecurityPoolQuestionMap` and the successful tree operations listed in the
Tree package's correspondence boundary. In particular, a concrete getter
result must agree with the decoded lookup at sufficient fuel.
`inheritedFixedOutcome` (lines 202–205) observes an absent word as
`(false, 0)` and the Invalid word as `(true, 0)`. Lean's outer lookup
failure is separate from the successful zero word. The outcome bound covers
checked addition. Fork admission, coordinator setup, EVM rollback, and
zero-value map writes are outside the modeled executions.

## Check with cached inputs

Use Lean 4.36.0 and set `INV16_CACHED_IMPORTS` to a colon-separated list of
absolute directories containing checked artifacts for
`Inv16QuestionMapNonzero` from the question-map input, `Inv16Tree` from the
repository Tree package, and their transitive imports. From this directory:

```sh
build=$(mktemp -d)
export LEAN_PATH="$build:$INV16_CACHED_IMPORTS"
lean -o "$build/Inv16LineageHistory.olean" Inv16LineageHistory.lean
lean -o "$build/Inv16Lineage.olean" Inv16Lineage.lean
```
