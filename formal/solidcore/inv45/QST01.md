# QST-01: current creation-clock, classifier and name refinements

[Catalogue claim](../../../docs/reference/invariants.html#qst-01) · [Boundary replay](Qst01CreationBoundary.lean)

The current source interpreter admits timestamp zero. `createQuestion` uses a
zero creation timestamp as its freshness sentinel, then stores `block.timestamp`.
The checked witness executes the complete current public creation call twice
with identical scalar question data. Both calls succeed at timestamp zero,
return the same ID, and leave the public question count at two and the recorded
creation timestamp at zero. At timestamp one, the second call instead reverts
with `Question already exists and cannot be created twice`, retaining count one
and creation timestamp one.

The fixture uses empty title, description and unit bytes, start/end time zero,
one tick, bounds zero and one, and no categorical labels. It queries the actual
public `getQuestionCount` and observes the physical creation-time mapping. No
foreign interaction responder or replacement helper is supplied. The recursive
audit permits only standard Lean axioms and Boolean native-evaluator facts.

This records a source-interpreter clock boundary, not a counterexample to a
deployment-admitted clock history. QST-01 remains open: a full proof must connect
actual deployment and creation clocks to the registry history, establish
append/immutability correspondence, and link stored-question classification to
answer names. No positive-clock assumption is silently added to a completed
claim. Existing INV-45 scalar-label statements, premises, pins and fixtures are
unchanged. Catalogue coverage remains 52/74.

The generated scalar classifier now has generic word-read lemmas and a complete
reserved-bit execution proof. For any valid 256-bit answer with a nonzero bit
in positions 240–254, the actual private call returns `(true, false, 0)`.
The [public selector proof](Qst01ReservedSelector.lean) executes the complete
`getAnswerOptionName` entrypoint and returns `Malformed`, preserving storage.
It requires the actual zero outcome-label count, current storage layout and
zero call value; it requires no tick count, display bounds, unit bytes or
unbounded-memory premise. Thus it also covers unregistered scalar-shaped
storage. Four further actual public-call fixtures exercise the lowest and
highest reserved bits, both invalid-flag settings and the maximum word, check
the public malformed flag, and retain an unrelated storage sentinel.
The [recursive axiom audit](Qst01ReservedProved.lean) covers the generic reads,
complete reserved classifier/call, getter body, selector and fixtures.

The complete scalar `isMalformedAnswerOption` selector now also has an
[all-word theorem](Qst01MalformedSelectors.lean). It derives every private
classifier branch and the public named Boolean return from current execution:
reserved bits force malformed; a clear high bit is malformed exactly when
one of the two uint120 parts is nonzero; a set high bit is malformed exactly
when the actual packed tick count is zero or differs from the sum of those
parts. The theorem requires valid input words, zero outcome-label count,
current storage fields and zero call value. It preserves storage and requires
no positive tick count, creation timestamp, display bounds, unit bytes, memory
cap or per-step execution/readiness premise. The packed count's word bound
is derived from its physical read.

Seven further actual selector fixtures cover zero ticks, matching and
mismatching sums, the maximum uint120 tick count, canonical Invalid, a nonzero
invalid payload and a reserved bit. They check the unrelated storage sentinel
and packed tick count after the call. The [extended recursive
audit](Qst01ClassifierProved.lean) checks all new execution and public selector
lemmas and fixtures; all earlier fixtures and the INV-45 theorem are unchanged.
The [complete classifier theorem](Qst01CompleteClassifier.lean) adds the
categorical branch. For any valid question and answer words, current storage
layout, zero call value and a word-sized physical outcome-label count, the
actual public selector returns the exact scalar rule when that count is zero,
or `answer > labelCount` otherwise. It preserves storage and requires no
stored-label contents or per-step execution premise. The count bound is
explicit; this theorem does not establish a registry history or assume that
an arbitrary interpreter map contains only valid word values.

The [decoder bridge](Qst01ClassifierCanonical.lean) reconstructs canonical
Invalid or the encoded scalar tick from a well-formed scalar classification.
Its bit-layout and reserved-slice proofs use ordinary Lean arithmetic.
The [zero-tick selector theorem](Qst01ClassifierDecoded.lean) proves that a
zero-label, zero-tick record accepts only canonical Invalid and rejects every
nonzero answer word. It assumes neither creation time nor a claimed registry
status. Eight additional [actual selector fixtures](Qst01CompleteFixtures.lean)
cover categorical endpoints, out-of-range answers, maximum word answer/count
and zero-tick controls, preserving the label count and unrelated sentinel.
The [complete recursive audit](Qst01CompleteProved.lean) covers these theorems
and fixtures, retaining all prior audits and fixtures.

The [early name-selector proofs](Qst01GetterEarlySelectors.lean) now execute
`getAnswerOptionName` for every malformed scalar word and for canonical Invalid,
preserving storage. They require neither display bounds, unit bytes, positive
ticks nor a memory cap. The zero-tick name theorem returns `Invalid` for zero
and `Malformed` for every other valid answer word. Eight further [paired public
selector fixtures](Qst01GetterEarlyFixtures.lean) check these names against the
actual malformed flag, physical ticks and sentinel; one uses a zero memory cap.
The [early-name audit](Qst01GetterEarlyProved.lean) checks the generic call
preparation, complete early executions, public specializations and fixtures.

The [scalar name correspondence](Qst01ScalarNameCall.lean) composes the decoder
with the unchanged existing full formatter. It derives the positive tick
premise for the valid nonzero branch, then proves both actual public selectors
agree on whether the name is `Malformed` for every valid scalar answer word.
This default-context theorem retains the existing formatter's exact physical
scalar storage, signed-range, increasing-bound, unit-length and byte premises.
It is a value-correspondence theorem; it does not add a whole-state preservation
claim for the formatter path. A [pure text lemma](Qst01ScalarNameSpec.lean)
proves a numeric scalar label cannot equal `Malformed`, even with arbitrary
unit bytes. The [combined recursive audit](Qst01ScalarNameProved.lean) retains
all earlier theorem statements, premises, pins, audits and fixtures.

The [categorical name selector](Qst01CategoricalNameSelectors.lean) now covers
all valid answer words and nonzero word-sized label counts. It returns
`Invalid` for zero, `Malformed` above the count, and the actual stored string
at index `answer - 1` otherwise. The [storage proof](Qst01CategoricalStorage.lean)
resolves the current dynamic string-array slot and loads the physical bytes;
no replacement label reader or per-step execution premise is supplied.
Both actual public selectors agree on `Malformed` when the selected stored
label excludes that reserved literal. The conditional physical-byte read and
reserved-name exclusion are explicit initial-state premises, and storage is
preserved. These paths require no memory-cap or scalar-formatter premise.

Five [creation-backed fixtures](Qst01CategoricalNameFixtures.lean) execute the
actual public `createQuestion` at timestamp one with `Yes` and `No`, then
compare both actual selectors for Invalid, each valid index, an out-of-range
index and the maximum answer word. They retain the label count and registry
count after the name call. The [categorical recursive
audit](Qst01CategoricalNameProved.lean) covers physical reads, both complete
public entrypoints, coherence and fixtures.

Complete registry history, deployment-clock admissibility and the derivation
of the scalar bounds and categorical label premises from creation histories
remain open. This is partial QST-01 progress, not an additional completed
catalogue claim.

The source baseline remains main `4e35331bcc`, native solc
`0.8.39+commit.ce47f2c8`, SolidCore
`e35dfa436c3855f16a9ed15d251ec5c640dd4399` and Lean 4.36.0.
The existing [source checker](Current/check.py) pins the complete four-file
question-data closure. These are source-interpreter executions; no calldata
byte-codec, compiler/EVM or gas theorem is claimed.

```sh
python3 -B formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-labels
python3 -B formal/solidcore/inv45/Current/check.py "$PWD/solidity/contracts" "$SOLC_039"
```
