# INV-51 Auction tree height and weights

At revision `7ad187b0c26c5ebc929765877f406ed6d741e488`,
`Inv51.catalogue` proves that every reachable state of the auction's
decoded tree model has exact stored heights and subtree lots, balance at
every node, strictly sorted inorder traversal by (minimum REP, bid ID),
and root height at most 137. `Inv51.reachable_invariant` also proves that
the number of nodes equals `bidCount`, all IDs are positive and distinct,
and no ID exceeds the counter.

The arithmetic uses natural numbers. With the sentinel at height zero
and leaves at height one, the minimum node count satisfies
`m(0) = 0`, `m(1) = 1`, and `m(h+2) = 1 + m(h+1) + m(h)`.
The structural lower bound and monotonicity give the cutoff.

| Height | AVL node lower bound |
| --- | ---: |
| 137 | 50,095,301,248,058,391,139,327,916,260 |
| 138 | 81,055,900,096,023,504,197,206,408,604 |

The ID cap is 79,228,162,514,264,337,593,543,950,335. The calculation
uses no floating point or logarithm.

## Run

From a checkout containing the pinned Git object and matching Solidity
sources and catalogue, use Python 3.10+, Lean 4.36.0 and native
solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc python3 formal/solidcore/inv51/check.py
```

The variables can be omitted when both tools are on PATH. The checker
compares the catalogue and complete Solidity import closure byte for
byte to the pinned Git blobs, compiles the closure without filesystem
imports, and checks ordered typed-AST statements and compiler-emitted
storage slots, types and offsets.
It then compiles only the INV-51 modules in a temporary directory and
audits the theorem dependencies against Lean's standard logical
axioms. The height recurrence, rotation content identities, and
lexicographic lemmas are adapted from the cached auction tree work.
The package has no cache or historical proof replay dependency.

## Source correspondence

The proof operates on decoded fields. The correspondence below is a
manual audit of the pinned implementation. The compiler check verifies
the layout used in that audit.

| Production source | Checked model |
| --- | --- |
| `submitBid` | `Auction.submit` increments `bidCount` under the uint96 cap, gives the new bid that ID, and publishes the recursively returned root. `Stored.insert` at the sentinel uses the preinitialized leaf, height 1 and weight `lots`. The projection admits a superset of successful submissions by abstracting the auction-specific admission and collateral checks. |
| `_before`, `_insert` | `Stored.insert` descends left on the exact price/ID comparison and right otherwise. `Stored.repair` tests left imbalance first, then right imbalance, and uses the comparator against the updated child root to select the inner rotation. `insert_growth` proves the child direction needed in each branch from the same insertion, including the fact that a repaired subtree does not grow. |
| `_refresh`, `_rotateLeft`, `_rotateRight` | `Stored.refresh` reads the child metadata and own bid lots. The rotations retain each bid payload, rewire the pivot and middle subtree, then refresh the old root before the pivot. Double rotation replaces the parent's child link while retaining the parent's old metadata until the outer rotation. `encoded_insert` connects this field-level computation to the AVL proof. |
| `_amount128` | The projection retains positive lots and the uint128 bound on the resulting total. `submission_weight_guard` identifies that total with prior lots plus the new bid. `refresh_widths` and `rotation_weights` provide local arithmetic facts for the checked operations. |
| Constructor, finalization, refunds and fee accounting | Empty genesis uses the zero sentinel. Finalization, refunds and fee accounting directly write only fields outside the tree projection. In particular `removedLots` and fee ownership are separate from raw subtree lots. Reverts and projected-neutral operations leave the modeled tree unchanged. |

`insert_entries` proves that every insertion retains the old payloads
and adds exactly one. `insert_ordered` proves strict inorder sorting
under the fresh-ID condition, which `submit_preserves` derives from
the incrementing counter. Both rotations preserve inorder entries and
total weight.

## Packed storage and committed calls

The [storage proof](Storage/README.md) connects packed field writes to refreshes
and rotations. The [insertion proof](Insertion/README.md) derives the published
root and count from those operations. Its `catalogue_of_history` theorem uses
the [frame proof](Frame/README.md) for other calls and rollback. The result
assumes separation of computed storage addresses and correspondence between
interpreter execution and the audited call traces.
