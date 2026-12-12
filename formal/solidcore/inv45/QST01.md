# QST-01: current creation-clock and reserved-answer refinements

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
complete reserved classifier/call, getter body, selector and fixtures. The
all-word public malformed-classifier correspondence and the other classifier
branches remain open. This is partial QST-01 progress, not an additional
completed catalogue claim.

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
