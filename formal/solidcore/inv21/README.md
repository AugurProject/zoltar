# INV-21 Winner cursor

For an auction frozen after finalization, a sweep starts with cursor zero,
uses each returned bid ID as the next cursor, and stops on the first zero
result. The proof uses the published INV-51 tree and its strict inorder
comparison by minimum REP per lot, then increasing submission ID at equal
prices. It treats a bid as a remaining winner when its accepted interval
has positive length and its fee ownership is still attached.

- `next_suffix` identifies the next result as the first remaining winner
  strictly after the cursor in that order. The cursor may name a detached
  bid or a loser. Zero starts at the beginning.
- `stable_sweep` constructs the full sweep and its terminal zero. Its
  results equal the entire filtered suffix, including a partial winner.
- `sweep_terminates` constructs a trace for any schedule of exact caches
  and monotone detachment flags. It uses successive snapshots and passes
  each returned entry as the next cursor. Each nonzero result strictly
  shortens the remaining book suffix. The schedule can repeat the last
  snapshot from the terminal call onward.
- `reachable_sweep` starts at zero on a reachable book and reaches the
  terminal zero in at most the initial remaining winner count plus one
  call. It counts every returned winner and the terminal call. Results are
  a sublist of the initial winners in price/time order, with unique bid
  IDs. Every winner still attached at the terminal call appears in the
  results. A previously returned winner can detach and still serve as the
  next cursor.
- `claim_next` shows that detaching one bid deletes exactly that ID from
  every cursor's remaining candidates. `refund_cursor` shows that settling
  the unused collateral is cursor-neutral, including for a partial winner.
  Any settlement workflow that materializes a winning bid removes it
  through fee detachment. The engine's `settled` bit by itself has no such
  effect.

## Replay

Run from a checkout containing Git revision
`7c5ca6df326927b85d51dfdb025da728bef215b7` with Python 3.10+, Lean 4.28.0,
and native solc 0.8.35+commit.47b9dedd.

```sh
LEAN=/path/to/lean SOLC_035=/path/to/solc python3 formal/solidcore/inv21/check.py
```

The checker compares the catalogue, all Solidity inputs in the four
contracts' import closure, and the published INV-51 dependency sources
against pinned Git blobs. It compiles the Solidity inputs without a
filesystem import callback and compiles the Lean dependencies and new
modules in a fresh directory. It treats warnings as errors, rejects proof
holes, and audits the results for Lean's standard logical axioms. The
included fixture checks a lower-priced later bid, equal-priced bids,
partial fill, empty clearing and refund. Its interleaved sweep detaches
both an unvisited winner and the previously returned cursor between the
first and second calls. The exact cache skips the unvisited winner, the
detached cursor advances to the remaining winner, and the third call
returns zero.
The check has no historical replay or precompiled-cache dependency.

## Source correspondence and assumptions

The checked theorem works on decoded storage fields at committed call
boundaries. The following correspondence is a manual audit of the pinned
source; the Solidity compilation checks the inputs but does not establish
a bytecode simulation.

| Source | Correspondence |
| --- | --- |
| [Engine registration and close](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L112) | The INV-51 root decodes to the same stored links, bid ID, price, positive bid lots, and raw subtree weight. In the proof INV-51 supplies the sorted, unique-ID tree, and the engine's positive-lots guard justifies the positive-lots premise. The zero sentinel has no entry and zero weight. Bid IDs are positive, with the public count and valid cursor referring to the same frozen book. The view is used on finalized snapshots; between calls the tree, bid payloads and clearing cap remain fixed. |
| [Cursor and tree traversal](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L222) and [prefix loop](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L393) | A nonzero cursor resolves to its registered entry. `locate` follows the loop's exact ID comparison, price/time comparator and accumulator, returning the slot including the raw end cutoff. `search` models the sentinel, cutoff and zero-weight guards, then the left, own and right checks. The option result represents the positive bid ID or Solidity zero. |
| [Accepted prefix and weight](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L310) | The proof takes the stored `clearing.filledLots` as given. Clipped raw intervals telescope to the accepted weight, including when a subtree crosses the marginal bid. An exact cache equals the sum of accepted lots of detached bids in the subtree. This gives a safe subtraction and justifies pruning when the remaining weight is zero. Positive raw lots make each bid's raw end strictly advance. Offsets and partial sums fit the root's INV-51 uint128 lot bound and therefore also uint256; removed-cache additions fit because the updated removed weight is bounded by the subtree's raw weight. |
| [Refund and fee removal](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L243) and [recursive fee removal](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L352) | Initially all flags and caches are zero. On a committed first winning detachment, the amount is the accepted interval from `previewBid`. `_removeFees` uses the same ID test and ordering branches as `locate` and increments each visited node once on return. The target belongs to exactly those subtrees on that path. The audited effect is the `Writes` premise, including the identity frame on every other node. Pending and owned fee transfers are outside the projection. `writes_preserve` proves that this effect maintains the cache invariant; `allocateAndRemoveFees` sets the target flag after the path update. Refund touches the separate settlement flag and refund accounting. |
| [Capital claim entry](../../../solidity/contracts/statoblast/SecurityPoolCapitalLedger.sol#L124), [materialization](../../../solidity/contracts/statoblast/SecurityPoolCapitalRepairAuctionDelegate.sol#L42), and [controller adapter](../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L194) | A successful first claim with positive fill calls fee removal for that bid on the corresponding engine. Zero-filled or already claimed bids return before that call. Multiple successful removals compose (the flag set only grows); reverted calls leave the committed projection unchanged. |

The result assumes correct deployment and adapter routing for the selected
auction, standard checked Solidity arithmetic and transaction rollback,
and calls with enough gas. It covers successful cursor calls and the
observable effects of committed operations. Clearing computation, refund
eligibility, fee distribution amounts, and the availability of a winning
claim under other guards are outside the proof. The public view rejects
calls before finalization or with an out-of-range cursor. The modeled
sweep supplies only zero and IDs returned by the same frozen auction.
