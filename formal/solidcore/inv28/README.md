# INV-28 · Canonical observation updates

The first accepted observation with a strictly newer timestamp sets all five shared values. A second accepted report at that timestamp retains the first report’s price, epoch, timestamp and funded limits. Both sponsors’ reports can reach operation processing. Swapping the two reports changes the resulting canonical price whenever their prices differ and both orders complete successfully.

## Source correspondence

The proof projects successful completions of one `SharedPoolPriceFeed` at main `4e35331bcc`. Its checker pins the entire feed source and the INV-28 property. The correspondence from Solidity execution to the Lean transition is manually audited.

- Both the authenticated escrow callback in `settleReport` and recovery in `recoverReport` enter `_completeReport`. The latter requires a pending candidate. Validation rejects older timestamps. Freshness, economic checks, and the base-fee deferral guard precede the accepted update. The model starts after these decisions with the actual acceptance flags and validated candidate price and timestamp.
- The only assignments to the five canonical fields occur together inside the strict timestamp guard. The two funded limits use the settled amounts, the collateral minimum and divider 100. The collateral minimum is `minimumReportCollateral()`, an immutable of the pool's `SecurityPool`, so both of its reads in a completion agree. The feed then calls its universe's capital ledger `acceptPrice` with the candidate price, the expiry, the incremented epoch and the feed's immutable dispute uncertainty. The `checkpoint` field of the model records the price and expiry of that call. The model uses natural numbers on paths where checked subtraction, multiplication, epoch increment, time addition and the uint48 clock guard all succeed.
- `priceValidUntil` uses the stored timestamp and the validity window. The window is fixed for this comparison by the feed configuration and chain ID. An equal-time completion skips the checkpoint, retaining the old expiry. A rejected completion also preserves all five fields, including when it may use existing canonical authority for operations.
- The accepted outcome is stored for the report ID before the timestamp guard. After that guard, acceptance independently selects `_executeReportOperations(reportId, candidate.sponsor)`. In Lean, `executeOperations` records this call. Batch membership, deadline, price bounds and gas conditions govern individual operations. The proof assumes canonical external calls and committed execution. The processing flag guards against nested report completion.

## Replay

Run from the repository root with Python 3 and Lean 4.36.0.

```sh
python3 -IB formal/solidcore/inv28/check.py --lean /path/to/lean
```

The checker verifies four kernel theorems and their axiom reports. With repository dependencies installed, run the compiled-contract fixtures below. The four #1553 cases exercise both orderings of two distinct same-time prices. The first report settles by callback. The second completes either by callback or by recovery after deferral. In all four cases the first price stays canonical and both sponsors’ operations execute.

```sh
bun run ensure-contract-artifacts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts --test-name-pattern '#1553' solidity/ts/tests/statoblast/securityPoolSharedFeed.test.ts
PATH="$PWD/node_modules/.bin:$PATH" bun ./tooling/testing/bun-test.mts --test-name-pattern 'equal-time rival settlements' solidity/ts/tests/statoblast/securityPoolReportOperations.test.ts
```
