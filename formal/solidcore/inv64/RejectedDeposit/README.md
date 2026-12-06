# INV-64 rejected ordinary deposits

Baseline `25f1666dd129c4d7d29853a1f408026d1dbc941a`.

`stale` and `undersized` construct executions of the rejected live-position
branch shared by `deposit` and `depositAndSetHealthTarget`. The bound ledger
body checkpoints accounting and settles the effective owner before reading
`accountOf` through the surviving pointer. The saved maximum is strictly
below the cached liquidation price. At expiry the first require returns
`Capital price stale`. At a fresh price, if the addition and both mulDiv
quotients fit, an amount below the required principal increment returns
`Deposit must fully rescue the liquidating position`. The latter comparison
uses the global conservative slot and the same settled position, amount and
security multiplier. It includes both floor divisions in
`maximumHealthyPriceOf`.

The lifecycle delegate's acceptance path supplies the price slots and
expiry used by the ledger. The combined entry's target checks run in the
delegate after the shared deposit returns. Both literal failures precede
replacement, REP transfer and delegate target execution. The trace
constructs the tentative fee credit and cleared leaf fee, retains the
observed REP balances, allowance and supply, then restores the entire
projected entry snapshot. The same position ID and fields feed
`liquidationStarted` and `liquidationElapsed` at the same block timestamp.

For a direct external caller, the sender owns the position even with a
populated sponsor slot. For a sponsored operation, the canonical feed
selects a stored item and calls `executeReportOperation`. The guarded
self-call uses the installed sponsor, restores its inner entry on failure,
and bubbles the same revert through the wrapper, restoring the vacant
slot and operation-entry state. That snapshot is taken after any report
acceptance and earlier items. The feed observes a failed operation call
and can continue the batch. The rollback boundary ends at the selected
ledger operation. Sponsored results are conditional on dispatch actually
reaching that operation with the stated cache.

The projection assumes decoded calldata, canonical installed contracts,
successful checkpoint and tree touch, and original pointer/leaf and clock
reader correspondence as in DepositRead. Checkpoint fees are the effective
fees observed after service accounting and tree propagation. The snapshot
uses one ledger/index observation for the cached slots, multiplier, price
expiry and clocks. Report dispatch uses the corresponding CombinedDeposit
authorization observations. Revert atomicity is modeled at the source call
boundaries with DepositRead's rollback theorem. The correspondence is a
source-level projection of ordinary accounting.

```sh
LEAN=/tmp/zoltar-solidcore-run/lean-4.36.0-linux/bin/lean \
SOLC=/tmp/zoltar-solc-0.8.35 \
bash formal/solidcore/inv64/RejectedDeposit/replay.sh
```

Replay extracts the pinned dependency files, checks native solc ASTs and
builds the selected Lean modules in a temporary directory. The fixtures
apply the direct rejection at exact expiry and the sponsored rejection one
raw REP unit below backing. Both exercise nonzero fee settlement and
distinct, nonzero started and elapsed values. The audit checks the exact
axiom set of both public theorems and both applications.
