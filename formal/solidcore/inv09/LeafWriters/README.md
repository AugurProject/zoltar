# INV-09 position words across tree writes

`History.sound` and `edit_read` establish that tree maintenance preserves
the REP, commitment, limit price and retained commitment at every issued
position ID. They derive this from allocation, parent writes and rotation
guards, including both double rotations. They require neither an AVL balance
bound nor a premise separating refresh destinations from position keys.
`History.binding_unique` proves that distinct issued public IDs select
distinct physical nodes.

At a healthy part-retirement request, `request_read` executes the existing
checked eligibility cursor starting at the owner's physical node. It returns
the requested target, and the subtraction at reservation sync uses the
original commitment. It accepts arbitrary values for unrelated node words.
`partial_read` derives the interim account payload after Ready partial
retirement and reinsertion. Its commitment is the old target, its retained
word is zero, and its REP and price are preserved up to the ledger rekey.

## Source correspondence of the checked induction

- The fresh clone has empty node and position mappings. Only `_create`
  allocates a public ID. Leaf and internal allocations share the incrementing
  node counter. A fresh leaf initializes its parent and height to zero. A
  fresh internal key exceeds the keys of every issued position. The ghost
  book adds a row only at leaf creation. For unrelated economic writes its
  update uses the explicit assignment to the actual node. It makes no claim
  about the policy deciding those unrelated new amounts.
- A parent word always names zero or an allocated internal key. `_branch`
  installs the fresh internal key as both parents. Empty insertion and
  detach clear a parent. `_attach` uses the caller's saved parent or
  grandparent. In both rotations the replacement inherits a stored parent,
  the middle child gets the displaced internal node, and the displaced node
  gets the replacement. These are all the parent writers.
- Every positive height belongs to an allocated internal node. `_repair`
  starts with a saved parent or grandparent. Its next cursor is the parent
  read before the refresh, balance and attachment. The larger-child guard
  implies positive height of the child. In a double rotation the
  larger-grandchild guard separately implies positive height of the inner
  pivot. The pivot returned by the inner rotation is assigned to the child
  link used by the outer rotation. Both refresh destinations are therefore
  internal. A refresh models the exact full and retained sums and uint16
  height narrowing. Tags, fees, child links and maximum price use other
  fields. Across these cases, existing leaf heights stay zero and the
  invariants justify the next iteration.
- The projection deliberately quantifies over all child keys read during
  descent, splicing, detachment and rotation. Substituting the actual keys
  and finite iteration list covers successful executions. Post-rotation
  refreshes use their respective child reads. Either comparison outcome
  during insertion orders the two splice operands. Source checks pin the
  whole bodies, inventory assignments and calls by solc declaration ID, and
  check height guards, check the saved repair cursor, and generate the
  existing cursor and request bindings afresh.
- A reverting outer call restores its entry store. The argument applies to
  the committed source prefix of each successful call, with Solidity
  mapping entries and struct fields interpreted by their ordinary language
  semantics.

## From the position read to the cohort getter

The following source induction explains the additional structural argument
needed for a root getter. Its steps are checked by reading the writer bodies.
The kernel checks the per-position result above and the existing [mutation
lemmas](../Mutation/README.md) for abstract tree edits.

1. At stable boundaries, take each nonzero batch root with its reachable
   child links. Maintain pairwise disjoint full binary trees, reciprocal
   parent links with zero at the roots, and one live leaf at its allocated
   key in its recorded batch. Within a tree the order is `(price, positionId)`.
   A leaf has equal minimum and maximum price. At each internal node the
   minimum and associated ID come from the left child, maximum from the
   right, and both weight words are child sums. The empty clone satisfies
   these statements. Stale unreachable internal rows after a detach are
   outside the forest.
2. Insertion starts with a detached leaf and sets its maximum to its price.
   On an empty root it installs that leaf. Otherwise comparison against the
   minimum of the right child preserves the search interval down to a
   terminal leaf, including a tie on price. Both compared IDs are the
   corresponding public leaf IDs. The saved parent is read before
   `_branch` changes the terminal leaf's parent. The counter successor
   names a new internal node. Its children are the new and terminal leaves
   in key order. `_attach` replaces precisely the old parent edge, or the
   batch root, and restores the reciprocal link. The other batch roots and
   the other descendants are disjoint from these writes.
3. For detachment the leaf's parent is zero exactly in the singleton case
   at this live cut. Otherwise the child comparison selects the other
   child of that parent. Attachment at the saved grandparent replaces the
   parent with that sibling, then the removed leaf's parent is cleared.
   This removes one leaf and one internal node from the reachable forest.
   The surviving subtrees retain their leaf order. Ancestors above the
   replaced edge can temporarily have stale summaries.
4. Repair processes exactly those ancestors bottom-up by the saved parent.
   Its first refresh uses the current children's summaries. A left
   rotation changes `(A,(B,C))` to `((A,B),C)` and the right rotation
   performs the inverse. The pointer assignments move the middle subtree,
   preserve the three disjoint subtrees and repair their parent edges.
   The old root is refreshed before the pivot, so each uses its
   already-restored children. In the double case the first rotation's
   pivot inherits the original child's parent and the returned key
   replaces that child link before the second rotation. The outer
   rotation refreshes the displaced outer node before reading its summary
   at the pivot. Final attachment makes the new root's parent reciprocal.
   The saved ancestor above this replacement is still the next open node.
   This argument uses neither the numerical tree height nor a time bound.
5. The public writers supply the live/detached preconditions. Creation and
   import insert fresh leaves. Replacement detaches a live position,
   rewrites its fields and reinserts only positive commitment. Split and
   repair-share movement detach the positive source before changing its
   amounts and create or update the receiver. An existing receiver is
   detached before its own mutation. Ordinary two-position transfer
   detaches both distinct live keys before mutating them. Reinsertion may
   clear a fulfilled target and select active before inserting. A request
   moves the live active leaf to next, after setting its target. A Ready
   full retirement detaches and marks the position retired. A Ready
   partial retirement detaches, reduces and reinserts the same leaf.
   The ledger's rekey performs another detach and insert after the
   interim account read. Zero-commitment and retired rows cannot pass the
   applicable live checks; a full retiree retains its nonzero batch, and
   its account reports zero live commitment. Fee, health and reservation
   paths preserve the links and weights. Promotion changes selectors,
   preserving the forest and both queued-mode weights. The [cohort selector
   induction](../RequestOwner/README.md) supplies the empty successor.
6. In this forest the eligibility cursor returns the eligible leaf sum.
   The minimum and maximum tests settle all or none of the subtree. At
   an interior threshold, a right minimum below threshold excludes the
   entire left subtree; otherwise the whole right subtree qualifies.
   A zero retained sum prunes only zero contributions. Applying the
   full/retained/retained getter to a request replaces the active weight
   of this one leaf by its queued target at the same price. For a healthy
   leaf the decrease is exactly old commitment minus target. A leaf
   already below threshold contributes zero on both sides of the index
   request.

## Completion at the ledger boundary

For a successful Ready service, use the actual demand and conservative
price passed after checkpoint. Let the full healthy sum at preview be
`H`, demand `D`, the selected reduction `q`, and the nonnegative ahead
word `a`. Ready gives `H ≥ D`, `H − D ≥ a`, and, for a healthy selected
leaf, `H − D − a ≥ q`. Removing a full-exit leaf costs at most this
charge in eligible commitment. The recovered REP is recorded in retirement
cash. For a partial exit the index keeps the REP, and the ledger reads the
same ID and recomputes the healthy price on the reduced positive
commitment. With fixed REP and multiplier the price numerator is unchanged,
so reducing the denominator preserves previous health. An unhealthy leaf
costs zero from the old full healthy sum even if repricing makes its
remaining commitment healthy. Thus the ending full healthy sum covers
`D`. The bound uses the observed nonnegative queue word; FIFO accuracy
is a separate result.

This last price argument uses the canonical ledger writer cases in
[WriterHistory](../WriterHistory/README.md). Direct creates, imports and
replacements price the REP and commitment with the host's immutable
multiplier. The takeover receiver's completed replacement uses its final
balances. Auction shares with a copied per-lot price use the installation
divisibility guard and proportional lot subtraction. The checked leaf
frame supplies the persistent words across the intervening tree edits.
For a healthy request, the liquidation price used by a fresh cure is no
greater than the conservative price, so the healthy branch preserves the
position's economic words. A stale call skips cure and immediate service.
Blocked service can promote without changing the cohort's retained weight.
Immediate Ready service converts the same positive target back to full
active weight at a price that remains healthy. These are the cases used
by the [request-return proof](../RequestOwner/README.md).

The resulting ordinary-source argument concerns the eligibility change
caused by requesting retirement and the backing of demand captured by a
successful completion. The healthy-request comparison uses the same accepted
price at both cuts. The checked per-position result applies without an
incoming ordered-tree certificate. The root reachability, aliasing of
actual child links with the symbolic tree, and full canonical caller and
price-history composition above are hand-checked. A single kernel theorem
from all ordinary public source executions, or from deployed bytecode, to
both catalogue clauses remains open.

## Replay

From the repository root with native solc 0.8.39 and Lean 4.36.0:

```sh
python3 -IB formal/solidcore/inv09/LeafWriters/replay.py \
  --solc /path/to/solc-0.8.39 --lean /path/to/lean-4.36.0/bin/lean
```

Replay compares the compiler inputs and catalogue with commit
`c232d3757ff2e4e48e91f643b1aec2c512027e9c`, checks the writer inventory,
rebuilds the existing cursor from source in a temporary directory, and
compares nine transitive axiom reports.
