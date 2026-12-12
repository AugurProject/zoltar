# INV-09 retirement request mutation

The mutation projection targets main `4e35331bccf864d51559617cd82986ab517b20bc`. All 17 pinned typed bodies are unchanged from the previous pin `2f71e69de8`. It extends the existing INV-09 request proof at the index boundary.

## Checked results

| Solidity operation | Lean result |
| --- | --- |
| `_detach` clears a singleton root or bypasses the selected leaf and its parent. | `Detach` follows a decoded path to the leaf at the selected mapping key. `Detach.perm` counts exactly one removed occurrence. `Detach.sublist` preserves the order of the survivors and `Detach.ordered` preserves price ordering. `Detach.of_member` constructs a projected bypass given membership, and `member_represents` reads back that member at its own mapping key in a represented snapshot. |
| `_insert` either installs the leaf at an empty root or follows the right child's minimum key at each branch and splits the terminal leaf. | `insertRoot` uses the Solidity price and position-ID comparison, including ties. The position-ID lookup is keyed by the node index. Insertion adds exactly one occurrence and preserves the price ordering needed by eligibility queries. |
| `_balance` may refresh only, rotate once, or rotate a child and then the parent. | Each rotation is an in-order reassociation. `Repair.leaves` preserves the exact leaf list under either rotation, arbitrary ancestor context, and composition. `Repair.weight` preserves both modes. `represents_branch_of_refresh` derives the full and retained cache equations from successful checked additions given the child representations and link and price readbacks. |
| The request moves the leaf from active to next and sets its retained amount to the target. | `requestTrees_of_edits` derives both permutations and both output ordering premises of `RequestTrees`. Its frame lemmas give exact membership with multiplicity via the permutations, unfiltered full and retained totals, and both eligible totals at any threshold. `RequestTrees.stored_weight_frame` transfers the unfiltered totals to represented root words, including empty roots. `request_transition_of_edits` derives the reservation subtraction from strict reduction and applies the existing full/retained/retained query theorem. |

A zero target adds zero retained weight to next while adding the original full weight. Moving a leaf with a nonzero old retained word subtracts that old word from active's retained total. The request theorem uses active's full total and leaves the current cohort fixed.

## Runtime correspondence still required

The source check compiles the current checkout with solc, pins the compiler input closure, checks exact body fingerprints selected from the typed AST, and reruns the existing projection checks for storage offsets, guard expressions, and cohort query wiring. The mutation definitions are handwritten against those bodies. The checks bind the syntax and the selected layout to this revision. A proof about actual successful executions still needs the following links.

- Decode `positions[id].node`, cohort roots and node storage into the input trees, with input price ordering, nonzero unique and disjoint reachable mapping indices, consistent parent links, and valid min-key and aggregate caches. In particular, branch `positionId` must be the position ID of its leftmost leaf. The existing `Represents` includes the price and weight caches and omits the parent and position-ID words. The proof uses distinct active and next roots and the same logical current root at both observations. Reachability of those invariants through cohort setup and promotion is outside this projection.
- For detach, identify the actual root-to-leaf path from the Solidity parent reads and show `_attach` replaces its old child (or the root) with the sibling. For insertion, read the leaf price and position ID, identify the actual cursor path and nonzero children, establish the `++lastNode` key is fresh, and show `_branch` and `_attach` splice only the selected branch. The Lean bypass and insertion describe those edits without reconstructing the storage writes or execution trace.
- For repair, extract the realized local rotations and reconnect them at each saved parent cursor. The theorem covers any sequence of the two allowed reassociations, so AVL height bounds and the numerical rotation guards are unnecessary for its frame conclusion. Runtime extraction must still show that the code follows the projected topology, including the intermediate attachment in a double rotation. To obtain represented storage outputs, instantiate the local refresh theorem at each actual write using the new child links, refreshed child caches, checked-add success, and parent endpoint readbacks. Untouched subtrees must retain their representations.
- Establish that the actual writes respect these projections across `_touch`, `_push`, and the request's batch, order, target and reservation steps. The checked bodies show fee and health-tag writes in the push path and bookkeeping writes in the order and reservation path. A storage-level proof still needs address non-aliasing, preservation of all other projected leaf fields and current-cohort words, and linkage from the successful subtraction argument to the stored reservation. Fenwick consistency, fee and health-tag semantics, arithmetic and gas failures, and public ledger transaction behavior are outside the proved frame. Existing query readback applies once the endpoint representations and successful query observations are supplied.

## Reproduce

From the repository root, run

```sh
python3 -IB formal/solidcore/inv09/Mutation/check.py \
  --solc /tmp/zoltar-solc-0.8.39 \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean
```

With `--imports /path/to/checked/imports`, the checker reuses the supplied INV-09 `.olean` objects. Use imports checked against this checkout and the same Lean version. The Solidity checks, mutation compilation and transitive axiom audit still run. Historical replay is deferred.
