# INV-21 Winner cursor

`public_history` proves the pinned engine’s cursor behavior for one frozen auction. Start
with public cursor zero, pass each nonzero result back as the next cursor,
and stop on zero. Every returned bid was a winner with attached fee
ownership at its call. The results are in increasing minimum REP per lot,
then increasing submission ID among equal prices, with no repeated ID.
Every winner still attached at the terminal call appears in the results.
The sweep takes at most the initial attached winner count plus one call,
including the terminal zero. A winning claim between reads can suppress
a future result. The revised catalogue at #1883 distinguishes detachment from settlement.
`catalogue_updates` proves that every later cursor cutoff excludes the detached bid,
and settlement alone preserves the cursor read at every cutoff. The former
settlement-removal wording and issue #1875 describe the historical clause.
A refund sets `settled` and leaves cursor eligibility unchanged, including
for a partially filled winner. A winning claim detaches fee ownership. The caller
can still advance using a cursor whose bid has since been claimed.

The proof connects the operations and reads through one history. At
finalization the removal log is empty. A successful fee detachment uses
the registered slot of the claimed ID, adds its clipped fill at each node
on the recursive path exactly once, sets its removal marker, and records
the ID. A refund changes the separate settlement flag. Ordered batches
of these operations lead to the snapshots read by the public cursor.
`removal_path_nodup` and `path_writes` establish the path updates and
the identity frame on all other tree nodes. `updates_preserve` reuses
`writes_preserve` to show that each node's cache is the sum of accepted lots
of detached bids in its subtree. The removal marker is true exactly for
IDs in the duplicate-free removal log. `public_iteration` uses that
derived invariant to identify the first attached winner strictly after
the cursor. The fixed tree preserves every registered cursor's raw end
cutoff, including the unfilled lots of a partial winner.

## Replay

Run with Python 3.10+, Lean 4.28.0 and native solc
0.8.35+commit.47b9dedd from a checkout containing baseline `ad13c00207`.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc python3 formal/solidcore/inv21/check.py
```

The checker pins the catalogue, the coordinator used for routing, the
four entry contracts and their Solidity import closure, and the published
INV-51 Lean dependencies to the baseline Git blobs. It compiles the four
entry contracts with their import closure and without a
filesystem import callback, builds the Lean modules in a fresh directory
with warnings treated as errors, and audits the theorems for Lean's
standard logical axioms. The replay uses neither a historical suite nor
a precompiled proof cache.

The interleaved public fixture reads bid 2 first at the lower price. It
then refunds partial winner 3, claims cursor bid 2, takes a cursor-neutral
step, and claims unvisited bid 1. The next read, using detached ID 2,
returns partial winner 3. A claim of bid 3 adds one accepted lot to its
path and the final read returns zero. The fixture checks the removal
logs, the surviving marker after refund, the cache at the root and on
and off the final claim path, and the derived exact cache invariant.
Other fixtures exercise equal-price ordering, empty clearing, and
refund without detachment.

## Execution premises

The source correspondence below is a manual audit of the pinned Solidity.
The Lean theorems concern decoded fields and committed operations. The
solc check verifies the inputs compile, and correspondence with EVM
execution is an execution premise.

| Source | Projection at the observed boundaries |
| --- | --- |
| [Engine registration and close](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L112) and [controller close](../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L144) | Use the engine of the canonical controller after its close commits, including the empty unopened case. The INV-51 reachable root must decode to these same links, IDs, limit prices, raw lots and subtree weights. ID zero is the sentinel; the engine's consecutive registration IDs are positive and bounded by `bidCount`. Successful submission supplies positive lots. The controller starts once before the deadline and submits only within the bidding window, and closing requires the deadline and happens once. The modeled operations thereafter preserve the root, links, weights, registered entries, count, and `clearing.filledLots`. That stored clearing value is the fixed cap. Before engine finalization, `previewBid` rejects fee removal, so flags and caches begin at zero even if earlier losing refunds have set settlement flags. |
| [Public read](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L222), [prefix walk](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L393), and [comparison](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L421) | Observe successful reads of this engine on committed snapshots. The same registered ID decodes to the same entry after a refund or claim. `_bidPrefix` follows the ID and comparator branches of `locate`; the public cutoff is zero at start and otherwise raw prefix plus raw bid lots. `search` follows sentinel, cutoff and remaining-weight checks, then left, own and right checks. `none` decodes to returned zero and `some slot` to its positive registered ID. |
| [Preview and refund](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L193), [refund entry](../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L204), and [fee removal](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L268) | A successful refund meets the bidder, freshness, recipient, positive refund and transfer conditions. Its only projected write is `settled` on that ID. A successful fee detachment must have positive `previewBid.filledLots` and a clear `feesRemoved` marker. The amount is the difference of the two clipped prefixes for the same registered slot. [`_removeFees`](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L352) follows the ID test and the same priority branches as the prefix walk. On return it adds that amount at every visited node. `_pushFees` affects fee balances. The caller sets `feesRemoved` after the recursive return. The proof uses the path and amount to derive exactness instead of supplying an exact cache at each read. |
| [Ledger batch](../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L124), [takeover](../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L387), [delegate](../../../solidity/contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol#L42), [controller adapter](../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L194), and [coordinator](../../../solidity/contracts/statoblast/SecurityPoolForkCoordinator.sol#L95) | The delegate call runs in the selected ledger and resolves the canonical controller through the coordinator’s branch lookup. The controller reads the fill and routes `claimAndRemoveFees` to the same engine for the same bid ID. Already-claimed and zero-filled items return before fee removal. A committed first positive-fill item reaches the engine once, including when materialization precedes a successful takeover. A successful batch contributes its items in calldata order. A reverted outer call contributes no projected writes, including when an earlier batch item or an early part of a takeover reached the engine. |

The selected auction's complete sequence of projected effects must be
represented, including effects from nested calls if present. Reads occur
at transaction boundaries with the appropriate finalization and cursor
guards satisfied and enough gas to succeed. Between reads, ledger and
controller calls use the intended deployed code and routing, standard
Solidity checked arithmetic and EVM rollback. The decoded root's
INV-51 uint128 bound controls raw offsets, and exactness bounds removed
lots by the corresponding accepted weight, so remaining weight does
not underflow. Refund eligibility, fee distribution arithmetic, funding
and the ability to execute an arbitrary claim are separate from the
cursor result. When a finite sequence of external operations stops, its
last snapshot may be repeated for subsequent reads. The existence
statement is for the resulting modeled reads, whose successful public
execution is subject to the premises above.
