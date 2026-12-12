# INV-51 preservation across committed admissions

`Inv51.Committed.catalogue_of_digest_history` proves the literal INV-51 clauses
at each modeled committed snapshot of one auction. Its baseline is
`b8b97173aabe5a6192a67d8cc8a50ea9bbad5c56`.

- `PackedCaches` follows the actual packed child links from the published root.
  At each node it proves the stored height equation, both balance inequalities,
  and the stored subtree lots equation using the full bid lots word. The zero
  sentinel has zero caches, so `packed_leaf_height` gives height one.
- `PackedInorder` traverses those links and reads full minimum REP and bid IDs.
  Its list equals the model's inorder list, which is strictly ordered by
  minimum REP and then bid ID.
- `AuctionRep` and `Invariant` link the packed counter to the model's node
  count and give positive, distinct IDs within the counter and the uint96 cap.
  The AVL minimum-node recurrence gives the bound of 137 on the packed root
  height.

## Proof composition

`InsertWrites` threads the same storage through recursive descent, child-link
publication, the published `Refresh.refreshWrites`, and the ordered balance
branches. `balanceWrites` runs the published `Refresh.rotateWrites` for both
single rotations. For each double rotation it runs the inner rotation,
publishes the inner pivot in the parent link, then runs the outer rotation.
Each rotation refreshes the old root before its pivot. The Refresh bridge's
whole-memory equalities identify these paths with the existing insertion
trace, including both rotation choices and the unchanged balance branch.
`insertWrites_iff` lifts those equalities through the recursive trace.

`Admission.toSubmit` identifies the ordered writes with an insertion submission.
`CommittedHistory.toHistory` lifts that conversion through admissions and
neutral frames. The published `Insertion.history_refines` then supplies the
reachable auction state and its packed storage representation. The unused-ID zero-link property supplies the fresh leaf's
links and is preserved for the next admission.

## Correspondence premises

1. **Mapping encoding.** Interpret `preimage` as the big-endian concatenation
   of two 32-byte words, the zero-extended uint96 ID and the uint256 mapping
   slot. `preimage_eq_iff` recovers the ID and slot from equality. Thus unequal
   IDs in one mapping have distinct preimages, and every node preimage (slot
   17) differs from every bid preimage (slot 15), including at equal IDs.
   Instantiate the supplied digest with the EVM's Keccak-256 on those bytes.
2. **Addresses.** `AddressAssumptions` requires disjoint derived word ranges
   for distinct preimages across both domains, after adding offsets 0 through
   2 modulo 2²⁵⁶. It also excludes counter slot 8 and root slot 18 from those
   ranges. Separation of different offsets of one base follows from modular
   cancellation. The cross-entry conditions are explicit Keccak address
   assumptions. Even distinct base hashes can give overlapping derived
   slots. The proof makes no claim of collision freedom for Keccak.
3. **Successful execution.** A concrete engine execution must supply an
   `Admission` trace for its successful tree writes. This requires
   correspondence for storage references across recursion, read-after-write
   behavior, mask widths and neighboring fields, numeric conversions, unsigned
   comparison, and checked arithmetic. The Refresh bridge checks height and
   both uint256 additions before the uint128 total. A successful refresh
   bounds the child heights so the following uint8 imbalance additions fit.
   Admission guards supply positive lots, the fresh ID below the cap, and
   the leaf's uint128 lot bound.
4. **Committed projection.** Provide the initial zero projection and the
   prefix and suffix projection equalities around admissions. Provide the
   projected traces for other frames, including snapshot restoration on
   revert and the audited controller and callback restrictions. These
   equalities require masking or disjointness for writes to other packed
   fields, mappings, arrays, and scalar slots as applicable. The theorem
   works on one fixed engine's storage snapshots and makes a preservation
   claim conditional on this correspondence. Gas and admission liveness
   are outside its scope.

## Focused replay

Use Python 3.10+, Lean 4.36.0, native solc 0.8.35+commit.47b9dedd, and the
baseline Git object.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc \
  python3 -B formal/solidcore/inv51/Committed/check.py
```

The variables may be omitted when the tools are on PATH. The checker
compares the catalogue, Solidity import closures, and inherited Lean sources
with the baseline. It checks compiler-emitted AST statements, call boundaries
and storage layout, then compiles only the INV-51 proof dependencies and this
extension in a temporary directory. It checks for proof holes and audits
theorem dependencies against Lean's standard logical axioms. The replay needs
no cached objects, generated repository files, or historical suite.
