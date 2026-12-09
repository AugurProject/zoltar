# INV-09 retirement orders across canonical migration

[OpenHistory.import_assignment](OrderHistory.lean) supplies the imported-order
assignment for a positive queued choice into a canonical child. The key is
the order read from the exporting owner's settled source position. The
positive difference between exported commitment and retained target is the
source reservation. ReservationHistory's point invariant forces a positive
order, and its range invariant gives the uint64 bound. A new child ID's zero
order and the child point invariant give a zero initial reservation.

Every positive child order during import comes from an earlier committed
queued choice into that child. A matching source key identifies the same
source position by positive-order uniqueness and then the same owner by the
source binding. The committed choice guard excludes that owner. This proof
also accepts fresh source orders below the child watermark. The child writes
the supplied order and raises the watermark to the maximum of its previous
value and the supplied order.

| Source | Projected effect |
| --- | --- |
| [Child preparation](../../../../solidity/contracts/statoblast/SecurityPool.sol#L229), [fresh index clone](../../../../solidity/contracts/statoblast/SecurityPool.sol#L316) | The canonical child opens cohorts 1 and 2. Initial order, reservation and Fenwick mappings and the watermark are zero. |
| [Settled export](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L219), [settlement](../../../../solidity/contracts/statoblast/SecurityPoolCapitalState.sol#L169) | The export reads the settled position ID and its stored order. Queued batches become 1 or 2. Positive queued reductions are linked to the represented source point. |
| [Coordinator choice](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L216), [ledger forwarding](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L422), [delegate import](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L240) | The coordinator checks the source/owner choice flag, adds backing and commitment, records the choice, and forwards the same payload to the selected child in the same transaction. The trace counts committed calls. |
| [Import gate](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L108), [new ID, order and sync](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L644) | Queued imports copy the positive order, raise the watermark if needed, and sync the reduction. Batch-zero choices frame the order accounting. All other entrypoints reaching these writers require the operational modifier. The two production import callers are the lifecycle choice and the [repair cohort install](../../../../solidity/contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol#L30), whose batch is zero. |
| [Finalization](../../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L335), [seal](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLifecycleDelegate.sol#L250) | Install any positive auction cohort before sealing. Seal before activation and frame the order accounting. |
| [Sequential allocation](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L591), [receiver reset](../../../../solidity/contracts/statoblast/SecurityPoolCommitmentIndex.sol#L238) | The operational history preserves watermark dominance. ReservationHistory supplies freshness on a successful increment after the reservation is zero, including clear-before-reassignment. |

Both projections yield the existing ReservationHistory history.
`imported_accounting` reads back the copied key and exact reduction.
`SealedHistory.ahead` applies the earlier-request prefix interpretation to
post-seal reads, including after later allocations or syncs.

## Execution premises and limits

The fixed source cut is a common reference for the positive queued exports.
The execution projection must establish that their settled owner-to-position
bindings agree with that reference, that nonzero bindings are injective, and
that exported orders and positive reductions match its represented words.
Source order uniqueness at independent cuts alone would allow an order to
be associated with different owners in the abstraction.
[Bid materialization](../../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L124)
has its own entrypoint even after a source fork, so the common reference
requires a projection of the relevant words rather than a blanket storage
freeze.

The source audit checks the pinned call path and index writer inventory.
The interpreter still supplies chronological committed calls for those same
source and child addresses, clean clone storage, the post-insertion zero
order at the new ID, frames for unmapped writes, the decoded watermark update
and successful checked sync operands. These premises isolate state extraction,
ABI/caller identity and rollback. Import success, token and cash conservation
and freshness for arbitrary supplied orders are outside this result. The
zero-order queued fallback would require a separate origin analysis. Here a
positive represented source reduction rules it out.

## Focused replay

Run from the checkout root.

```sh
python3 -IB formal/solidcore/inv09/OrderHistory/check.py \
  --solc /path/to/solc-0.8.39 \
  --lean /tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean
```

The checker pins the production compiler closure to main `4e35331bcc`, audits
typed call sites, the writer inventory and the relevant storage layout,
then rebuilds the current Lean dependencies in scratch. For the AST/layout
pass it changes the fixed 0.8.28 pragmas in three pinned compatibility inputs
to 0.8.39 in memory only. On main the ledger forwards to its delegates through
`DelegateCall.invoke(address(lifecycleDelegate()), …)`, the coordinator reads
`securityPool()` and `zoltar()` getters, child readiness is `clocks[child].ready`,
and `_createCapital` clones the ledger and index with `SecurityPoolBoundClones`;
the fragment audit follows these forms. [Examples](OrderExamples.lean) import the higher key first,
check freshness for the lower key, verify the retained accounting words,
and derive an executable earlier-request read at the first new order after sealing.
[Audit](Audit.lean) checks the transitive axioms of the package.
