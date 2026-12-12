# INV-50 holding rate and cumulative releases

The holding fee calculated from a stored question principal fits the current
`uint128` rate field. At a fixed unit conversion index, the full-period
comparison of the two funding streams also decides whether the purchase
stream has released at most as much as the holding stream at every earlier
whole second. [Lean theorems](HoldingRate.lean)

## Principal and rate

At revision `007d38df2d`, fresh question snapshots have zero principal.
The mint checks the updated principal against the strict book bound before
saving the snapshot. Redemption rounds the retained fraction upward. Its
numerator uses the remaining shares, which are at most the positive opening
supply, so even the ceiling cannot exceed the opening principal. Other
successful saves copy the selected principal. Fee materialization changes
claim units and the fee start time. Child books can inherit old roots and
finalization can retain older snapshots. The induction bounds every slot,
so selecting an older snapshot preserves the bound. A reverted frame
contributes its opening store. The converted principal in the public
`question` view is returned in memory. The fee quote reads `scaledQuestion`.

With annual basis points at most 10,000, the largest arithmetic rate is
the ceiling of `(2^128 − 1) / (365 × 86400)`. The new cast preserves the
exact rounded rate across this domain. An enabled interval that survives
end-time normalization retains that rate. Zero rates, inadequate budgets
and expired intervals can disable the stream. The boundary example checks
the cast at maximum arithmetic principal without assuming a deployment
actually attains that value.

## Comparing the streams

For a single purchase stream with fee `F` and period `P > 0`, cumulative
raw release after `t ≤ P` seconds is `floor(F × t / P)`. With one active
holding stream, unit conversion index, zero opening carry, rate `r` in
scaled units and continuous funding through the same period, cumulative
raw holding collection is `floor(r × t / 10⁹)`. Full-period coverage
requires `F × 10⁹ ≤ r × P` because the purchase releases its entire fee at
expiry. Multiplying that inequality by elapsed time and taking the two
floors proves sufficiency at every earlier second.

`matched_principal` applies this result to a charge strictly above the
minimum when the scaled holding principal equals the raw purchase basis
times the settlement scale. It derives an exact comparison between the
rounding excesses of the raw period charge and the scaled one-second rate.
The earlier proofs detail how [raw cash reaches the capital ledger](../Distribution/README.md)
and how [settlement checkpoints affect purchase quotes](../Checkpoints/README.md).
## Exact opening carry and the one-unit bound

Let `S = 10⁹`, let `C` be the opening scaled holding-fee remainder, and keep the same unit conversion index, isolated purchase stream and continuously funded holding stream. Use matched elapsed seconds and exclude other additions to the shared remainder. The cumulative raw holding collection at second `t` is then `floor((r × t + C) / S)`. The purchase stream releases no faster at **every** observation from funding through expiry exactly when `C ≥ max(0, F × S − r × P)`. Necessity follows by observing expiry. Sufficiency follows by multiplying the endpoint inequality by elapsed time and using `t ≤ P`. [ReleaseBound.lean](ReleaseBound.lean)

Above the purchase minimum, if the scaled principal read by the holding quote covers the raw purchase basis times `S`, that least sufficient remainder is strictly below `S`. For **any** actual opening remainder, cumulative purchase release can lead cumulative raw holding collection by at most one raw collateral unit. A lead at any second implies a lead of exactly one at expiry, and the converse holds. The settlement stores the actual remainder produced by its prior conversions. Its range alone does not establish that it meets the lower bound. [Conversion](../../../../solidity/contracts/statoblast/SecurityPoolSettlementMath.sol) · [Remainder write](../../../../solidity/contracts/statoblast/SecurityPoolSettlementPricing.sol)

For a nonempty book at a unit index, `mint_covers_basis` derives the principal premise from the quote and mint operands whenever the prior scaled principal is at least `S − 1` or the new increment is divisible by `S`. It includes the cash cap and the ceiling in the raw quote. The comparison uses the whole principal read by the holding stream. Attribution to an individual provider still depends on allocation, and a rate normalized to zero or cut short cannot supply a full funded period. To close the literal no-faster clause, a source proof would have to derive sufficient carry and covering holding collections for all relevant reachable purchases and provider observations. The bound proved here does not give that universal order.

## Replay

Run from the repository root with native Lean 4.36.0 and solc 0.8.35.

```sh
python3 -IB formal/solidcore/inv50/HoldingRate/replay.py \
  --solc /path/to/solc --lean /path/to/lean
```

The runner compiles the pinned Solidity inputs and checks the direct principal
and snapshot assignments, the purchase and holding operands, the rounding
mode, normalization branches, raw mint quote, holding conversion, carry write and capital stream release. Source correspondence uses ordinary
Solidity storage and successful full-precision multiplication and division.
The replay builds the imported period-fee arithmetic from source and compares
the ten kernel axiom reports with the recorded sets.
