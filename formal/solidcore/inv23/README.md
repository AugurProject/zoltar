# INV-23 · Median and provisional outcome

[The current catalog entry](../../../docs/reference/invariants.html#inv-23)
is proved for the ordinary resolution rule, with no bound on the magnitude of
the balances, threshold, or cost in the Lean model. All Solidity `uint256`
inputs are therefore covered. The proof uses the maximum of the three pairwise
minima as an independent specification of the median.

| Catalog clause | Lean result |
| --- | --- |
| The non-decision threshold is reached exactly when at least two balances reach it, equivalently when the median reaches it. | `nondecision` proves the equivalence for every threshold, including zero and equality with the median. `at_threshold` names the equality case. `active_nondecision` and `refreshed_nondecision` cover the started-game view and refreshed cache comparison. |
| At or below the median, the result is None. | `at_or_below` proves the inclusive boundary. `at_median` applies it to the library's returned median. |
| Above the median, a strict leader wins. | `above` characterizes each labeled return. The leader need only exceed the other two balances. It can be below, equal to, or above the cost. |
| A nonempty top tie gives None. | `above` characterizes None above the median. `nonzero_top_tie` extends this to all costs and covers two-way and three-way top ties. A tie below the maximum permits the strict leader to win above the median. |
| An empty game gives Invalid at positive cost. | `empty_game` proves Invalid at every positive cost and None at zero cost. |
| All permutations of Invalid, Yes and No. | `median_permutations` enumerates all six orderings. With `nondecision` and `at_or_below` this gives the same threshold and boundary decisions in every ordering. `above` covers ties and all labeled strict leaders, and `strict_permutations` gives the six explicit output labels for a sorted triple with a unique maximum. The empty-game fallback always has the Invalid label. |

## Solidity correspondence

The source binding uses main `4e35331bccf864d51559617cd82986ab517b20bc`.
The checker compares the INV-23 required property and every file in the import
closure of the bound sources against that commit, after obtaining typed ASTs from
solc 0.8.39 under the main compiler profile. Declaration IDs
check the call targets, and the enum declaration checks the result labels. The
binding uses the following source-to-model correspondence.

- `EscalationGameCalculations.getOutcomeBalancesAttoRep` supplies the stored
  balances in slots 0, 1, and 2. `BinaryOutcomes.BinaryOutcome` orders these as
  Invalid, Yes, and No, with None at 3. `EscalationGame` inherits those reads.
- `EscalationGameMath.medianBalanceAttoRep` returns the first
  balance lying inclusively between the other two and otherwise returns No's
  balance. These are the branches in `solidityMedian`. The two threshold
  guards call `_countBalancesAtLeast`, which increments a zero-initialized
  `uint8` once for each inclusive comparison. `count_safe` bounds it by 3.
- `resolveQuestion` first uses that count at the supplied cost, then tests
  for three zero balances, then calls `_getStrictLeaderOrNone`. `resolve`
  and `leader` preserve that branch order and the three pairs of strict
  comparisons. `getQuestionResolution` supplies the current cost from
  `totalCostAttoRep`; `getBindingCapitalAttoRep` directly returns the median.
- The median, count, resolution and strict-leader functions are internal
  functions of the `EscalationGameMath` library. Main moved them there from the
  former external `EscalationGameProofVerifier` without changing their bodies; only
  visibility and `calldata` to `memory` changed. `hasReachedNonDecision` calls
  the library once the start bond is positive. `_initializeStartParams` requires a positive start bond and a
  strictly greater threshold.
- `EscalationGameDepositDelegate._appendDeposit` refreshes the cache after
  writing the updated balance and uses its inclusive threshold comparison
  for `NonDecisionState.Local`. The carry entry point
  `EscalationGameCarry.initializeForkCarry` delegates to
  `EscalationGameDepositDelegate.initializeForkCarry`, which writes all three
  inherited balances, refreshes once, then uses the same comparison for
  `NonDecisionState.InheritedThresholdTie`. `_refreshCurveCrossing` reads
  the median via the game interface and skips the cache write only on
  equality. `refreshed_nondecision` proves the threshold comparison even
  with an arbitrary prior cache value.

## Assumptions and proof boundary

- There are no unproved arithmetic clauses of INV-23 in its ordinary scope.
  The game wrapper's threshold claim applies once started. A prepared game
  has threshold, median and start bond all zero and explicitly returns false,
  even though the pure comparison at zero returns true.
- The provisional rule applies without the fixed inherited outcome override.
  A fixed inherited outcome can replace the provisional result after the
  deadline. The proof accepts the cost determined by the game as input.
  Curve evaluation, finality, authorization, snapshot validity and
  reachability of balances are outside the claim.
- The source correspondence is a translation of the pinned branches, checked
  against their typed calls and labels. It assumes canonical delegate wiring and successful reads and cache refreshes. The Lean kernel
  checks the arithmetic and branch claims. Solidity-to-EVM compilation
  correctness and universal bytecode equivalence are outside the proof.

## Validation

From the repository root, use native solc 0.8.39 and Lean 4.36.0.

```sh
python3 -IB formal/solidcore/inv23/check.py --solc /path/to/solc --lean /path/to/lean
```

The AST pass mirrors the main compiler profile's in-memory pragma substitution
for OpenOracle, WETH9 and Multicall3, and the OpenOracle import alias. No imported Solidity source is edited.

`bun run ensure-contract-artifacts` checks the current artifact set before
the following local Anvil fixtures. They exercise deployed bytecode, while
the Lean proof supplies the universal claims.

```sh
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'ordinary resolution follows the median boundary' \
  solidity/ts/tests/escalationGame/reportingArithmetic.test.ts

bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'a fixed-outcome continuation settles an inherited threshold tie' \
  solidity/ts/tests/escalationGame/continuationTies.test.ts

bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'start-bond lead flip at activation|a start-bond deposit whose cumulative|a change of leader restarts no response period|tie children cannot report or settle' \
  solidity/ts/tests/escalationGame/lifecycleGuards.test.ts \
  solidity/ts/tests/escalationPureCurve.test.ts \
  solidity/ts/tests/auditE2EInheritedThresholdTie.test.ts

bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'sub-bond threshold fill cannot restore|stays unstarted until the first report|unmaterialized child pool of an undecided parent game' \
  solidity/ts/tests/escalationGamePrepare.test.ts \
  solidity/ts/tests/statoblast/securityPoolResolutionEconomics.test.ts \
  solidity/ts/tests/auditChildFeeRestart.test.ts
```

The pure-math fixture covers all 125 labeled small triples, including the
zero triple and both kinds of ties, and tests costs and thresholds around the
median. The other fixtures exercise the live ordinary views and local and
inherited threshold paths, including the prepared-game guard. The filtered
payout, MMR, unrelated lifecycle and fee cases exercise separate properties.
