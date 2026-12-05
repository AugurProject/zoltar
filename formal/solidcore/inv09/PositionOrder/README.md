# INV-09 branch position IDs

This extension discharges the position-ID read obligation in the published
[Catalogue's insertion row](../Catalogue/README.md#physical-observations)
for represented trees with a projected writer history. It targets
`7afede4e2099acd91ed1036bf369a5fd68e8fac3`.

`History.first_public_id` derives the cached ID from an empty frontier and
the local writes. The result identifies the first leaf by following left
children. Its nonzero public ID maps back through `positions[id].node` to
the leaf's mapping key. `insertion_right_read` combines this fact with the
published `Represents` price read at the same cursor. When prices are equal,
the Solidity comparison is between the incoming leaf's public ID and the
first leaf's public ID in the right subtree. `insert_branch` identifies this
comparison with the decision in the published `Mutation.insert`.

## Writer projection

| Source | Projected rule |
| --- | --- |
| Fresh clone and `initialize` | Start with no roots. The initializer sets the next batch; the clone supplies zeroed storage. |
| `_create` | Check the two counter increments, whole-node initialization including the ID and zero children, and the forward position binding before insertion. |
| `_branch`, `_repair`, `_refresh` | After the child links are set, copy the current left child's packed ID into the branch. Child certificates yield the branch certificate. |
| `_detach`, `_insert`, `_attach` | Expose the children of ancestors that can become stale. Remove the detached component from its live root and keep its certificate on the frontier when it will be reinserted. Attach writes the replacement's parent and selects the batch root or the parent's child slot. It preserves the replacement certificate. The open parent gets its certificate back through refresh, bottom-up. A singleton root clear or installation changes root membership while retaining the leaf certificate for reinsertion. |
| `requestRetirement` payload write | `Edit.updateDetachedLeaf` carries the existing certificate across a decoded payload change at the same node address. The leaf has no parent at either cut, and `Keeps` frames its child links, packed public ID and forward position binding. |
| `_rotateLeft`, `_rotateRight`, `_balance` | Frame the three intact subtrees, check the exact new links, and use the displaced node's refresh before the pivot's. For a double rotation, keep the outer node open, rotate its child, and splice in the pivot. The outer rotation uses the new child link and the three certified subtrees. It reads no cache certificate for the stale outer node. |
| `_push`, metadata, promotion | Frame position IDs, child links and leaf bindings on retained components. Promotion changes which cohort root is selected. |

`nodes` is mapping slot 1. Its value has parent, left, right and price in
words 0, 1, 2 and 6. The proof extracts the low 96 bits of node word 8 for
`positionId`; that word also holds other packed fields. The forward binding
reads word 1 of the `positions` value (mapping slot 2), and the root slot
selection uses mapping slot 3. The checker verifies these against solc's
storage layout, binds the typed mutation bodies to the published body
hashes, checks the creation assignments and comparator, and audits the
identity and topology writers in the compiler input closure.

The checked `detach_update_reinsert` history starts with zeroed storage.
The first allocation binds public ID 1 to node 1. Retirement clears the
singleton active root, changes the leaf's `retainedCommitment` from 0 to 4
while both batch roots are empty, and reinstalls it in the next batch
with the same public ID and node binding.

## Interpreter simulation still required

The input history is a projection of successful executions. The interpreter
must derive its creation, local links, ordered refresh copy equations and
frames from concrete reads and writes, including the actual root selectors,
saved parent and old child, correct active cohort, node and public-ID
freshness, and disjointness of touched nodes and untouched subtrees. It must
track open ancestors through attach and repair, establish detached leaf
membership separately from the zero parent read, and link the restored
roots to Catalogue's snapshots. In particular it must establish that each refresh
copy remains valid through the next observed cut. The proof takes local
write effects and the frame of unchanged components as premises and derives
the cached first ID from them. The interpreter also supplies the existing
`Represents` relation and equates Catalogue's identity accessors with these
storage reads. Price ordering, balance and height tests, checked arithmetic,
parent reciprocity, packed-field write semantics and rollback remain in that
simulation boundary.

## Focused replay

Run from the checkout root with native solc 0.8.35 and Lean 4.28.0:

```sh
python3 -IB formal/solidcore/inv09/PositionOrder/check.py \
  --solc /tmp/zoltar-solc-0.8.35 \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean
```

The checker generates `CurrentSource.lean` and the other source bindings
from the current Solidity projection, compiles all repository Lean imports
and this proof in a fresh temporary directory, and audits the transitive
Lean axioms.
