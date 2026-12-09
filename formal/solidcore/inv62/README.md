# INV-62 · Retirement request across an auction merge

Baseline `3cb143ecc5d02b4683f8d2639c0fa1993a699673`.

`Inv62.claim_preserves_request` covers a successful first claim of a positive fill into the bidder's existing live pending position. If the position starts with commitment `K`, queued remaining commitment `R < K`, and nonzero batch, and the bid adds `D = filledLots × commitmentPerLot`, the receiver keeps its ID and batch and finishes with commitment `K + D` and remaining commitment `R + D`. The amount written or retained by the reservation and returned by `previewRetirement` is exactly `K − R`. This includes a full-exit request (`R = 0`), a partial request, and either retirement cohort. The equality holds independently of readiness and health. An already claimed or zero-fill bid leaves these fields alone. The list theorem composes any number of claims for the same receiver.

## Source correspondence

The replay uses solc's typed AST for the unmodified claim, index, and auction inputs, compares the compiler's input closure with the pinned Git blobs, and generates the Lean branch predicates and checked arithmetic calls in a temporary directory. AST field and call checks bind those operations to the production storage reads and writes. `Inv62Words.lean` checks the arithmetic against the cached SolidCore interpreter on in-range words. Multiplication and additions reject overflow. Subtractions reject underflow. Success rules out a zero or oversized split and arithmetic overflow; strictness before the merge implies target addition fits whenever the total fits. The same strictness rules out the target-clearing branch in `_reinsert`, so the pending batch survives. The reservation equality check and the retirement preview both read the preserved difference.

The projection follows one slot of `materializeRepairAuctionBids` through the private delegatecall, `materializeBid`, and `moveRepairAuctionShare`. The takeover entry calls the same claim helper before starting its separate takeover operation. The proof applies at that helper's return. The relevant frame follows from these production paths:

- The public batch's pre-claim checkpoint distributes fees and may synchronize demand. `checkpointCapitalFees`, `creditDeferredTimedFees`, `synchronizeDemand`, and `creditProportionalFees` leave the position fields in the proof unchanged. A batch slot for another bidder can move the active cohort or that bidder's position. It frames this receiver's pending leaf and reservation.
- `owners[bidder].account` selects the receiver. `_settleOwner → claim → _touch → _push` collects released REP and fees and propagates health and fee tags. For a live pending leaf, `claim` returns the unchanged nonzero commitment, so settlement keeps the slot ID. `bidPosition` is a view. `claimAndRemoveFees → allocateAndRemoveFees` updates fee state in the auction engine.
- A live pending leaf keeps its slot ID nonzero through settlement. The existing-position arm reads that ID and leaves its position owner unchanged. A zero receiver ID instead calls `_create(owner, 0, rep, commitment, from.price, 0, 0)`, which records the bidder as owner with batch zero and retained commitment zero. That arm starts a position with no pending reduction.
- The cohort must be active in batch zero, and the split uses distinct position IDs. The commitment tree assigns distinct leaf nodes to live position IDs. `_detach`, `_insert`, and their repair and rotation helpers change topology and internal aggregates, while `_refresh` writes commitment fields only on internal nodes. The receiver's detached leaf remains the storage location updated by the merge. `_syncReservation` selects that leaf's position ID, and the optional `clearLiquidation` writes only its health mutation epoch.
- `accountOf` reads the receiver's batch and retained commitment, and reads its commitment when `_preview` reports a live leaf. `previewRetirement` subtracts those values before evaluating readiness. Serving a request is a separate state transition.

The frame is a source audit over the pinned production bodies, with the AVL leaf identity and canonical contract wiring as representation assumptions. The kernel checks the projected state transition and arithmetic. Other guards, fee paths, REP arithmetic, and authorization can fail, in which case Solidity rolls the transaction back. The proof does not establish that every projected successful path is executable on-chain.

## Replay

From the repository root, with native solc 0.8.35, Lean 4.36.0, and a previously built DarkFlorist/solidity-lean checkout at `e35dfa436c3855f16a9ed15d251ec5c640dd4399`:

```sh
python3 -IB formal/solidcore/inv62/replay.py \
  --solc /path/to/solc-0.8.35 \
  --toolchain /path/to/lean-4.36.0 \
  --solidcore /path/to/solidity-lean
```

Replay imports the existing SolidCore cache and compiles only the INV-62 modules. It checks theorem axioms and leaves generated files outside the repository.
