# INV-16 first-fix storage effects

From a checkout containing this extension, import `Inv16SetterStorage`.
The review baseline for its Solidity inputs is main `4e35331bcc`. The two map libraries differ from the earlier baseline `7afede4e20` only in their pragma (0.8.35 to 0.8.39). This extends the published
[Catalogue](../Catalogue/README.md) at the setter return and child-root assignment.

- `postRepresentation` derives the published `Readback.StorageRep` and both
  physical counter equalities from the pre-write representation, successful
  `SetNonzero`, and modeled word writes. The existing allocation and path
  laws preserve the old abstract rows. The new proof decodes the fresh
  words, frames the retained words, and derives the last node ID width
  from checked seed and pop allocations.
- `assignIndexSpec` distinguishes a globally unassigned question from a
  question with a reused index. The former writes the checked successor to
  the packed counter and the selected index. The latter writes neither word.
  A guard miss at one root can still reuse a globally assigned index.
- `retainedRead` transports lookup at a valid retained root across the setter,
  including a query that acquires its first global index. `retainedBranch`
  separately frames a retained branch pointer across both writes when its
  word is outside the setter's footprint and distinct from the child word.
- `firstFix` invokes the published Catalogue theorem. It derives the
  representation after the child assignment using `AssignmentSeparate` and
  supplies it to the existing guard, action trace, and public readback proof.

## Execution premises

The source bridge is the successful nonzero path through
`SecurityPoolQuestionMap.set` and `SecurityPoolPersistentMap.set`.
`effectsOf` takes the last word at each address from a chronological list
of modeled whole-word writes. `applyEffectsOf` proves that applying this
summary gives exactly the same storage as replaying the writes in order.
`SetterEffects` specifies the required final writes at the addressed
counter, fresh row words, and selected index. It also specifies which
represented words the trace leaves untouched. The proof consumes this
write summary, the two pre-write counter readings, and the published
decoded pre-write representation. The summary can omit observations of
slots outside the proof's footprint. Fresh row fields must fit their source
types. Packed writes use the original neighboring bits, including the high
192 bits of an index or counter word and the high 112 bits of a row's links
word. No initial values are needed for freshly allocated row fields.

To instantiate the certificate for a concrete normal completion, supply
the matching `SetNonzero` witness and the effect summary for the same
coordinator account and storage base. The source execution must choose
the assigned or reused uint64 index and use its zero extension as the
tree key. Reads must agree with the model during descent, leaf and optional
splice, and reverse pops. In particular, account for the unsigned key
comparisons, XOR and shift direction, `Math.log2` on nonzero XOR, the
one-based uint16 split, path and sibling order, zero-child joins, packed
writes from the successful checked increments, and the returned uint64
root. Match the last node-counter write and each fresh row's field writes
to that execution. Show the frame on retained row and index words and
the required last-write values, including preservation of packed neighbors.
The published decoded pre-representation does not constrain ignored fields
of old nodes or any unallocated row. If using a source read of an ignored
field, justify it separately.

At the coordinator, supply the successful setter response on the actual
parent root, the projected Zoltar question and encoded proposal, and the
same modeled storage effects and returned root. Match the reached call
and final assignment to the actual child branch. The assignment's computed
word must be distinct from both map counters, every allocated row word, and
every question index word for the stated post-assignment representation.
These are explicit address/frame obligations over wrapping uint256
addresses. The proof uses no general Keccak injectivity assumption.
Account and wrapper dispatch, preparation and admission, deployed storage
provenance, gas, reverts, rollback, zero-value writes, and EVM execution
correspondence remain outside this source-level certificate.

## Focused check

Use Lean 4.36.0 and native solc 0.8.39. Point `INV16_CATALOGUE_CACHE` at a
checked Catalogue build directory containing its Lean objects and the
generated getter and coordinator layout sources. Point
`INV16_SHARED_IMPORTS` at the colon-separated checked SolidCore and EvmYul
Lean import roots used by that build.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc \
INV16_CATALOGUE_CACHE=/path/to/catalogue-build \
INV16_SHARED_IMPORTS=/path/to/solidcore/lib/lean:/path/to/evmyul/lib/lean \
sh formal/solidcore/inv16/SetterStorage/check.sh
```

The check compares the setter and Math sources to the task revision hashes,
re-runs the published source and layout selection, checks the packed
`lastIndex` member, compares regenerated layout definitions with the cache,
and compiles only the new Lean module. The hash checks bind the reviewed
bodies. The compiler checks do not prove that running those bodies
establishes the supplied write trace.
