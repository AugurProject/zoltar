# INV-09 committed eligibility and Ready readback

The Lean composition discharges the positive request and Ready backing
implications at the projected execution cuts of baseline `72446ffced`.
The cuts are after any caller checkpoint or cure. Read the Ready preview
before touch and promotion and the final full eligibility after the ledger's
optional replacement and metadata cleanup. Request eligibility is read on
each side of the request, before any subsequent service.

- `Inv09.ReadyRead.History` derives the economic cursor representation
  from an empty frontier. An edit exposes
  children before changing links, preserves intact components, updates a
  detached payload at the same node, or refreshes a branch from the actual
  child keys, checked sums and endpoint prices. Project each rotation in
  the order it refreshes the displaced branch and pivot. Price and weight
  certificates can be absent while an ancestor is open. The
  `insertion_read` theorem joins this history with `PositionOrder.History`
  at a common frontier and identifies the price and public-ID operands of
  the actual right-child comparison, including the equal-price case.
- `Cut.snapshot` builds the Catalogue endpoint representation and live
  inverse position bindings from the two histories at the same store and
  restored roots. `query_read` derives the exact full or mixed-mode
  eligible sum from a checked cursor execution. `request_committed` uses
  PositionStorage's ordered writes through insertion to identify the
  checked subtraction at the sync call. Sync uses the public position ID
  and updates the point slot before any Fenwick bucket updates. The proof
  derives the final reservation and the same-price admission delta, with
  a decrement only when that leaf is healthy.
- `preview_selected` uses queued removal membership to identify the
  account operands at the preview cut. The checked reduction is the
  selected leaf's commitment less its retained amount. Healthy capacity
  is the selected leaf's full eligible weight plus the other leaves'
  full eligibility. Ready entails that demand plus the prefix reservation
  read plus the selected reduction (when healthy at the accepted price)
  fits this capacity. The same charge fits the preview's clamped spare.
- `ready_full_committed` and `ready_partial_committed` derive the cleared
  reservation and backing of the captured demand in a fresh final
  full-mode query. Both clear the same position-keyed slot after detach
  and before the branch-specific writes. The proof carries the clear
  through the full branch's final writes and through the partial branch's
  payload and reinsert, ledger replacement, and final writes. The
  partial case uses the actual interim account operands from PositionStorage to construct the checked repricing
  suffix. Catalogue derives the final leaf multiset and identifies the
  returned boundary as the served position. The surviving leaf has the
  selected retained amount as full commitment and zero retained weight.

## Remaining premises

- The projection is for one index and its ledger. Concrete execution must
  supply address separation, packed field decoding, real root selectors,
  the binding and nonzero/live account arm, the import and batch values,
  fresh allocations and unique live node bindings. `Cut` requires
  price ordering and matching economic and ID histories on the restored
  root frontier. The histories must be extracted from the same
  successful execution, including the frames of untouched subtrees and
  the absence of stale-cache reads. For reprice, the leaf's maximum is
  reset at insertion before the leaf is used by a refresh or queried.
- The concrete trace must supply the actual detach, promotion, splice,
  repair and insertion effects, ordered side writes and checked cursor,
  arithmetic and prefix-loop executions. This includes the post-promotion
  selected binding and cohort, an empty promoted successor, and the same
  accepted price and demand at the preview and proof cuts. The projection
  uses the actual Ready branch and the checked interim pricing call in a
  partial service. It derives their correspondence with the selected
  leaf, and derives the endpoint representations from local writes.
- Concrete execution must decode the disjoint reservation, order and
  bucket mappings into the symbolic addresses shared by all cuts. It
  supplies successful bucket updates in source order and the actual
  later side writes, which must leave the selected point slot alone.
  In partial service the two active reinserts call sync with zero, so
  they take its unchanged arm once the preceding clear is established.
  The ahead word is the checked sum along the observed Fenwick read path.
  A global Fenwick invariant equating bucket sums to each earlier request
  is separate from the backing implication, which holds for the observed
  ahead word.
- Catalogue's committed writer book must agree with the incoming live
  economic words at the ledger multiplier, including any proportional
  lots. The proof uses the existing writer history to obtain the price
  certificate. Concrete public authorization, transaction rollback,
  token accounting and extraction of all of these projections from
  arbitrary EVM runs remain outside the proof.

## Focused replay

Run from the checkout root.

```sh
python3 -IB formal/solidcore/inv09/ReadyRead/check.py \
  --solc /tmp/zoltar-solc-0.8.35 \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean
```

The checker pins the Solidity input closure and published catalogue at the
baseline, checks typed bodies, layouts and writer paths, and builds the
existing Lean imports and this extension in scratch. The catalogue pin
accepts LF and CRLF and rejects wording changes. Solidity pins compare
bytes, including line endings. Replay exercises all three cases. The projection
does not import SolidCore modules or use objects in the shared SolidCore
checkout. The examples exercise a detached payload write and a repaired
branch, both eligibility modes at an exact price threshold, a
right-child cursor read above the threshold, the sparse prefix path,
exact-spare Ready and a one-unit shortfall, the unhealthy selected leaf
case, and reservation installation and clearing through both ordered
completion projections, with wrong-key and later-overwrite controls. The
transitive axiom
audit rejects all axioms outside `propext`, `Quot.sound` and
`Classical.choice`.
