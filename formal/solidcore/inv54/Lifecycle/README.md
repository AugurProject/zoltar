# INV-54 public refund and settlement lifecycle

For one opened controller and its engine, `quote_eligibility` connects the
public early-refund view of an existing unsettled bid to zero fill in the
counterfactual close of the current book at the opening cap and floor zero.
`refund_then_position` starts with a successful public refund and follows
the same bid through subsequent successful admissions and a successful
controller finalization. It proves payment of the full commitment, retention
of the raw book at refund, preservation of the settlement flag through close,
the recorded clearing count at the selected close inputs, and a public
`bidPosition` returning the same bidder with zero filled lots.
[Lifecycle proof](Inv54Lifecycle.lean)

## Source correspondence

The mapping below was checked against the pinned Solidity bodies. The
checker verifies that those source files, their transitive imports and the
catalogue still match the pinned revision.

| Source | Lifecycle projection |
| --- | --- |
| [Controller constructor and opening](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L76), [engine start](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L94) | The controller creates its engine with itself as controller. Once `open` succeeds, it has passed the final `targetLots`, immutable inventory, lot value, deadline and grid to the engine and set `opened`. The one-shot `!opened` guard and engine `onlyController` restrict later writes to those terms. The model fixes those values for one engine and represents its initialized, unfinalized phase by `OpenState`. |
| [Engine early-refund view](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L210), [controller wrapper](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L204), [engine refund](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L243) | The view returns zero for finalized, missing or settled bids. Its threshold is the minimum of the opening cap and inventory divided by the bid minimum. Equality at the threshold pays all lots. The wrapper supplies its caller as bidder and forwards the same ID and recipient. The successful pre-finalization branch requires owner, unsettled status, nonzero recipient and nonzero amount. It sets only the tracked bid's settlement flag in the bid/book projection. Neither the view nor the refund tests the deadline. |
| [Engine admission](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L112) | Successful admissions write a fresh, incremented ID and insert that bid. The target's owner, lot size, limit and settled flag survive. The inherited `Extension` relation represents those insertions and proves retention of the old entry in the raw book. A trace with no further admissions uses its reflexive case. |
| [Controller finalization](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L144), [engine finalization](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L144), [engine preview](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L177) | The authority closes at or after the deadline from the opened, unfinalized phase. The eligible controller branch supplies the same opening cap with the quote floor. The ineligible branch supplies cap and floor zero. The engine guards the cap and grid, returns zero filled lots at cap zero, and otherwise takes the funded count. It assigns `clearing = result` and sets `finalized`. The controller may adjust its returned raised amount, which leaves the engine's recorded filled count intact. |
| [Controller bid position](../../../../solidity/contracts/statoblast/SecurityPoolRepairAuction.sol#L184), [engine bid preview](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L193), [accepted prefix](../../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L313) | After finalization the controller forwards the same bid ID to `previewBid` and projects its bidder and filled lots. The preview checks existence, then subtracts the two prefixes clamped to the recorded count. The settled flag does not enter the calculation. The post-close observation is the position read. A second refund of an already settled bid fails the refund guard. |

## Boundaries

This is a source-level projection for ordinary successful calls after
opening. It takes the successful call guards, decoded bid payload and tree,
and admission refinement as the boundary with Solidity execution. The
same target key and owner are fixed across the trace. The model's natural
numbers describe checked arithmetic on successful paths. It does not prove
storage decoding, checked word bounds, quote eligibility, external transfer
success, rollback, or behavior under callbacks. The completion of
`previewFinalization`, including `_lotAt` and arithmetic for the other
clearing fields, is part of the successful-close boundary.

The prefix reads at refund and position lookup and the funded read for a
nonzero close cap are explicit correspondence premises. The zero-cap path
requires no funded read. The internal traversal theorem stays in
[Inv54Book.lean](../Inv54Book.lean), and the logical book-extension argument
stays in [Inv54Catalogue.lean](../Inv54Catalogue.lean). This layer does not
claim an execution refinement for either traversal.

## Validate

Run the [source-only INV-54 checker](../README.md#check-from-source) to check the lifecycle roots and the examples for view flags, repeated refund, deadline, grid guard, cancellation and recorded-count subtraction.
