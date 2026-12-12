# INV-61 · Order of bid claims

> **Historical only.** This proof covers the fee mechanism that main removed in #1923, so
> it does not describe main `4e35331bccf864d51559617cd82986ab517b20bc`. The current proof
> on main's per-lot fee accumulator is in [Current/README.md](Current/README.md).


At `45888efcf74ef4480575b462fec18680d2995248`, every still-unclaimed winning bid receives its initial previewed fee credit in every successful claim order for one fixed aggregate award. Its preview immediately before materialization has the same value. Losing bids, refunds, and repeated claims leave the fee allocation unchanged. No clause of INV-61 was disproved.

The comparison starts after the award is credited to the aggregate commitment position, with the same auction state in each order. Any checkpoint during the compared executions must leave that aggregate award fixed. Credit means the per-bid increment booked to the recorded bidder's fee account by materialization. A preview of an already claimed bid reports no remaining bid fees.

## Replay

From the checkout, with Git, Python 3 and Lean 4.36.0 available:

```sh
LEAN=/path/to/lean bash formal/solidcore/inv61/replay.sh
```

The driver compares the audited Solidity files and invariant page byte for byte with the pinned Git tree. It checks the four statements of `_partition` and emits their Lean model. Lean checks the arbitrary-tree and arbitrary-order proof and audits six results for axioms, including `detach_balances` and `final_removal_drains_fees`. The driver writes only to temporary storage and uses no other invariant packages.

The source-to-model correspondence below is audited against the pinned source. Lean checks the projected fee transitions, including division and subtraction. The driver does not translate or execute the full contracts. The projection covers successful first materializations of positive fills within the contracts' amount bounds. A reverted transaction rolls back its claim and fee writes.

## Canonical claim and preview

1. **Identify the cohort and bid.** The fork coordinator finalizes the canonical adapter, and for a positive fill installs the aggregate position from the clearing's filled lots and per-lot amounts. The adapter deploys its own controller-bound engine. At clearing, each bid's accepted lots are its interval's intersection with the winning prefix. For a subtree, the intersection minus recorded removed lots gives its live weight. These weights are additive over the left subtree, own bid, and right subtree, including a partial fill at the clearing boundary. The bid tree and price-time routing stay fixed after closing.
2. **Read the index award.** The ledger's `repairAuctionPositions` calls the preview delegate. For the unclaimed winner it reads `commitmentIndex.accountOf(cohortId).ethFees`, then calls the adapter's `previewBidFees`. In the index, `_preview` walks the cohort leaf's ancestors root-first, adding stored balances at each level, passing the floor of the left commitment share left and the exact complement right. In `claim`, `_touch` calls `_push` along the same path in the same order, adding exactly those amounts to the same child balances. Thus the cohort leaf hands back the previewed balance and `claim` clears it. Any earlier pushes with unchanged weights give the same result because they store the very amounts that the view would carry.
3. **Remit it once.** The public batch claim and bid takeover checkpoint before entering the same materialization delegate. The delegate guards by the bid's claim bit, skips zero fills and settles the bidder's distinct owner position. It calls `commitmentIndex.claim` for the cohort and passes the cleared amount to the capital-only adapter's `claimAndRemoveFees`, which calls the controller-only engine. The first winner transfers the index award into the engine's root pending balance. Subsequent winners pass zero from the index if no new fees go to the cohort. The cohort's old path was pushed before removal. Insertion pushes along the new path before changing its membership, and rotations push before reshaping, so old index fees on other accounts do not gain the reinserted cohort as an owner. Their entitlements are already represented by the engine's pending and owned balances. The delegate moves the winning lots and adds precisely the engine's return value to the bidder's `feesAttoEth`. A successful takeover suffix acts on the materialized position. Repeated claims return before fee handling, and refunds update the separate settlement flag.
4. **Remove the last share.** The index move touches and detaches the cohort leaf before subtracting principal and commitment. The final fill takes both to zero and `_reinsert` omits the zero-commitment leaf. The index award has already been cleared and the engine has already returned the last bid's exact fee credit. No sweep or extra last-claim rule is required.

## Integer allocation and order proof

With pending budget `B` and remaining weights `L`, `O`, `R`, let `T = L + O + R`. The engine computes `x = floor(B·L/T)` and `y = floor(B·(L+O)/T)`. It sends `x` left, adds `y−x` to the node's owned balance, and sends `B−y` right. For positive `T`, `0 ≤ x ≤ y ≤ B`. The parts sum to `B` and every zero-weight part receives zero, even when the divisions leave remainders. For example, three unit-weight bids at one node and its two children split five attoETH as one left, two own, and two right.

The engine preview carries these same portions down the target's path without writing. Execution credits the root and pushes on that path **before** changing the weights. At each visited ancestor it clears pending, adds to owned and forwards exactly the preview's two child amounts. It then removes the target's owned balance and records the filled lots removed in every containing subtree. The frozen shape lets the model encode these counters and flags by setting just the target's live weight to zero. A zero-budget push is a no-op, including the Solidity fast path.

For two distinct bids, follow their common path. Both see identical splits on that path before removal. At their divergence, the other bid's branch receives the exact portion it saw in the preview, or the other bid is the ancestor and keeps the own portion in storage. If the removed bid is itself the ancestor, the surviving descendant still inherits the portion forwarded to its child. Future previews at changed weights therefore encounter zero pending at those changed nodes. Lean proves this for all pairs of distinct paths, then inducts over any prefix of earlier claims. `fixed_award` equates the target's returned credit after that prefix with its initial preview, and `detach_pays_preview` equates it with the immediate preview too.

`totalFees` sums pending and owned fees at every node. The fee invariant requires zero pending at the root of each zero-weight subtree and zero owned at each node whose own live lots are zero. Zero starting balances satisfy the invariant. A credit to a positive-weight root preserves it and increases the total by exactly the credited amount. Each push preserves the total and sends zero to each zero-weight part. Given the invariant and a target with positive live lots, `detach_balances` proves that removal preserves the invariant, decreases the total by exactly the returned credit, and decreases the tree's weight by the target's live lots.

For the sole remaining winner, `final_winner` identifies the award as the additional root credit plus all pending balances along the winner's path and its own stored fees. From an invariant-satisfying tree, `final_removal_drains_fees` proves that the last removal returns the full pre-credit total plus the additional credit and leaves both pending and owned fees at zero at every node. With zero starting balances and one award of `B`, the total of all winning credits is exactly `B` by iterating the per-removal accounting.

If there are already outstanding bids' fees, the theorem compares total per-bid previews from the same starting state and the same additional award. Integer division does not require the combined preview to equal the sum of separate previews for each budget. A later credit can be combined with pending balances and sees the eligibility weights at its own checkpoint. INV-61 starts a new comparison there.
