# INV-16 modeled setter trace

Baseline main `4e35331bcc`; the map libraries differ from the earlier baseline `f244fadbfe` only in their pragma. Import `Inv16SetterTrace` alongside the checked
[SetterStorage](../SetterStorage/README.md) dependencies.

`run` models the nonzero question-map setter. It selects a fresh or reused
index using the checked uint64 increment, descends from the supplied root, and
records the selected parents outermost first. Its 257 checks cover the 256 path
entries and the final stop. It allocates a leaf, optionally splices it with the
stopped subtree in unsigned key order, and pops the parents in reverse order.
Each pop rereads the modeled parent and places the changed subtree on the side
selected by the key. Zero-child joins return the other child without allocating.
Other joins use the current left representative key and the one-based XOR split
reduced to uint16.

Each allocation appends the checked counter write and the three row-word writes
to the same cursor that carries the new tree and root. Fresh index assignment
adds the two packed writes before the tree writes. Index reuse adds neither.
`certificate` projects a single successful result to `SetNonzero`, derives
the returned root width, and proves `SetterEffects` for the last writes of
that result. Its allocation invariant covers every ID in the fresh interval
and frames retained rows. It also proves field widths and frames every
unrelated index under `Separate`.

`postRepresentation` applies the SetterStorage theorem to sequential replay
of the modeled writes. `firstFix` supplies the modeled successful callback
to SetterStorage and derives the coordinator action trace and the public
readback after assigning the child root. Both take raw tree agreement with
the decoded input storage so the input model carries the concrete word fields.
The decoded pre-representation, counter agreement, valid state and parent root,
and guard miss remain inputs where used.

## Deployment boundary

The focused replay binds the reviewed setter and Math source hashes and
regenerates the relevant compiler layouts. A deployed proof still needs a
correspondence theorem from the actual successful coordinator call to this
model. That theorem must identify the account and fixed-tree base, parent
root, fork question and encoded proposal, and establish the input storage
representation and raw row view. It must relate source or bytecode execution
to the modeled index selection, descent, leaf and splice, and reverse pops,
including unsigned word operations, `Math.log2`, checked increments,
storage rereads, packed field updates, and the returned uint64 root. For
example, the splice test reads the stopped row from the pre-leaf model,
while Solidity reads it after allocating the leaf. The concrete
correspondence must account for the freshness and frame that make those
reads agree. Each modeled row write is grouped by whole storage word.
The counter and links packing preserve their input neighboring bits.
A compiler-level proof must connect any intermediate packed stores to
these modeled effects, including preservation of the counter's high bits
across successive increments.

`Separate` states the exact kind of address obligation used to convert
logical tags to wrapping uint256 slots. Each potentially written tag must
be disjoint from each different represented tag. This includes both
counters, all live row words, and every question-index word, even for an
unassigned question. Aliases among two unwritten tags are immaterial.
The child pointer store requires `AssignmentSeparate` in addition.
Any claim about another branch pointer needs its own setter and assignment
frame. These premises must be established for the deployment. The check
does not establish collision freedom or assume global Keccak injectivity.

Dispatch and storage provenance, coordinator preparation and admission,
gas, revert and rollback semantics, and zero-value deletion are outside
the modeled normal completion.

## Focused replay

With the [shared imports used by Catalogue](../Catalogue/README.md), the
checker builds the Catalogue dependencies in scratch. To reuse an existing
checked build, set `INV16_CATALOGUE_CACHE` to its absolute directory.
The command reruns source and layout binding with native
solc 0.8.39, builds SetterStorage and SetterTrace in a temporary directory
with Lean 4.36.0, and checks their printed axiom reports.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc \
INV16_SHARED_IMPORTS=/path/to/solidcore/lib/lean:/path/to/evmyul/lib/lean \
sh formal/solidcore/inv16/SetterTrace/check.sh
```
