# INV-52 physical append

This extension starts at repository baseline `0909d7166e`. It uses the
published [Inv52 append and ceiling proofs](../Inv52.lean) and the
[checked source binding](../Inv52Source.lean).

`layout.py` extracts both production owners' `frozenHistory` entries
from solc 0.8.35 `storageLayout`. The Store starts at slot 6 in
`SecurityPoolReporterLedger` and slot 9 in `SecurityPoolSettlementBook`.
The relative layout is identical. The count occupies the low 64 bits
of Store word 0, and Store word 1 is the mapping seed. A row starts at
`keccak256(pad32(id) ++ pad32(seed))`. The first row word contains the
timestamp, size, left and right lanes. The second contains the next
lane, and the third contains the full checkpoint value. Slot additions
wrap modulo 2²⁵⁶. Replay compares the compiler output with the Lean layout
constants.

- `execute_model` checks the physical writer's guard, join decision,
  checked size arithmetic and allocation against `Inv52.append`.
- `append_frame` starts with represented memory and a valid store. It
  constructs the memory returned by a successful leaf or join append,
  derives the new count and exact allocated row, and frames all storage
  words outside the four touched addresses. It also proves decoded
  ceiling equality for every retained head, including zero, and every
  deadline.
- `checked_suffix_refines` starts at the end of the checked append prefix.
  It reads the packed counter, evaluates the checked pre-increment, writes
  the new count and assigns the same word to local `id`. The interpreter
  evaluates that local as the key of `self.nodes[id]` and, after popping
  both body scopes, collects it as the internal call's named return.
  The theorem derives equality with the state computed by `writeTail`
  and carries through the physical execution, representation and ceiling
  results of `checked_writes_refine`.

The separation premise compares final word addresses. Every represented
row word must be distinct from the count word. Each word of the fresh
row must be distinct from every word of every other uint64 row, including
row zero. Distinct word offsets within the fresh row follow from modular
addition and are proved directly. This premise is a condition on
addresses returned by the hash calculation. The post-state is derived
from the actual updates.

The suffix theorem assumes that the imported checked append function
ends with the two lowered assignments and named return binding shown
in `allocateId`, `storeNode` and `appendReturn`. At the prefix boundary
it assumes the three local scopes in `suffixLocals`: the inner scope
has `size`, `next`, `right`, `left` and the unused `first` alias, the
outer body scope is empty, and the callee frame has `self` bound to the
Store slot and layout, the arguments, and an arbitrary old word in
`id`. The row fields in those scopes are the fields of the model's
`newNode`. The storage premise is `Represents` at that boundary, along
with `Valid s`, `head ≤ s.lastId`, `timestamp < 2^48`, `value < 2^256`,
a successful `append s head timestamp value = some t`, and
`Separated base (s.lastId + 1)`. The suffix runs with positive statement
fuel. Its word bounds follow from these premises.

Replay compares the extracted suffix and return binding with their
expected Lean representations. It runs the checked prefix to validate
the boundary scopes on the fixture inputs.
The full `HistoryProbe.put` fixture compares returned IDs and every
populated storage word across leaves and joins, including a nonzero
next link and nonzero padding in the counter and first allocated row.
Universal correspondence of the prefix to those entry premises,
production caller transactions and compiled EVM execution remain open.

## Focused replay

Use the pinned Lean and built SolidCore setup documented for
[INV-52](../README.md#replay). The extension rebuilds only the published
INV-52 inputs and its own modules, recompiles the two layout outputs,
runs the checked probe and audits the new proof axioms.

```sh
SC=/path/to/built/patched/solidity-lean \
LEAN=/path/to/lean \
SOLC_035=/path/to/solc-0.8.35 \
bash formal/solidcore/inv52/PhysicalAppend/replay.sh
```
