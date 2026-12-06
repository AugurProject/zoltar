# INV-51 refresh and rotation write refinement

The proof starts at auction source revision `f0c26b3d71`. The existing
[storage proof](../Storage/README.md) proves masked field writes and framing.
The existing [insertion proof](../Insertion/README.md) rebuilds the tree
representation from successful storage traces. This bridge starts with the
source-ordered packed reads and writes and derives those traces.

`refreshWrites_prestate` characterizes the entire refresh result. It reads
the child IDs and heights from the link words and checks the uint8 increment.
After writing height, it reads subtree lots and the full uint256 bid lots
word, checks both uint256 additions, and checks the uint128 narrowing. The
height write preserves the links and lots used by those reads, so both new
cache values are functions of the refresh pre-state. The result is the input
memory with exactly the two masked writes when the height and lots fit, and
`none` otherwise.

`rotateWrites_eq` identifies the entire ordered rotation trace with the
existing storage trace. It reads the pivot and middle link before the two
link writes, then refreshes the old root before the pivot.
`rotateWrites_left_rep` and `rotateWrites_right_rep` give the concrete
post-state reads at **both** the old root ID and the returned pivot ID,
assuming a pre-state tree representation with a pivot on the appropriate
side and a successful trace. For a left rotation, the old root's new cache
comes from its pre-state left subtree, own bid lots, and the pivot's
pre-state left subtree. The pivot's cache uses that newly written cache,
its own bid lots, and its pre-state right subtree. For a right rotation,
the old root uses the pivot's pre-state right subtree, its own bid lots,
and its pre-state right subtree. The pivot uses its pre-state left
subtree, its own bid lots, and the newly written old-root cache. The
theorems also identify the returned pivot from the pre-state link, prove
the new back-link to the old root, rebuild the full packed tree
representation, and preserve the insertion proof's frame outside the
original tree. The original root and pivot caches may be stale.

## Simulation boundary

The checker compares the current Solidity import closure with the pinned
Git revision and checks the native compiler's field layout and the ordered
source statements for `_refresh`, `_amount128`, `_rotateLeft`, and
`_rotateRight`. The Lean proof uses a supplied mapping-base function and
`Separated` on the resulting word addresses. A Solidity interpreter or
bytecode simulation still needs to show that its tree calls use widened
uint96 IDs, derive the specified mapping addresses, keep storage references
bound across writes, and implement the audited reads, masking, and checked
arithmetic. `none` is trace failure. Relating it to a revert and restoring a
transaction snapshot requires interpreter semantics. The proof covers these
local bodies. Public call dispatch, recursive insertion execution, and
committed-history simulation remain outside this bridge.

## Focused replay

Use Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc python3 -B formal/solidcore/inv51/Refresh/check.py
```

The checker compiles the new bridge and its transitive Lean source
dependencies in a temporary directory, then audits the seven public
theorems. It runs only the auction source and layout checks for the local
write bodies.
