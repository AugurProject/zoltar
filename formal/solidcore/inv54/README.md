# INV-54 Exact early refund eligibility

For an existing, unsettled bid in an open repair auction, the early-refund
quote is positive exactly when that bid would receive zero lots if bidding
stopped now and the engine closed at the original raise limit with floor
zero. Once excluded, the same bid still receives zero lots after further
admissions, at any raise limit up to the original and any nonnegative
floor, with the same inventory. This holds even after the bid is refunded.
[Current catalogue entry](../../../docs/reference/invariants.html#inv-54)

The proof covers these clauses for represented auction books at
`86a319552b`. It also computes the bid prefix from represented packed
storage and links the result to the modeled public quote, refund, close
and position read. The Solidity correspondence premises are below.

## Check from source

In a checkout of `86a319552b` with this directory added, run with Python 3,
Lean 4.36.0 and native solc 0.8.35+commit.47b9dedd on PATH, or supply their
paths as shown.

```sh
LEAN=/path/to/lean SOLC=/path/to/solc python3 formal/solidcore/inv54/check.py
```

The checker verifies the exact catalogue property and compares the
catalogue and the controller and engine's transitive Solidity sources
with the pinned Git blobs. It compiles those sources with native solc,
checks the packed root, mapping and member layout against the Lean fields,
and reuses INV-51's typed-AST checks for refresh and rotation writes. It
builds the pinned shared [INV-51 tree and storage sources](../inv51/README.md)
and all INV-54 proof modules in an isolated temporary directory. It treats
Lean warnings as errors, checks the public proof roots for nonstandard
axioms, and evaluates the book and lifecycle examples. No generated model,
prebuilt proof cache or INV-18 files are required.

## Why exclusion persists

The engine sorts bids by minimum REP per lot, then by bid ID. The bid
prefix is the sum of raw lots ahead of the target bid. At cap `C`, inventory
`I`, floor `F` and bid minimum `P`, the target's capacity is
`min(C, I / max(P, F))`, using integer division. For a bid of positive size,
the filled lots are zero exactly when its prefix reaches or exceeds that
capacity. The proof checks the funded traversal's left, stop and right
branches and the zero-cap shortcut. A close computes the bid's fill by
subtracting the two ends of its lot interval after clamping each to the
clearing count.

New bids retain every old entry and can only increase the lots ahead of
it. A smaller cap or higher floor can only decrease the capacity. At floor
zero and the original cap, equality at the threshold pays the whole
commitment. One extra funded lot can make the bid partially filled and
ineligible for early refund.
[Book arithmetic](Inv54Book.lean) · [Both clauses](Inv54Catalogue.lean)

## Premises and Solidity correspondence

- **Book and terms.** The opening book has a represented history of
  successful admissions from an empty tree. Later books come from
  extending that history, with the original lot value and inventory held
  fixed. The target entry exists in the opening book, belongs to a nonzero
  bidder and is unsettled for the quote. The lot value is positive and the opened engine uses a positive REP grid.
  The history supplies fresh sequential IDs, positive bid limits and
  sizes, the uint96 ID and uint128 total-lot bounds, sorted order, and
  correct cached subtree totals. It remains a premise that production
  initialization and successful admissions refine this history.
  Non-admission operations must preserve the tracked bid and raw book
  across the compared reads, including refund, close and any intervening
  fee operations. [Engine admission](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L112)
- **Packed prefix.** At both reads, the supplied memory must represent the
  actual book through the packed root and child links, cached raw lots,
  bid prices and sizes, and the zero-cache sentinel for empty children.
  Both reads use the same supplied mapping-base function and the same
  uint96 bid ID, zero-extended to the Solidity uint256 key. The modeled
  search has a budget of 137 node tests from the AVL height bound.
  The accumulator plus the active subtree total fits uint128, so each
  checked prefix addition fits uint256. This covers reached bids and the
  separate empty-root/zero-target example with its sentinel premise.
  [Computed prefix](BidPrefix/README.md)
- **Quote and refund.** The open flags, bidder, settlement flag and opened
  terms must correspond to the same controller and engine across the
  opening reads. For an actual payment, the caller must be the bid owner,
  the recipient nonzero and the refund call successful, including the
  collateral transfer. The controller forwards its caller as bidder.
  A successful admission bounds `lots * lotAttoEth` by uint128; the proof
  uses natural numbers for the lifecycle arithmetic along successful
  paths. The view and refund can run before finalization without a separate
  deadline test. [Engine quote and refund](../../../solidity/contracts/statoblast/SecurityPoolUniformPriceRepairAuction.sol#L210)
- **Close and position.** The successful-close premise includes authority,
  deadline, grid and cap checks, quote eligibility, the selected branch,
  and completion of the preview and external calls. The eligible controller
  branch chooses the opening cap and a grid-aligned floor. Cancellation
  chooses cap and floor zero. For nonzero cap, the actual funded read must
  agree with the decoded `funded` traversal at the finalization book, fixed
  inventory, selected cap and floor, and offset zero. For cap zero the
  recorded count is zero. Successful completion covers `_lotAt` and the
  bounds for the other clearing fields. The finalization book must be the
  represented book retained for the position read, which uses the committed
  `clearing.filledLots` and the same target even when settled.
  [Lifecycle](Lifecycle/README.md) · [Composition](Composition/README.md)

For a represented closing snapshot, the finalization proof follows the
engine’s successful writes from the fresh preview through the stored fill.
When the bid mapping cells are disjoint from those writes, the refunded
bid retains its bidder and reads back with zero filled lots.
[Closing preview](ClosingRead/README.md) · [Finalization readback](Finalization/README.md)

The result is a source-level proof with those premises. Establishing them
for concrete transactions requires storage and execution refinement,
including transfer behavior, callbacks and rollback. The node-test bound
is independent of gas.

## Compiled execution evidence

The existing [auction-engine tests](../../../solidity/ts/tests/auditAuctionEngineFuzz.test.ts)
compare the early-refund result with floor-zero fills, check clearing at
reduced caps and higher floors across further bidding, and exercise
settlement. The [controller integration test](../../../solidity/ts/tests/auditE2EAuctionChildSecondFork.test.ts)
exercises an actual early refund and subsequent close on the same auction.
Run these against current compiled contracts with the repository's
artifact prerequisite and focused test runner.

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts solidity/ts/tests/auditAuctionEngineFuzz.test.ts \
  -t 'early refunds identify|exhaustive small configurations|random configurations with settlement'
bun ./tooling/testing/bun-test.mts solidity/ts/tests/auditE2EAuctionChildSecondFork.test.ts \
  -t 'tie at the margin'
```
