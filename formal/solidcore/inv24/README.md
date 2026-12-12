# INV-24 — Last open curve second

For a started ordinary game, write (B) for the start bond, (H) for the
non-decision threshold, (L) for the stored scaled logarithm, (T=4,233,600)
for the duration in seconds, and (m) for the median of the three cumulative
outcome balances. The crossing domain is `0 < B ≤ m < H`. Equality at the
bond is included because the lower branch of `computeCurveFinalityElapsed`
uses a strict comparison. The integer forward curve is nondecreasing on
`[0, T]` and can have plateaus. The proof allows a zero scaled logarithm and
a crossing at the terminal step.

`crossing` proves that the exact elapsed output (t) is below (T) and
satisfies `cost(t) ≤ m < cost(t + 1)`. The search starts with a low endpoint
below target (m+1) and a high endpoint at or above it. Each midpoint update
preserves that bracket and shrinks its width. When the endpoints are
adjacent, subtracting one from the returned high endpoint gives the low
endpoint. Integer division and the final cost cap preserve order.
`lastOpen` uses that order to show that, among seconds in `[0, T]`, exactly
the seconds at or before (t) satisfy the open-cost inequality.

`median_ordered` covers all six assignments of sorted balances to outcomes,
including ties. `excess_independent` uses equality of the actual median
output. If an increase or decrease in a leader's excess preserves the
median and curve parameters, the exact elapsed output is equal in both
states. At a same-median balance write the cache refresh leaves the existing
elapsed value in place. `refresh_current` also proves that recomputation
restores the value after a changed median. `ordinary_deadline_crossing`
lifts the result to the successful ordinary end-date read with current
cache. `ordinary_deadline_excess_independent` proves that this date is
unchanged when both reads select the ordinary curve branch, both caches are
current, and activation time, median and curve parameters are held fixed.
A local non-decision selects its recorded timestamp before the curve branch.

## Source correspondence

The source binder checks the exact Solidity bytes used for this manual
projection at main `4e35331bccf864d51559617cd82986ab517b20bc`. The current
checkout is the validation input.

| Solidity location | Lean projection and correspondence |
| --- | --- |
| `EscalationGameFactory._escalationGameInitCode`, `EscalationGameState` constructor, `EscalationGame._initializeStartParams` | The factory supplies the game delegate wiring. Initialization stores positive (B), larger (H), and the internal `EscalationGameMath.computeLnRatioScaled` result as (L). The proof takes that stored integer as an input. |
| `EscalationGameMath.computeIterativeAttritionCostAttoRep`, `EscalationGameTypes.sol`, `Constants.sol` | `Curve.cost` reproduces the endpoint returns, exponent `L * elapsed / T`, quotient and remainder by 693,147, scaled Taylor recurrence for `k = 2,…,15` starting from `SCALE + remainder`, shift by the quotient, multiplication by the bond followed by division by 1,000,000, and the threshold cap. Every division floors. Iterating past a zero term adds only zeros. The largest remainder's sum is checked against twice the scale to prove monotonicity across quotient changes. The proof also shows that the shift fits when the quotient is below 235. |
| `EscalationGameCalculations.getOutcomeBalancesAttoRep` and `getBindingCapitalAttoRep`, `EscalationGameMath.medianBalanceAttoRep` | `medianBalance` reads the three balances in Invalid, Yes, No order and implements the same inclusive between checks. |
| `EscalationGameCalculations._firstSecondAtCost`, `computeCurveFinalityElapsed`, and `computeTimeSinceStartFromAttritionCostAttoRep` | `firstSecond` uses the same midpoint and branch update. `Curve.finalityElapsed` models the median-based elapsed read. `Curve.inverse` gives the public inverse's distinct lower-endpoint behavior. |
| `EscalationGameDepositDelegate._appendDeposit`, `_refreshCurveCrossing`, and `initializeForkCarry` | The ordinary balance write refreshes the cache immediately. A continuation installs all three inherited balances in one call and then refreshes the cache once. A fresh ordinary game begins with zero median and zero cached elapsed. Since its bond is positive, the below-bond branch returns zero. The cache proof covers refreshes from this coherent state and assumes the cache invariant at the selected read. |
| `EscalationGameCalculations.getEscalationGameEndDate`, `_fixedQuestionEndDate`, and `totalCostAttoRep` | `endDate` projects the deadline selector. `fixedQuestionEndDate` translates the stored security-pool final-after time, or the branch anchor when none is stored, to native time through the pool clock, which the model takes as an input function. `Curve.clockCost` projects the cost wrapper after clock selection; after a fork its timestamp is the pool clock translated to native time. |

## Exceptions and assumptions

- A median below the bond returns elapsed zero. A median at or above the
  threshold returns (T). The forward cost returns (B) at zero and (H)
  at (T), and its entry point rejects elapsed values above (T).
  The public inverse at or below the bond returns zero even if a bond
  plateau extends past zero.
- The clock wrapper uses zero cost at nonpositive elapsed time and the
  threshold at elapsed (T) or later. A fork can freeze its clock. The
  crossing theorem concerns the forward elapsed curve.
- An unstarted game or paused continuation has no finite deadline. Local
  non-decision takes the recorded timestamp. An inherited threshold tie
  uses the continuation branches. A resumed fixed outcome uses the fixed
  deadline, with the branch anchor as the fallback when there is no stored
  final-after time. A resumed, non-fixed continuation that has already reached its
  cached elapsed deadline clamps to its resume time. Fixed outcome
  finalization still observes the timestamp and fork checks in
  `getFinalQuestionResolution`.
- Solidity correspondence assumes canonical delegate and clock wiring,
  and successful arithmetic and execution. For an interior cost read, the
  two variable products `L * elapsed` and `B * expScaled` must fit
  uint256 and the shift quotient must be below 235. The recurrence itself
  uses terms bounded by the initial remainder, below the scale, and at
  most 15 such terms are added to the scale. The search stays within (T),
  and (m+1) fits because (m<H) and (H) is a uint256. Deadline reads
  assume their timestamp arithmetic fits the corresponding Solidity types.
- The proof does not establish a bound on the error in the initialized
  logarithm, universal success of checked products for all initialized
  games, end-to-end EVM semantics for the projection, lifecycle
  reachability, the pool's native time translation, or correctness of
  resolution and settlement. The fixed-date model takes the pool's
  translated deadline as an input.

## Validation

The payout change in #1882 preserves the forward cost, median search and cache refresh. The updated source pins and Lean proof were replayed on the merged sources.

From the repository root with Lean 4.36.0 and the repository's Bun and Anvil
dependencies installed:

```sh
python3 -B formal/solidcore/inv24/bind_source.py
lean formal/solidcore/inv24/Inv24.lean
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  solidity/ts/tests/statoblast/escalationCurveCache.test.ts \
  solidity/ts/tests/escalationGame/attritionMath.test.ts \
  solidity/ts/tests/escalationPureCurve.test.ts \
  solidity/ts/tests/statoblast/forkTimeFinality.test.ts \
  solidity/ts/tests/statoblast/securityPoolContinuationFinality.test.ts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'empty fixed question stays final|inherited threshold tie' \
  solidity/ts/tests/statoblast/fixedContinuationSecondFork.test.ts \
  solidity/ts/tests/escalationGame/continuationTies.test.ts
```

At the original proof revision `54eed6d8e8`, the first fixture run passed 32 cases, including exact cached and recomputed
elapsed crossings after balance changes, forward and inverse endpoints,
the small interior step and zero-log plateau, and the deadline around
activation or a fork. The second passed six fixed-outcome and inherited-tie
cases. The Lean file includes executable checks at the small-step and
zero-log coordinates and audits the main theorems' axioms.
