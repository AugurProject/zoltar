# INV-16 persistent tree

Import `Inv16Tree` for `Inv16FreshRoot.successfulInsertionTree`. Given a valid input
root, a 256-bit key, a nonzero value and a successful modeled seed and reverse
pop sequence, it proves that:

- The descent uses at most 256 branch entries and every push index is below 256.
- The allocation prefix extends and every old allocated row is unchanged. The
  returned root is nonzero and satisfies `ValidInput`.
- At every sufficiently large common lookup fuel, the returned root yields the
  inserted value for the updated key and the same result as the input root for
  every other key.

`Inv16Preservation` also exports `successfulEmptyInitializationValidInput`.
`Inv16PathBound` owns the shared `RepresentsBelow` predicate.

## Check

Run `sh formal/solidcore/inv16/Tree/check.sh` with Lean 4.36.0 on PATH, or set
`LEAN` to an absolute executable path. The checker verifies the Solidity
SHA-256 digests before compiling in dependency order into temporary storage.
`INV16_SOURCE_ROOT` can point to a checkout root when the proof package is
stored separately.

To reuse the five checked dependencies through `Inv16ValidPops`, set
`INV16_CHECKED_DEPENDENCIES` to a colon-separated list of absolute import
directories. Use only artifacts built from the corresponding bundled Lean
sources with the same toolchain. This mode checks `Inv16PathBound`,
`Inv16Preservation`, and `Inv16Tree` in that order.

## Solidity correspondence still required

The hashes bind the source under discussion to main
`4e35331bccf864d51559617cd82986ab517b20bc`. There `SecurityPoolPersistentMap.sol` differs
from the audited revision `348eed4c77022d0a0bc7350e4575b24e36e26830` only in its pragma
(0.8.35 to 0.8.39); the three OpenZeppelin files are unchanged. Applying the theorem to a concrete
execution still requires the following correspondence:

1. Decode `Store.lastId`, `Store.nodes`, and each root as unsigned words. Zero
   is the empty root, positive IDs through `lastId` are allocated, and the
   decoded rows use `bit == 0` for leaves. Reachable input rows must satisfy
   `ValidInput`, including correct representatives, routing polarity, and
   strictly descending branch bits. Concrete store initialization and the
   provenance of roots supplied by Solidity callers need to establish this.
2. Relate Solidity's unsigned comparisons, XOR, mask and shift to the model's
   natural-number operations and `testBit (bit - 1)`. In particular,
   `Math.log2` must agree with `Nat.log2` for the nonzero XOR differences
   used in descent and valid joins. The join uses a one-based split and a
   `uint16` conversion corresponding to reduction modulo 2^16.
3. Relate the nonzero arm of `set` to `Descent`, `insertAtStop`, and
   `runPops`. The concrete loop must push the current parent before following
   the selected child, then pop in reverse order by decrementing depth before
   reading. The seed must allocate the leaf and use the same unsigned key
   ordering for an optional splice. The pop must reread the saved parent in
   the current store and join the changed child and saved sibling in their
   original left/right order. For `_leaf` and `_join`, successful checked
   `uint64` increments and writes must agree with `allocate`, including
   retaining all other rows, and empty-side joins must leave the store intact.
   A concrete successful call must supply the corresponding model successes
   with the same returned root and final store.
4. Relate `get` on decoded roots to `lookup` at sufficient fuel, including
   the zero result for an empty root or a mismatched leaf. The model's
   `Option` distinguishes those zero results from insufficient fuel or
   missing allocated rows.

The theorem covers successful nonzero point updates. Zero-value deletion,
`floor`, transaction failure behavior, and the question-index, fork-root, and
outcome-encoding rules needed for the full inherited-fixing invariant are
outside this tree package.
