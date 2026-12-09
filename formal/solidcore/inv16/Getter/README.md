# INV-16 read-only getter

`Inv16FreshRoot.Getter.treeAgreement` proves that the production
`SecurityPoolPersistentMap.get(Store storage, uint64, uint256)` loop returns the
same uint256 as `lookup` for a represented root whenever fuel is at least the
representation's height. The proof covers a zero root, a matching leaf, a
mismatched leaf, and both branch directions. Fuel counts visits to nonzero roots,
so the loop can exit at zero even after all fuel has been spent.

`questionAgreement` composes that result with `SecurityPoolQuestionMap.get` and
the existing `QuestionMap.questionValue`. The external question ID addresses the
index mapping. Only the zero-extended uint64 index enters the tree. An index of
zero returns zero for any root and fuel (`questionUnassigned`). A zero root
returns zero for every index and fuel (`questionZeroRoot`).

`maskZero_iff` proves that on the branch path the uint16 subtraction is in range
and the uint256 masked test is zero exactly when the natural key's
`testBit (bit - 1)` is false. False selects left and true selects right. Shifts
at or beyond 256 give a zero mask and a false natural bit for a uint256 key, so
the proof does not need a separate upper bound on the branch bit.

## Source and storage binding

The checker uses solc 0.8.39 on the production sources at the current checkout
(main `4e35331bcc`). It checks the selected AST declarations and getter bodies,
including the resolved call from the question library to the tree library. A
storage-layout probe embeds the imported production question store and supplies
the relative slots and byte offsets to Lean. The question store starts with
the tree and has its index mapping at slot 2. Within the tree store the counter
and nodes mapping occupy slots 0 and 1. A mapped node stores key and value in
slots 0 and 1, then packs left, right, and bit into slot 2 at byte offsets
0, 8, and 16. The decoder uses the imported SolidCore Keccak implementation on
the 32-byte big-endian key followed by the 32-byte big-endian mapping slot.
Storage slot additions wrap as uint256 words.

## Remaining conditions

- Supply the actual storage account's slot reads and the base slot of the
  storage reference passed by the caller. The layout probe determines offsets
  relative to that reference. It does not identify a caller's account, base,
  or root argument.
- `TreeStorageRep` requires equality of the model's allocated decoded lookup
  table with the table obtained from the packed slots and counter. It places no
  constraint on model rows outside that prefix. `questionAgreement` also
  requires agreement on the index for the queried question. A finite
  `Represents` derivation for the supplied root establishes that all reachable
  nonzero IDs have assigned decoded rows. Establishing these conditions for
  production snapshots and callers remains external. The proof does not assume
  hash injectivity, index uniqueness, or Patricia prefix correctness.
- The binding uses a source-level interpretation of the selected bodies. The
  checker confirms their shape and layout, while Lean proves the read result
  for that interpretation. Applying it to bytecode still requires the
  compiler/EVM correspondence for these storage reads, checked word
  operations, and return/control flow, with enough gas for normal completion.
  The proof's fuel is a visit bound, independent of gas or interpreter steps.

## Check

Run `sh formal/solidcore/inv16/Getter/check.sh` with `LEAN` and `SOLC` pointing
to Lean 4.36.0 and solc 0.8.39. Set `INV16_GETTER_IMPORTS` to the
colon-separated directories of already checked `Inv16QuestionMapNonzero`,
`SolidCore.Solidity.Keccak`, and their transitive imports. The checker uses
a temporary directory for the new layout module and proof. It reports the
axioms of the branch and agreement theorems.
