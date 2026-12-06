# INV-51 insertion refinement

`Inv51.Insertion.catalogue_of_history` proves that every engine state in the
modeled committed history represents an auction whose stored heights and lots
are exact at every reachable node, whose children differ by at most one level,
and whose inorder traversal is strictly ordered by minimum REP and bid ID.
The bid counter is at most 2⁹⁶−1 and the published root has height at most 137.
The theorem applies to the source trace and storage separation described below.

## Proof structure

- `Inv51InsertionTree` relates the packed reads to `Stored` at a concrete
  root ID. The representation separates the parent, left subtree and right
  subtree by ID and reserves zero for the sentinel, whose height and lots
  are both zero. The link and refresh lemmas rebuild the representation on
  the resulting storage. The rotation lemmas apply both rewire operations,
  then refresh the old root and the pivot in that order. Each step frames
  the subtrees that it does not own.
- `Inv51InsertionRun` models the conditional comparison, child read,
  recursive call, child write, checked refresh and both ordered imbalance
  tests. Its induction proves that a successful trace represents
  `encode (insert x t)`. It uses growth of the descended child to establish
  that an inner rotation has a nonzero pivot. The induction preserves the
  sentinel and every record outside the old tree and fresh ID. Recursive
  operations also preserve every word outside the node mapping.
- `Inv51InsertionSubmit` increments the uint256 counter under the uint96
  cap, writes the bid header and both payload words, sets the fresh leaf's
  height and weight, reads the old root, executes insertion, and publishes
  the returned root in the uint96 field. The history maintains zero child
  links beyond the published counter, which supplies the fresh leaf's
  links without adding writes absent from Solidity. The counter bounds on
  existing entries make the ID fresh. The published root's uint128 cache
  implies the abstract submission's total lots guard.
- `Inv51InsertionHistory` projects packed reads into `Frame.TreeCells`.
  It composes successful submissions with retained neutral calls and failed
  frames via `Frame.committed_frame`. The bridge preserves the tree and
  unused links under equality of the projected fields, even when adjacent
  nonprojected fields change.

## Source and interpreter boundary

The checker compares the Solidity import closures and the catalogue with the
pinned Git source at `7ad187b0c26c5ebc929765877f406ed6d741e488`. It checks
typed AST statement order and resolved write and call
edges, and validates compiler layout. The Lean trace uses the pinned
`bids` and `nodes` mapping slots 15 and 17, counter slot 8, and root slot 18.
`Separation` is an explicit hypothesis on the computed 256-bit word addresses,
including modular relative-slot addition. It covers distinct node words,
distinct bid words, node-to-bid pairs and both scalar words against the mappings.
The supplied mapping base must implement Solidity's padded-key and slot hash.

Applying the result to a Solidity interpreter requires correspondence between
its successful executions and these traces. This includes Solidity storage
references remaining bound to the same mapping entry across recursion, reads
observing previous writes, packed writes preserving neighboring fields, and
uint96 and uint128 conversions and checked arithmetic following the audited
branches. Successful refresh bounds both child heights below 255 before the
imbalance comparisons and bounds both uint256 partial sums by the uint128 total.
The comparison uses full uint256 prices and unsigned IDs.

The pre-increment admission checks, collateral reads and deposit accounting,
and the post-publication bidder index and event are abstracted by equality of
the projected fields at the two boundaries. The same projection correspondence
is required for modeled neutral and failed call frames. Its justification uses
the pinned controller pairing and the call argument in [Frame](../Frame/README.md),
including static execution, callback restrictions and snapshot restoration of
failed frames. It requires separation or masking of any nonprojected writes
from the projected fields, including other mappings and arrays that share the
contract's address space. The proof leaves interpreter execution, address
collision freedom and snapshot semantics as premises. Its success direction
establishes preservation given a successful execution, with no liveness or gas
claim.

## Validation

From the repository root, with Lean 4.36.0 and native solc
0.8.35+commit.47b9dedd:

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc python3 -B formal/solidcore/inv51/Insertion/check.py
```

The check compiles the current Lean sources and dependencies in a temporary
directory, checks for proof holes, and audits the insertion and catalogue
theorems against Lean's standard logical axioms. The source checks compile the
pinned Solidity inputs directly. No cached proof build or historical replay
is required.
