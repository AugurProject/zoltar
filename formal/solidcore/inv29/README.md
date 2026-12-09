# INV-29 Deferred report recovery

This package covers all four clauses of catalogue entry INV-29 at main `4e35331bcc`. Lean checks a transition model for one registered report ID and action sequences of arbitrary length. The Solidity correspondence below is a manual source audit. The checker pins the audited inputs and catalogue property and checks the Lean theorem dependencies.

| Catalogue clause | Lean result |
| --- | --- |
| Recovery uses the original settlement time | `settled_clock_frozen` preserves both stored oracle clocks after settlement. `recovery_clock` requires freshness at the original observation and proves that an accepted recovery retains the canonical timestamp or installs the original observation with its fixed expiry. |
| Delay cannot buy another validity window | `delay_cannot_restore_freshness` uses the strict expiry boundary. `expired_after_settlement_cannot_be_accepted` carries that result across intervening actions. `stale_recovery_retires` proves terminal rejection, unchanged canonical expiry, and no batch run when validation reaches the stale branch. |
| Upstream settlement and terminal local outcome are distinct | `settled_pending` describes the upstream write. `deferred_callback` preserves the local state at excessive base fee. A rolled-back callback has the same local projection. `unsettled_recovery` rules out recovery before the upstream write. |
| The local batch cannot run twice | `active_processing_blocks_completion` covers the active completion guard. `terminal_is_absorbing` preserves either terminal outcome and the batch count through every suffix. `single_local_batch` bounds committed runs from request onward, including rejected reports operating on canonical authority. |

## Source correspondence

- **Oracle clock writers.** `SharedPoolPriceFeed._createReportEscrow` selects timestamp mode and full game storage, and copies the immutable feed challenge period into the game. `SharedPoolReportEscrow.start` calls `OpenOracle.report`, which allocates a fresh ID from `nextReportId++`, records the initial `reportTimestamp` and requires an initial zero `settlementTimestamp`. `OpenOracle.dispute` can replace the stored report timestamp and amounts only before settlement and before the current eligibility time. `OpenOracle.settle` checks the authenticated game, requires a nonzero report timestamp and eligibility, and writes the actual settlement block timestamp and final game before the escrow callback. Both dispute and settlement check the settled sentinel. A subsequent request uses a fresh ID.
- **Recovery predicate.** `recoverSettledPendingReport` forwards the latest pointer to `recoverReport`. The ID-specific entry requires a known escrow, pending local outcome and a nonzero stored `settlementTimestamp`. It passes the stored amounts to `_completeReport`. The authenticated alternative is `SharedPoolReportEscrow.openOracleCallback` → `SharedPoolPriceFeed.settleReport` → `_completeReport`. Both entries converge on `_validateSettledReport`, which reads the stored final `reportTimestamp` and computes the observation time by adding the challenge period. The actual settlement timestamp serves as proof of upstream settlement and appears in the recovery event.
- **Freshness and its writers.** `_isFreshPriceTimestamp` requires a nonzero observation with `block.timestamp < observation + priceValidityWindowSeconds()`. The window adds the challenge period to the chain's configured slack, five minutes by default and one hour on Sepolia. Only the strictly newer accepted branch writes `lastSettlementTimestamp`, exposes the corresponding expiry through `priceValidUntil`, and sends that expiry, with the new epoch and the feed's uncertainty, directly to the capital ledger's `acceptPrice`, which admits only the pool's canonical feed (`onlyPriceFeed`). The wrapper delegates to `SecurityPoolCapitalLifecycleDelegate.acceptPrice`, which stores the supplied deadline in `priceValidUntil`. The theorem `recovery_at_or_after_expiry` rules out acceptance of a pending report at the exact deadline and at every later time. An equal-time acceptance retains the canonical clock. `reportAuthorization` also applies the original observation clock to candidate-specific growth authority. Rejection reasons are `PriceReportRejectionReason` values. A candidate rejected as `Uneconomic`, `RepBudgetInsufficient` or `NotNewer` may still operate against an independently fresh canonical price if the fallback guards pass. That path writes a rejected outcome and preserves canonical expiry. `Stale`, `ReportingClosed`, `CounterSaturated` and `ZeroLiquidationPrice` grant no fallback.
- **Separate completion and batch writers.** OpenOracle ignores the callback success flag and may commit settlement when the local callback fails, subject to its own gas guard. An outer settlement revert rolls back both layers. In the feed, `_requestPrice` writes the initial pending outcome at the fresh ID, and `requestSecurityPoolPriceWithOperations` attaches the batch before refunding excess bounty. Only `_completeReport` writes an accepted or rejected outcome. Deferral exits before that write. Recovery reverts on deferral, while the callback can return with outcome pending. The latest-candidate pointer can move independently of the per-ID outcome. Completion sets `processingReport` and writes the outcome before calling the external checkpoint or entering the sole `_executeReportOperations` call site. The common guard checks both the processing flag and pending outcome. The ledger admits `executeReportOperation` only from the canonical feed and only for an allowlisted report operation. A batch run counts entry into committed processing of a nonempty batch. Its individual operations may skip or fail under deadline, price, selector, and gas checks. A revert of the entire local completion rolls back the batch and terminal write together.

## Model assumptions

The model starts after a successful request on the canonical deployment and follows that registered ID. It assumes authenticated OpenOracle game preimages, correct escrow and feed identities, checked report-ID allocation, and timestamps within the nonzero `uint48` settlement range. Clock arithmetic is represented by natural numbers. The accepted clock-write transition represents successful checked arithmetic, the `uint48` expiry guard, and a successful checkpoint. EVM call-frame rollback and static validation calls are part of the manual correspondence.

The configuration stays constant within a trace. The delay result compares nondecreasing block timestamps explicitly. Economic, reporting-window, and operation-related reads are supplied as observed branch inputs. The model allows arbitrary changes to the canonical clock by other reports and abstracts away the pre-settlement dispute restrictions beyond the settled sentinel. Those choices admit more traces than the Solidity paths. Successful nested completion is excluded by the source processing guard. Reverted or unauthenticated calls have an unchanged projection. Individual operation effects and keeper liveness are outside this safety claim.

## Validation

From the repository root, use Python 3 and Lean 4.36.0. The checker compiles the source in place without generating Lean artifacts. Each audited theorem depends only on `propext`.

~~~sh
python3 -IB formal/solidcore/inv29/check.py --lean /path/to/lean
~~~

With the repository dependencies installed, validate the deployed-contract paths with the existing fixtures.

~~~sh
bun run ensure-contract-artifacts

PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'shared price feed defers|#1248 recovery|recovery rejects|preserves first same-time price|reentr' \
  solidity/ts/tests/statoblast/sharedPriceFeedBaseFeeDeferral.test.ts \
  solidity/ts/tests/statoblast/securityPoolReportOperations.test.ts \
  solidity/ts/tests/statoblast/securityPoolSharedFeed.test.ts

PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts \
  --test-name-pattern 'failed OpenOracle settlement callbacks|pending report recovery rejects|#1366|report flags and fixed callback|forged callbacks|blocked sponsor refunds|starved takeover callback|recoverable at its fee cap|deferred, then recovered|drops operations once' \
  solidity/ts/tests/priceOracleSecurity.test.ts \
  solidity/ts/tests/audit4ReportExposureGrowth.test.ts \
  solidity/ts/tests/audit4ReportRepBudgetGrowth.test.ts \
  solidity/ts/tests/statoblast/securityPoolCollateral.test.ts \
  solidity/ts/tests/statoblast/securityPoolReportTakeover.test.ts
~~~

The first run passed 16 cases. The second passed 11, including equality at the base-fee cap, the recovered expiry value, recovery refusal for an unsettled game, local rollback, and both economic fallback reasons. The Lean theorem `recovery_at_or_after_expiry` and the audited strict freshness comparison establish rejection at the exact recovery deadline. The bot transaction builder exercises client call encoding and is outside this on-chain proof.
