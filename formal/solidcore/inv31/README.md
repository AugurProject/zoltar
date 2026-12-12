# INV-31 · Sponsor operation order

> Ordinary failure of one budgeted sponsor operation leaves later eligible operations executable in declared order and under the sponsor’s identity. The caller who settles a report cannot gain the sponsor’s owner rights.

[Inv31.lean](Inv31.lean) proves the model property for the audited Solidity sources, originally bound at `57a87e1338`, rebound at `0ff2ee4f48`, and rebound to main `4e35331bcc`. The checker reads the property inside the unique `inv-31` entry, normalizes whitespace, and compares the entire claim. Other catalogue text and evidence links can change independently. It pins the audited Solidity files by SHA-256 and generates Lean definitions for the ledger wrapper's allowed four-byte selectors from solc's ledger method identifiers, compiled with the main compiler profile's sources, and gas and calldata limits from those files.

## Source correspondence

- **Registration and budget.** `SharedPoolPriceFeed.requestSecurityPoolPriceWithOperations` checks the earliest possible settlement deadline, ordered nonzero upper price bound, nonempty array, positive per-operation gas, and at most 512 bytes of data per operation. The sum of each declared allowance plus 100,000 gas must fit the declared batch budget. That budget plus the standard 4,000,000-gas callback must fit the 10,000,000-gas callback ceiling. The batch is copied to storage in calldata order. `_requestPrice` records its caller as `reports[reportId].sponsor`. `bounded_budget` and `current_budget` derive the 6,000,000-gas budget ceiling and the resulting upper bound of 59 operation slots from positive allowances and overhead. The bound concerns admission and gives no guarantee that 59 useful calls fit.
- **Entry into completion.** OpenOracle settlement goes through the matching `SharedPoolReportEscrow.openOracleCallback` to the authenticated `settleReport`. Public `recoverReport` loads the same saved candidate and requires a stored settlement. Both call `_completeReport`, which requires a pending candidate and rejects nested completion via `processingReport`. It selects the batch for an acceptance, or for an uneconomic, REP-budget, or old-report rejection with a fresh nonzero canonical price and an attached batch. Above the candidate's base-fee cap that path defers. The selected path passes `candidate.sponsor` to `_executeReportOperations`, after any price update and checkpoint. The model's `selected` is this decision on the path past deferral.
- **Loop and isolation.** `_executeReportOperations` checks entry gas, loads the pool's ledger for the feed universe, and visits each stored index in increasing order. At each index it checks only the inclusive deadline and canonical price bounds (`eligible`). It requires strictly more gas than the declared allowance plus its rounded-up one-sixty-third margin and fixed overhead before calling the ledger's `executeReportOperation` with the declared gas operand. `step` emits the modeled report ID, sponsor, index and success flag for each visited slot. The additional `dispatched` field records whether a low-level call occurred. Slots outside the deadline or price bounds emit false and have no isolated call. The ledger wrapper rejects calldata shorter than four bytes or with an unlisted selector, so such a slot is dispatched and fails like any other reverted operation. A low-level false result discards the called frame's writes and the loop emits false and continues. `ordered_completion` proves the exact sequence of committed event indices and sponsor labels. `dispatch_exact` ties dispatch to eligibility at that slot. `completed_failure_preserves_prefix_and_runs_suffix` proves the suffix runs from the successful prefix's state, with the original next index and the failed event between the prefix and suffix. Subsequent successful calls can legitimately change the prefix's effects.
- **Owner authority.** `SecurityPool` resolves the canonical ledger and obtains its feed from `SecurityPoolFactory.sharedPriceFeeds`. The ledger wrapper's `onlyPriceFeed` modifier requires an initialized ledger and the canonical feed as sender. The wrapper then checks an idle ledger, an empty owner override and a nonzero sponsor, and admits only calldata of at least four bytes whose selector is listed in `_isReportOperation` (`listed`). It sets `reportOwner` for the self-call and clears it on success. It bubbles an inner revert, so the wrapper's write and all inner effects roll back on failure. `SecurityPoolCapitalState._capitalOwner` uses that override only when the immediate sender is the ledger itself. The lifecycle delegate uses the same storage and sender through `delegatecall`. Deposits, principal withdrawals, health and commitment updates, earnings claims, and the recipient side of the three takeover variants therefore use the sponsor where they need an owner. The two permissionless selectors, `serveRetirement` and `claimRepairAuctionBids`, act on the specified pending retirement or bidder's account with their ordinary rules. `eligible_call_uses_funder`, `wrapper_requires_feed`, `wrapper_requires_listed`, and `external_owner` capture the scoped authority. A settler may exercise their own rights and carry out already-authorized operations.

## Premises and proof boundary

The Lean kernel checks a manually audited transition model of the pinned Solidity. The model starts from a successfully stored batch and its recorded nonzero funder on the selected completion path. Assume the canonical feed and ledger are linked for the same pool and universe, and the relevant code runs with ordinary Solidity and EVM semantics for ABI dispatch, self-call, delegatecall, isolated reversion, and enclosing rollback. The wrapper compares the first four payload bytes with the compiler-derived allowlist. The model carries the payload bytes and leaves each entrypoint's ABI decode and business logic to the abstract call semantics. A malformed permitted payload can fail the call.

The outer ledger begins with a clear `reportOwner`. On each dispatched call, the abstract ledger supplies its entry status and result with the observed allowance. `World` projects committed effects and does not include the temporary owner register. The argument for eliding that register is the explicit clear after success and EVM restoration after failure. The projected world includes the price read at the next index. It can otherwise carry arbitrary operation state. Natural numbers represent decoded unsigned values and successful checked arithmetic. The concrete admission bounds keep the count and cumulative gas well inside the relevant integer ranges.

The gas inputs are observations at the entry and per-operation guards. The persistence result assumes the enclosing completion returns and commits, including all applicable gas checks, event emission, cleanup and downstream enclosing code. A reverted operation or exhausted per-operation allowance is ordinary failure if the feed survives its low-level call and commits. A feed-level gas check, feed out-of-gas, failed checkpoint, or enclosing revert can roll back the batch. Successful OpenOracle settlement alone is insufficient because OpenOracle can ignore a failed callback. The proof does not establish a transaction gas floor, validator liveness, arbitrary operation success, or full bytecode equivalence. The compiled tests independently exercise concrete paths under the repository's compiler and Anvil setup.

## Reproduce

From the repository root with headless Chromium (`chromium` on PATH or set `CHROMIUM`), Python 3 with html5lib 1.1, native solc 0.8.39 and Lean 4.36.0:

```sh
python3 -m venv /tmp/inv31-env
. /tmp/inv31-env/bin/activate
python3 -m pip install html5lib==1.1
python3 -B formal/solidcore/inv31/test_check.py
python3 -B formal/solidcore/inv31/check.py --lean /path/to/lean --solc /path/to/solc
```

The checker builds in a temporary directory, treats Lean warnings as errors, and requires eleven named theorem audits. The only permitted axiom dependencies are Lean's `propext`, `Quot.sound`, and `Classical.choice`. The examples cover success across a failed operation, dependence of later success on an earlier write, forbidden and short calldata rejected by the wrapper after dispatch, an uninitialized ledger, strict gas checks, inclusive eligibility bounds, and a distinct settler. The Python tests check that catalogue claim and source mutations fail the binding.

With the repository dependencies installed, the compiled fixture commands are:

```sh
bun run ensure-contract-artifacts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  solidity/ts/tests/statoblast/securityPoolReportOperations.test.ts \
  solidity/ts/tests/statoblast/securityPoolReportTakeover.test.ts \
  solidity/ts/tests/auditOracleCallbackGasStarvation.test.ts \
  solidity/ts/tests/statoblast/sharedPriceFeedBaseFeeDeferral.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  solidity/ts/tests/audit4ReportExposureGrowth.test.ts \
  solidity/ts/tests/audit4ReportRepBudgetGrowth.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'preserves first same-time price|direct report funding reaches|blocked sponsor refunds' \
  solidity/ts/tests/statoblast/securityPoolSharedFeed.test.ts \
  solidity/ts/tests/statoblast/securityPoolCollateral.test.ts
bun ./tooling/testing/bun-test.mts --preload ./bun-test-setup.ts \
  --test-name-pattern 'random operation sequences' solidity/ts/tests/auditCapitalLedgerFuzz.test.ts
```
