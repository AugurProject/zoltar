# INV-18 public history correspondence

[PublicHistory.lean](PublicHistory.lean) connects a sequence of completed
canonical submissions and early refunds on one opened auction to
`Eligible.OpenHistory`. `Trace.preview_floor_order` applies the existing
public theorem to that trace. Both fresh previews return a greatest
feasible prefix in the book filtered by paid refund IDs, and raising
the floor cannot increase its filled lots.

- `AuctionBinding` fixes the canonical controller, its engine, its
  Zoltar instance, its universe ID and the
  `minimumCollateralAttoRepPerLot` stored at opening. Each submission
  requires a zero `getForkTime(universeId)` observation from that Zoltar
  instance at the submission occurrence and a bid minimum at least as
  high as that stored floor. Both checks precede the collateral pull.
- Submission runs the packed `_pricePrefix` loop with checked sums.
  The loop counts earlier equal-price lots. The guard requires the
  prefix to be strictly below `min(targetLots, inventoryAttoRep / minimum)`.
  `Submission.admitted` obtains the new ID from the incremented
  counter and the price and lots from the written bid row. The step
  preserves other bid owners and settled bytes and the withdrawal counter.
- Early refund reads the owner, settled flag, lots and minimum at the
  requested ID. A successful `_bidPrefix` identifies that row in the
  represented tree. The step requires the settled and withdrawal
  writes while preserving every owner, the other settled bytes and the
  deposit counter. The public controller forwards the ID, caller and
  recipient to the same engine.
- Each refund step requires a committed `Collateral.send` observation
  for that auction and refund operation, keyed by operation occurrence,
  full bid ID, requested recipient and computed amount. Occurrences
  advance for submissions as well as refunds. `Trace.refund_log_complete`
  constructs a newest-first record for each logged ID, proves each was
  witnessed at its own occurrence and proves strict occurrence ordering.
  The proof of `Trace.history` carries forward the settled flags of logged
  IDs and rules out a second refund of an already logged ID.

The trace begins with the empty bid book of one started engine and
threads successive snapshots with the same auction binding, mapping
and opening terms. Each boundary assumes the packed tree, bid counter
and scalars match their projections. Submission supplies the projection
of the completed `_insert` writes to `Stored.insert`, the bounded cache
and the counter, deposit and initialized-row readbacks. Refund supplies
the unchanged tree projection and zero cursor links. Zero has no bid
owner. Successful refund IDs lie in the uint96 domain assigned by the
engine counter.

These are source-level transaction projections. The execution-to-model
correspondence remains a premise, including the opening and immutable
controller links, fork-time observations, nonreentrancy, successful
collateral pull and registration, correct padded mapping addresses
without relevant collisions, engine write frames and committed token
payout evidence. The submission balance is observed after the pull.
Payout evidence concerns a completed send and committed operation at
the projected boundary. The log accounts for the successful early refunds
in the modeled trace, including refunds after the bidding deadline
and before finalization.

[Examples.lean](Examples.lean) checks equal-price admission, two refund
steps with equal transfer arguments and distinct records, and two
previews after a tree rotation. It also checks rejection of changed
owners and unrelated counters, fork and floor mismatches, and reused
payout evidence with a mismatched occurrence or ID.

## Focused replay

Use Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 -B formal/solidcore/inv18/PublicHistory/check.py
```

The checker verifies the pinned engine closure and canonical controller
source, the controller links and gates, and the engine layout and
effect order. It rebuilds the INV-18 proof dependency closure and both
PublicHistory modules in a temporary directory. Lean warnings fail the
replay, and the declared proof roots are audited for standard axioms.
