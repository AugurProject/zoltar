# INV-09 reservation history

The proof follows one commitment index from zeroed reservation, retirement-order
and Fenwick bucket mappings. A successful changed sync overwrites the point at
the position's current order. An unchanged sync has no effect, a clear sets the
point to zero, and a later sync can reinstall it. A position can move to a new
order after a clear. Positive orders are unique and unowned orders carry zero.

`Loop.lookup` identifies the keys visited by the pinned update loop. For a
bucket at `k`, a point at `p` contributes exactly when
`k & (k - 1) < p ≤ k`. The proof derives the upward step from the checked
uint256 complement, mask and addition. Each upward step increases the cursor
and introduces at least one more factor of two. There are at most 65 writes,
including the root bucket at `2^64`. A read removes one set bit per iteration,
so the earlier-request prefix uses at most 64 bucket reads. The proof derives
each bucket's interval sum by induction over the committed writes.

`ahead_read` identifies the actual `_queuedAhead` word with the sum through
the queried order minus one. The queried position's own point is excluded,
and order zero returns zero. `read_range` and `read_point` interpret a
checked difference of two executions of the same prefix loop. They recover
the interval sum and the amount at an assigned order, respectively.
With the decoded root bucket in uint256 range, `ahead_executes` and
`range_executes` also derive successful checked reads for uint64 keys.

`request_readback` joins the executed sync and a diagnostic Fenwick point calculation to ReadyRead's
request theorem. The result identifies the requested reduction and the
same-price change in admission eligibility. `ready_full_readback` and
`ready_partial_readback` identify the observed preview word with the global
earlier-request sum, recover the cleared point at the final cut, and retain
ReadyRead's backing and spare-capacity conclusions. The partial result also
retains ReadyRead's final-tree and served-position conclusions.

## Remaining premises

- The projection needs zeroed mappings for one index and a chronological
  extraction of its successful storage effects. Mapping address separation
  and uint decoding must hold across cuts, including the uint256 root bucket
  for read executability. Each non-reservation transition supplies a frame
  over all three mappings. Successful syncs supply the observed checked
  bucket operands and results in source order. The proof derives the visit
  keys, bounds, frames within the sync, and resulting sums.
- Order assignment supplies a cleared point and an unused positive uint64
  order. Sequential assignment derives unusedness from the decoded
  `lastRetirementOrder` dominating all stored orders and the source exhaustion
  guard. Imported orders need an unused-key premise from the migration trace.
- Request composition starts at the actual post-insertion sync entry. Ready
  composition frames all three mappings from preview through pre-clear
  detach, and from the clear through the final full or partial suffix.
  Later reinsert syncs must take the unchanged arm for such a frame.
  Request and Ready retain the corresponding ReadyRead cut, topology,
  writer, query and checked arithmetic premises, including the partial
  repricing operands. The Solidity preview calls `_queuedAhead` for the earlier prefix.
  At the committed cut, `PointRead` independently evaluates both adjacent
  prefixes and subtracts them to check the value at the assigned order. The range executability
  result supplies these arithmetic successes when the decoded root fits.
- Address and event extraction from arbitrary EVM runs, caller authorization,
  rollback, token accounting and the source-wide proof that every successful
  entrypoint yields an admissible history remain external to the projection.

## Focused replay

Run from the checkout root.

```sh
python3 -IB formal/solidcore/inv09/ReservationHistory/check.py \
  --solc /tmp/zoltar-solc-0.8.35 \
  --lean /tmp/zoltar-solidcore-run/lean-4.28.0-linux/bin/lean
```

The replay checks the Solidity input closure and published invariant at
`4480a61e22`, checks the compiler AST bodies and layout, builds the needed
Lean imports in scratch, and audits the extension's transitive axioms.
The examples allocate orders 1, 2 and 3, install reservations at distinct
keys, clear and reinstall at the first key, and exercise queue prefixes and
the second position's range-derived point readback on the uint64 tree.
