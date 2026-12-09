# INV-50 ordinary provider credits

Bound to main `4e35331bcc` (originally baseline `e6823a22e8`). This refinement proves
a provider-level comparison for matched allocation states and checkpoints.
It follows raw collateral through collection or release, proportional
allocation, lazy fee tags, owner settlement and successful payout.

## Source correspondence

- **Purchase fees.** Services pulls the charged fee from the buyer directly
  into the capital ledger and stores it. The canonical ledger completes
  purchase funding, and Services passes the stored fee to
  `capital.fundVestedFees`, which funds the purchase-fee schedule of the
  authorized fee-stream clone. [Current purchase accounting](../Current/README.md)
  supplies the charge and funding equations, including the zero-fee skip.
  In [Accounting.lean](Accounting.lean), `release_exact` uses the INV-08
  checkpoint invariant. The checkpoint returns cumulative whole vesting
  through its wall time less the previously released amount.
  `purchase_marginal` uses the current purchase contribution proof.
  With older vesting numerator `N`, purchase fee `F`, period `P`, funding
  time `T` and comparison time `t ≥ T`, the marginal cumulative release
  is `floor((N % P + F * min(t - T, P)) / P)`. Later interval comparisons
  need the difference of the marginal cumulative releases at both endpoints.
  The purchase stream shares its numerator and remainder across deposits.
- **Holding fees.** The settlement book advances its fee clock and, during
  funded accrual, charges the difference of its aggregate fee integrals.
  `BookCash.accrue` takes that weight delta `W`. With scale `S = 10^9`,
  raw backing `C`, book units `U` and remainder `r`, the pre-charge net
  is `C*S - r`. The conversion floors `W * net / U` in scaled cash,
  adds `r`, and then divides by `S` to obtain raw escrow cash. Its
  remainder stays in the book. Cash and units both decrease, so a later
  conversion uses the resulting state. The scaled conversion is zero
  for zero weight or zero units. Mint dust and other fee activity can
  also enter the same carry and escrow. `BookCash.collect` clears the
  existing escrow and returns its full value, including any earlier
  escrow. Settlement queues the collected cash for Services, which
  credits the canonical capital ledger and increases its deferred
  custody balance. The capital ledger mirrors that custody credit and
  immediately passes the amount to the earnings allocator. The Lean
  state projects the arithmetic amounts. The Services queue and mirror
  correspondences use the settlement collection and deferred custody
  paths audited in [INV-59](../../inv59/README.md).
- **Call boundaries.** In an ordinary active capital checkpoint, Services
  may collect once at a stale-price stop, then at the current pool time.
  Each nonzero holding collection has its own allocator call. Demand
  synchronization writes demand, leaving allocation weights intact.
  Capital then makes one earnings credit for purchase and resolution
  releases **added together**. `checkpointCredits` preserves this
  order. Entries of zero model skipped credit calls. Each actual call
  separately floors its assigned amount; the resolution release, when
  present, shares that floor with the purchase release.
- **Index allocation.** [Allocation.lean](Allocation.lean) projects
  `creditProportionalFees` onto the active, current and next roots in
  that order. With raw cash `a`, total commitment `K` and eligible
  commitment `E`, the index assigns `floor(a * E / K)`, or zero at
  `K = 0`. No accepted price means `E = 0`. Earnings eligibility
  uses full commitment, including in retiring batches. Capital queues
  the unassigned complement for burn. Each batch receives a floor
  against the remaining eligible total and remaining cash. Inside a
  fully eligible subtree the credit stays at the subtree root. At an
  ordered eligibility boundary the fully eligible right subtree takes
  a floor first and the residual continues left. With a partial right
  subtree, there is no eligible left weight, and the budget continues
  right. A zero eligible slice receives zero. The proof uses the
  existing INV-22 index fee tree and its exact-complement split. During
  preview or touch, the accumulated fee at a branch sends a floor to
  its left child and the complement to its right.
- **Owner credit and payout.** At a balance observation the outstanding
  amount is the owner's stored fee balance plus the preview of its one
  ordinary position, if present. A claim checkpoints first, then
  touches and clears the position's fees, books them to the owner,
  and clears the booked fees for delivery. `payout_of_preview` plugs
  the touched preview into the existing INV-59 materialization proof.
  `payout_delivery` identifies the final positive transfer after the
  custody funding legs, on successful delivery to an eligible recipient.
  A zero entitlement sends nothing. `creditBalance_total` counts the
  fee once across outstanding and cumulatively paid; a successful
  payout changes where it is counted.

The correspondence assumes canonical wiring, an operational index with
valid price-ordered trees and nonempty projected roots with positive live
weights, unique position IDs, and a valid owner-to-position mapping.
Successful execution supplies the Solidity arithmetic bounds, including
the index's checked uint128 fee tags, and the guards, authority and
transfer conditions. The payout projection takes the root-first touch
result as its leaf input. Other lifecycle operations, intervening
touches and membership changes, auction cohort allocations and arbitrary
Solidity execution are outside this projection.

## What the comparison proves

`allocate_budget` reconciles assigned and unassigned cash exactly.
`previewed_budget` counts all pending tags once across the leaf entitlements.
`allocate_preview_assigned` needs only ordering of the assigned amounts
for a single call at the same state. `provider_comparison` compares two aligned lists of raw credits from
the same initial capital state. It holds with the same accepted-price
eligibility, commitments, roots, position and opening fee tags, owner
booked balance and prior payments. Each paired credit in the first
path must be at most its partner in the second. There are no intervening
weight, topology or touch changes within the credit lists. The closing
outstanding-plus-paid value is monotone, and its increase is bounded
by the difference of the two assigned totals. Observing both paths
before claim gives the outstanding comparison. For paid balances, the aligned credit lists must extend through both claim
checkpoints. Each `claimEarnings` checkpoints before calling the delegate
for delivery. Successful claims on both paths then give the paid comparison. If only one path claims, use the
combined measure.

`replace_credit` permits common credits before and after the
replacement. The position's increase is at most the difference of the
two assigned amounts at the replacement slot, which is at most the raw
difference. `replace_credit_eq` gives identical closing fee trees when
those two assignment floors agree. At fixed booked and paid balances,
the same observation or payout choice then gives equal balances.
`purchase_le_holding_at_slot` composes the stream release and holding
conversion with the replacement theorem. It permits a common amount
inside the replacement credit only where the actual comparison pairs
the calls with that same grouping.

The two sources can meet inside a pending tree tag, even when they were
allocated by separate calls. In the equal-weight example in
[Controls.lean](Controls.lean), either one-unit credit alone gives
the left owner zero, while both credits together give that owner one.
This makes a per-source attribution meaningful only relative to a
specified counterfactual, with its initial tags, other calls and
checkpoint order held fixed. The controls also check distinct
eligibility floors and holding carry across collections.

## Relation to the catalogue clause

Main's catalogue states the release clause per purchase: above the minimum, the amount
"it has released at any second" is less than one raw unit above the exact holding-rate
accrual on its principal. That clause is unresolved; see [Current purchase
accounting](../Current/README.md#release-clause-unresolved). The fee's own vesting
satisfies it (`releaseBound`), and the whole-schedule release after a new fee does not
(`aggregateWitness`). This package is a supplementary provider-level refinement: it
follows the released cash through allocation, fee tags, owner settlement and payout for
matched allocation states, and does not by itself compare provider receipts with
holding fees.

## Replay

From the repository root, with Lean 4.36.0, solc 0.8.39, Python 3 and the
repository-pinned SolidCore checkout with built Mathlib dependencies:

```sh
LEAN=/path/to/lean SOLC_039=/path/to/solc-0.8.39 SOLIDCORE=/path/to/SolidCore \
  bash formal/solidcore/inv50/Distribution/replay.sh
```

The driver checks the baseline source hashes and invokes the current
INV-08 source, ABI and layout binder. It compiles the INV-08 and current
INV-50 source dependencies, the INV-22 index projection and its INV-61
arithmetic dependency, and the INV-59 payout projection in a temporary
directory. Warnings are errors. The theorem audit traverses dependency
axioms and allows only `propext`, `Classical.choice` and `Quot.sound`.
The source correspondence for the two allocation passes is handwritten.
