# INV-45 at be7b56b45c

[Model.lean](Model.lean) proves INV-45 for the scalar branches of
`isMalformedAnswerOption` and `getAnswerOptionName` in a source projection.
For every valid tick of a fixed scalar question, `publicLabels` gives the
returned byte list, injectivity, monotonicity of the underlying fixed-point
integer, and exact numeric and byte labels at both endpoints. Neither
endpoint has a tick suffix.

## Source correspondence

[check.py](check.py) pins all four Solidity source files in the import
closure and compiles those exact bytes with solc 0.8.39. It checks both
public selector signatures and the scalar storage layout. The table maps the
relevant source computations to the Lean definitions and proofs.

| Solidity | Lean |
| --- | --- |
| `ZoltarQuestionData._classifyScalarAnswer` | `classify` uses the actual reserved mask and right shifts, and projects uint120 casts as reduction modulo 2^120. `reservedSlice` proves the mask/slice identity. `decoderSumFits` bounds the widened addition. `decoder` identifies Invalid with the zero word and accepted ticks with the unique canonical split. `malformedExactly` characterizes all remaining uint256 words, including when stored ticks are zero. |
| Public scalar branches | `malformedStatus` and `nameFor` project the two public return paths, including Malformed taking precedence over Invalid when both classifier flags are set. `answerName` passes the decoded second numerator, stored unit, ticks and signed bounds to `scalarLabel`. |
| `ScalarOutcomes.getScalarOutcomeName` | `scalarArithmetic` proves wrapped subtraction yields the full unsigned distance, the split products and sum fit, and wrapped signed addition gives the in-range interpolated integer. The remainder test equals the mathematical remainder test used to append the tick suffix. |
| `ScalarOutcomes.absoluteInt256` | `absoluteExact` covers both sign branches, including the minimum signed word. The magnitude fits in a uint256. |
| `DecimalStrings.toString` | `countDigits` and `writeDigits` project the count and backward-fill loops, tracking the initialized suffix during filling. `decimalLoops` identifies that suffix with the reversed remainder digits and `decimalCounterFits` bounds the count by 78. `unsignedDecimalMatches` covers the separate zero return and relates the result to the reused decimal math. |
| `intToDecimalString`, `zeroPadLeft` and suffix concatenation | `trimMatches` proves division before padding produces the same bytes as padding to 18 digits and stripping trailing zeroes. Its induction proves nonzero fractions and widths throughout the trim. `padded` projects the zero-fill and copy loops as list replication and append, with truncated width subtraction covering the early return. `renderer`, `tickSuffixMatches` and `labelMatches` compose the sign, decimal point, optional opaque unit bytes and optional ASCII tick suffix. |

## Assumptions and remaining obligations

- Public scalar entry assumes an ABI-decoded uint256 answer and a question
  whose outcome-label array has length zero. The decoder takes its stored
  uint120 tick count, including zero for an unregistered question.
- Valid-tick labels assume the same question and unit for all comparisons,
  positive uint120 ticks, strictly increasing int256 bounds, and a valid
  decoded numerator. The renderer models the unit as a finite byte list.
  Units may be empty or contain arbitrary byte values, spaces and text
  resembling a tick suffix. There is no UTF-8 or unit-length restriction
  in the list theorem.
- The projection takes logical storage reads and standard Solidity casts,
  checked arithmetic, byte indexing, array allocation and concatenation
  semantics as its source correspondence. It assumes well-formed storage
  and sufficient resources for memory, return data and gas. It proves
  the concrete arithmetic bounds separately.
- The generated-model replay now proves valid-tick labels through the actual
  public selector, classifier, storage alias and string-loop memory effects.
  It retains the original stored-word and stored-byte premises. The separate
  all-word classifier projection is not a generated execution theorem for
  malformed or Invalid answers. ABI byte-codec correctness, question creation
  or registry reachability, gas bounds and compiler/EVM correctness remain
  outside this claim. Categorical branches are outside INV-45.
- The source-projection replay uses the pure bodies of `Inv45Arithmetic`,
  `Inv45Decimal`, `Inv45Text` and `Inv45Labels`. Its recursive audit permits
  `propext`, `Classical.choice`, `Quot.sound` and native Boolean-equality facts
  from the reused decimal-length base case. It rejects all other axioms,
  including `sorryAx`.

## Replay

### Current generated scalar helper

`Inv45MainPrefix.generated_prefix` executes the six current scalar arithmetic
statements selected from `getScalarOutcomeName`: wrapped subtraction,
the two split-arithmetic declarations and wrapped signed addition, including
their initial local declarations. It produces the established fixed-point
interpolation formula under the original signed bounds, strictly increasing
range, positive uint120 ticks and valid payout premises. `decomposition`
also identifies the remainder used by the tick suffix. `bounds` proves
the remainder product is below `2^240`, each checked term fits and the
sum is no greater than the full distance. The signed-word proof covers
crossing zero and the complete int256 range.

`Inv45MainFormat.execution` and `call` execute the complete current generated
`intToDecimalString` body at 18 decimal places for every int256 value. The
returned bytes equal `Text.signed`, including both integer and fractional
branches, sign, decimal conversion, numeric zero trimming and reduced-width
padding. They retain the original fuel bounds and resource premise, preserve
the caller's state and existing memory, and restore its locals across the call.
Six fail-closed native fixtures execute the actual generated formatter body.

`Inv45MainScalar.execution` and `call` compose the numeric prefix with the
formatter, optional opaque unit bytes and optional tick suffix through the
complete current generated `getScalarOutcomeName` body. The result is the
original `Text.label` specification, under the public claim's positive uint120
ticks, valid payout and increasing int256 bounds. The original `fuel+103` and
`fuel+104` bounds, sufficient-memory premise, state and existing-memory
preservation, and caller-local restoration are retained. The suffix condition
reads the actual stored remainder product; `decomposition` proves that its
remainder equals the mathematical remainder in `Scale.tag`. Five generated-body
fixtures cover endpoints, distinct tick suffixes for colliding numeric values,
and arbitrary unit bytes including `255` and `0`.

The numeric loop has both the existing exact-frame theorem and a theorem for
arbitrary local-frame layouts, preserving all other visible locals and every
nonlocal runtime field. `normalized` proves the trimmed fraction's bounds and
power-of-ten restoration. `trimMatches` connects reduced-width padding to the
original strip-after-padding byte specification. The padding proof covers
every fitting width up to 18, including zero.

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-scalar-core
```

`--with-scalar-core` remains a partial helper replay and does not by itself add
INV-45 to verified catalogue coverage. For the complete current public claim:

```bash
python3 formal/solidcore/prove_inv32.py "$MODELS" "$SOLIDCORE" --with-labels
```

`Inv45.Public.scalarLabels` retains its original statement and `fuel+116`
bound. The proof executes the current `_classifyScalarAnswer` valid-tick path,
including the reserved-bit check, flag, uint120 numerator casts, stored ticks
and sum check. It binds the actual getter body, captures the question storage
alias once, reads its pinned packed/signed/string members, calls the current
scalar helper and lifts the result through public selector `2895153088`.
The returned bytes retain injectivity, numeric monotonicity and both endpoints.
The recursive axiom audit permits only the standard axioms and native
Boolean-equality facts used by the current generated-model binding. The full
replay retains the six formatter and five scalar-helper execution fixtures.

Reusable patterns, word reads, byte operations and call glue are separated from
the removed scalar helper bindings. Moved declarations retain their names and
statements. Historical library and getter bindings keep their original
obligations as optional sources; current entrypoints require the new refinements.

### Source projection and compiled fixtures

Use Python 3, Lean 4.36.0, a Mathlib checkout with built Lean 4.36.0 modules
and dependencies, and native solc 0.8.39 (`SOLC_039`). The optional executable fixtures
also need Anvil on PATH or the absolute binary path in `ANVIL`.

```bash
MATHLIB=/path/to/built/mathlib \
  bash formal/solidcore/inv45/Current/replay.sh --evm
```

The checker writes only to a temporary directory outside the repository.
The optional fixtures deploy freshly compiled `ZoltarQuestionData` to a
loopback Anvil instance and call both selectors. They cover adjacent
colliding values, suffix-like long unit bytes, both int256 endpoints,
positive trim and leading-zero padding, the maximum uint120 tick count,
both reserved-mask boundaries, malformed payloads and an unregistered
question.

## Validation results

With Lean 4.36.0, SolidCore `e35dfa436c3855f16a9ed15d251ec5c640dd4399` and
solc 0.8.39, the replay with `--evm` on the main source bytes passed: four source
hashes, two selector signatures, the scalar storage layout, the axiom allowlist,
and all 20 Anvil fixture cases with 40 public calls.

These results were recorded before the move to Lean 4.36.0 and SolidCore
`64889b3f72f0a773f92d17fcc5f7409c12549626` and have not been re-recorded.

- Focused replay with Lean 4.28.0 and solc 0.8.35 passed with Lean warnings
  treated as errors. It verified four source hashes, two selector signatures
  and the scalar storage layout. The axiom allowlist passed. The Anvil 1.5.1
  fixtures passed all 20 cases and 40 public calls.
- `bun run ensure-contract-artifacts` passed. The repository test runner
  with `--preload ./bun-test-setup.ts solidity/ts/tests/questionData.test.ts`
  reported 59 passed, 0 failed and 11 expect calls.
- The same runner with `--test-name-pattern 'scalar slider values match the contract' solidity/ts/tests/zoltar.test.ts`
  reported 1 passed, 0 failed and 40 filtered out.
